#!/usr/bin/env bash
# Punto de entrada. Se ejecuta en el equipo de control (macOS, Linux o WSL). Compatible con bash 3.2.
set -euo pipefail

usage() { cat <<'U'
Uso: vm.sh [--crear|--comprobar|--instalar|--borrar|--tunel|--cerrar-tunel|--validar|--informe] --nombre N [opciones]
Crear (acción por defecto; instala, abre el túnel y valida):
  --hipervisor  kvm | lxc | firecracker | proxmox | virtualbox | hyperv
  --host        local (por defecto) | alias SSH | usuario@host
  --clave       clave privada SSH del hipervisor remoto (obligatoria si es remoto)
  --so-host     linux (por defecto) | windows | macos
  --ip          IP/prefijo libre en la LAN, p. ej. 192.168.1.60/24
  --gateway     puerta de enlace
  --dns         por defecto 1.1.1.1
  --bridge      bridge (Linux), switch externo (Hyper-V) o interfaz física (VirtualBox)
  --cpu 2  --ram 4096  --disco 20
  --extras      lista: basicos,fail2ban,node-exporter,portainer,postgres,redis
  --kernel      firecracker: ruta en el hipervisor de un vmlinux
  --plan        enseña lo que haría y termina sin tocar nada
Nube (spot con Terraform), en lugar de --hipervisor, --host, --ip, --gateway, --bridge, --cpu y --ram:
  --cloud       aws | azure | gcp
  --ssh-cidr    origen permitido para SSH, p. ej. 203.0.113.7/32
  --email       email para Let's Encrypt (o --sin-tls)   --acme-produccion: certificado real
  --region  --tipo  --disco   (por defecto 4 vCPU / 8 GB / 20 GB; Azure 30 GB)
  --perfil (aws)  --suscripcion (azure)  --proyecto y --zona (gcp)
  --si          aplica el plan sin pedir confirmación
  --sufijo-dns  nip.io (por defecto) | sslip.io
Reinstalar: --instalar --nombre N [--email E] [--acme-produccion]   (repite Ansible, túnel y validación)
Borrar:     --borrar --nombre N [--si]
Comprobar:  --comprobar + las opciones de crear (no cambia nada; --crear lo hace siempre antes)
Informe:    --informe --nombre N [--salida fichero.html]
U
}
die() { echo "ERROR: $*" >&2; exit 1; }

SKILL=$(cd -P "$(dirname "$0")/.." && pwd)
ROOT=${VMH_HOME:-$HOME/.vm-hypervisor}
umask 077   # estado, registros e informes solo para el usuario

ACTION=crear NAME= HV= HOST=local KEY= HOSTOS=linux IPCIDR= GW= DNS=1.1.1.1 BRIDGE=
CPU=2 RAM=4096 DISK= EXTRAS= KERNEL= PLAN=0 YES=0 SALIDA=
CLOUD= REGION= ZONA= TIPO= PERFIL= SUSCRIPCION= PROYECTO= SSHCIDR= EMAIL= TLS=none SINTLS=0 ACMEPROD=0
SSHUSER=deploy MAC= LOCALOPT= DNSSUF=nip.io
while [ $# -gt 0 ]; do
  case $1 in
    --crear) ACTION=crear ;;       --borrar) ACTION=borrar ;;
    --tunel) ACTION=tunel ;;       --cerrar-tunel) ACTION=cerrar ;;
    --validar) ACTION=validar ;;   --plan) PLAN=1 ;;
    --comprobar) ACTION=comprobar ;; --informe) ACTION=informe ;;
    --instalar) ACTION=instalar ;;
    --salida) [ $# -ge 2 ] || die "falta el valor de $1"; SALIDA=$2; shift ;;
    --si) YES=1 ;;                 -h|--help) usage; exit 0 ;;
    --sin-tls) SINTLS=1 ;;         --acme-produccion) ACMEPROD=1 ;;
    --cloud|--region|--zona|--tipo|--perfil|--suscripcion|--proyecto|--ssh-cidr|--email|--sufijo-dns)
      [ $# -ge 2 ] || die "falta el valor de $1"
      case $1 in
        --cloud) CLOUD=$2 ;; --region) REGION=$2 ;; --zona) ZONA=$2 ;; --tipo) TIPO=$2 ;; --perfil) PERFIL=$2 ;;
        --suscripcion) SUSCRIPCION=$2 ;; --proyecto) PROYECTO=$2 ;; --ssh-cidr) SSHCIDR=$2 ;; --email) EMAIL=$2 ;; --sufijo-dns) DNSSUF=$2 ;;
      esac
      shift ;;
    --nombre|--hipervisor|--host|--clave|--so-host|--ip|--gateway|--dns|--bridge|--cpu|--ram|--disco|--extras|--kernel)
      [ $# -ge 2 ] || die "falta el valor de $1"
      case $1 in --host|--ip|--gateway|--bridge|--cpu|--ram|--hipervisor|--kernel|--clave|--so-host|--dns) LOCALOPT="$LOCALOPT $1" ;; esac
      case $1 in
        --nombre) NAME=$2 ;; --hipervisor) HV=$2 ;; --host) HOST=$2 ;; --clave) KEY=$2 ;;
        --so-host) HOSTOS=$2 ;; --ip) IPCIDR=$2 ;; --gateway) GW=$2 ;; --dns) DNS=$2 ;;
        --bridge) BRIDGE=$2 ;; --cpu) CPU=$2 ;; --ram) RAM=$2 ;; --disco) DISK=$2 ;;
        --extras) EXTRAS=$2 ;; --kernel) KERNEL=$2 ;;
      esac
      shift ;;
    *) die "opción desconocida: $1" ;;
  esac
  shift
done

# Estos valores acaban en líneas de órdenes remotas: se validan antes de usarlos.
check() { [[ $2 =~ $3 ]] || die "valor no válido en $1: '$2'"; }
check --nombre "$NAME" '^[a-z][a-z0-9-]{1,30}$'
STATE=$ROOT/$NAME
ENVF=$STATE/vm.env
CONF=$STATE/ssh_config

informe() { # $1 = fichero opcional
  local out=${1:-$ROOT/informes/$NAME.html}
  python3 -I "$SKILL/scripts/informe.py" --raiz "$ROOT" --vm "$NAME" --salida "$out"
}
# El informe no necesita que la máquina siga existiendo.
if [ "$ACTION" = informe ]; then informe "$SALIDA"; exit; fi

if [ "$ACTION" != crear ] && [ "$ACTION" != comprobar ]; then
  [ -f "$ENVF" ] || die "no hay estado de '$NAME' en $STATE (esta skill solo gestiona las máquinas que ha creado)"
  # shellcheck disable=SC1090
  . "$ENVF"
fi

if { [ "$ACTION" = crear ] || [ "$ACTION" = comprobar ]; } && [ -n "$CLOUD" ]; then
  check --cloud "$CLOUD" '^(aws|azure|gcp)$'
  [ -z "$LOCALOPT" ] || die "con --cloud no se usan:$LOCALOPT"
  check --nombre "$NAME" '[a-z0-9]$'
  check --ssh-cidr "$SSHCIDR" '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$'
  [ -n "$DISK" ] || { DISK=20; [ "$CLOUD" != azure ] || DISK=30; }
  check --disco "$DISK" '^[0-9]+$'
  [ -z "$REGION" ] || check --region "$REGION" '^[a-z0-9-]+$'
  [ -z "$ZONA" ] || check --zona "$ZONA" '^[a-z0-9-]+$'
  [ -z "$TIPO" ] || check --tipo "$TIPO" '^[A-Za-z0-9._-]+$'
  [ -z "$PERFIL" ] || check --perfil "$PERFIL" '^[A-Za-z0-9._-]+$'
  [ "$CLOUD" != azure ] || check --suscripcion "$SUSCRIPCION" '^[A-Za-z0-9-]+$'
  [ "$CLOUD" != gcp ] || check --proyecto "$PROYECTO" '^[a-z0-9-]+$'
  [ -z "$EXTRAS" ] || check --extras "$EXTRAS" '^(basicos|fail2ban|node-exporter|portainer|postgres|redis)(,(basicos|fail2ban|node-exporter|portainer|postgres|redis))*$'
  if [ "$SINTLS" = 0 ]; then
    check "--email (o usa --sin-tls)" "$EMAIL" '^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
    TLS=staging; [ "$ACMEPROD" = 0 ] || TLS=prod
  fi
  check --sufijo-dns "$DNSSUF" '^(nip|sslip)\.io$'
  HV=$CLOUD HOST=local HOSTOS=linux IPCIDR=
elif [ "$ACTION" = crear ] || [ "$ACTION" = comprobar ]; then
  [ -n "$DISK" ] || DISK=20
  check --hipervisor "$HV" '^(kvm|lxc|firecracker|proxmox|virtualbox|hyperv)$'
  check --so-host "$HOSTOS" '^(linux|windows|macos)$'
  check --ip "$IPCIDR" '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$'
  check --gateway "$GW" '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
  check --dns "$DNS" '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
  check --cpu "$CPU" '^[0-9]+$'; check --ram "$RAM" '^[0-9]+$'; check --disco "$DISK" '^[0-9]+$'
  [ -z "$BRIDGE" ] || check --bridge "$BRIDGE" '^[A-Za-z0-9 ._()-]+$'
  [ -z "$KERNEL" ] || check --kernel "$KERNEL" '^/[A-Za-z0-9._/-]+$'
  [ -z "$EXTRAS" ] || check --extras "$EXTRAS" '^(basicos|fail2ban|node-exporter|portainer|postgres|redis)(,(basicos|fail2ban|node-exporter|portainer|postgres|redis))*$'
  [ "$HOST" = local ] || check --host "$HOST" '^([A-Za-z0-9._-]+@)?[A-Za-z0-9._-]+$'
  case $HOSTOS:$HV in
    linux:hyperv|macos:hyperv) die "Hyper-V solo existe en Windows" ;;
    windows:hyperv|windows:virtualbox|macos:virtualbox|linux:kvm|linux:lxc|linux:firecracker|linux:proxmox|linux:virtualbox) ;;
    *) die "el hipervisor $HV no está disponible en $HOSTOS" ;;
  esac
  if [ "$HOST" != local ]; then
    [ -n "$KEY" ] || die "host remoto: indica --clave <ruta de la clave privada>"
    [ -f "$KEY" ] || die "no existe la clave $KEY"
    KEY=$(cd "$(dirname "$KEY")" && pwd)/$(basename "$KEY")
  fi
  [ "$HV" != firecracker ] || [ -n "$KERNEL" ] || die "firecracker necesita --kernel"
fi
IP=${IPCIDR%/*}

# ---------- registro de actividad (sobrevive al borrado) ----------
RUN=$(date +%Y%m%d-%H%M%S)-$$
FASE= FASE_T=0 TMPSTATE= CREANDO=0
jlog() { # tipo nombre segundos rc
  mkdir -p "$ROOT/actividad"
  printf '{"ts":"%s","run":"%s","accion":"%s","tipo":"%s","nombre":"%s","seg":%d,"rc":%d}\n' \
    "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$RUN" "$ACTION" "$1" "$2" "$3" "$4" >> "$ROOT/actividad/$NAME.jsonl"
}
fin_fase() { [ -z "$FASE" ] || jlog fase "$FASE" $((SECONDS - FASE_T)) "${1:-0}"; FASE=; }
fase() { fin_fase 0; FASE=$1; FASE_T=$SECONDS; }
destino() { local a; for a in "$@"; do case $a in "$NAME"|"$NAME":*|"$IP") echo "vm"; return ;; esac; done; echo hipervisor; }
ssh() { local t=$SECONDS rc=0; command ssh "$@" || rc=$?; jlog llamada "ssh $(destino "$@")" $((SECONDS - t)) $rc; return $rc; }
scp() { local t=$SECONDS rc=0; command scp "$@" || rc=$?; jlog llamada "scp hipervisor" $((SECONDS - t)) $rc; return $rc; }
on_exit() {
  local rc=$?
  trap - EXIT
  fin_fase $rc
  jlog fin "$ACTION" $SECONDS $rc
  [ -z "$TMPSTATE" ] || rm -rf "$TMPSTATE"
  [ $rc = 0 ] || [ $CREANDO = 0 ] || echo "Falló la creación. Para limpiar: $0 --borrar --nombre $NAME" >&2
  case $ACTION in crear|instalar|validar|borrar) informe >&2 || echo "AVISO: no se pudo generar el informe" >&2 ;; esac
  exit $rc
}

# ---------- ejecución en el hipervisor ----------
. "$SKILL/scripts/cloud.sh"
hssh() { ssh -F "$CONF" "${HOST#*@}" "$@"; }

run_host() { # $1 = comprobar|crear|borrar|estado
  if [ -n "$CLOUD" ]; then "cloud_$1"; return; fi
  local act=$1 d="vmh-$NAME" sudo=""
  if [ "$HOSTOS" = windows ]; then
    local args="-Accion $act -Hipervisor $HV -Nombre $NAME -Cpu $CPU -RamMB $RAM -DiscoGB $DISK -Mac $MAC"
    [ -z "$BRIDGE" ] || args="$args -Red \"$BRIDGE\""
    if [ "$HOST" = local ]; then
      command -v powershell.exe >/dev/null || die "Windows local: ejecuta desde WSL en una terminal de administrador"
      local w; w=$(powershell.exe -NoProfile -Command '$env:TEMP' | tr -d '\r')
      local u; u=$(wslpath -u "$w")/$d
      mkdir -p "$u"; cp "$SKILL/scripts/host-windows.ps1" "$u/"
      [ ! -f "$STATE/seed.iso" ] || cp "$STATE/seed.iso" "$u/"
      eval "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"$w\\\\$d\\\\host-windows.ps1\" $args"
    else
      hssh "powershell -NoProfile -Command \"New-Item -ItemType Directory -Force -Path $d\""  >/dev/null
      scp -q -F "$CONF" "$SKILL/scripts/host-windows.ps1" "${HOST#*@}:$d/"
      [ ! -f "$STATE/seed.iso" ] || scp -q -F "$CONF" "$STATE/seed.iso" "${HOST#*@}:$d/"
      hssh "powershell -NoProfile -ExecutionPolicy Bypass -File $d\\host-windows.ps1 $args"
    fi
    return
  fi
  [ "$HV" = virtualbox ] || sudo="sudo -n"
  local files="$SKILL/scripts/host-linux.sh" f
  for f in user-data meta-data network-config seed.iso vm.pub; do
    [ ! -f "$STATE/$f" ] || files="$files
$STATE/$f"
  done
  local env="ACTION=$act HV=$HV NAME=$NAME CPU=$CPU RAM=$RAM DISK=$DISK MAC=$MAC IPCIDR=$IPCIDR GW=$GW DNS=$DNS BRIDGE='$BRIDGE' KERNEL=$KERNEL"
  if [ "$HOST" = local ]; then
    mkdir -p "$STATE/in"
    echo "$files" | while read -r f; do cp "$f" "$STATE/in/"; done
    eval "$sudo env $env IN='$STATE/in' bash '$STATE/in/host-linux.sh'"
  else
    hssh "mkdir -p $d"
    echo "$files" | while read -r f; do scp -q -F "$CONF" "$f" "${HOST#*@}:$d/" </dev/null; done
    hssh "$sudo env $env IN=\"\$HOME/$d\" bash $d/host-linux.sh"
  fi
}

# La IP se comprueba desde la red de la VM: en remoto, desde el hipervisor.
ip_alive() {
  if [ "$HOST" = local ]; then ping -c 2 "$IP" >/dev/null 2>&1; return; fi
  local out
  if [ "$HOSTOS" = windows ]; then
    out=$(hssh "powershell -NoProfile -Command \"if (Test-Connection $IP -Count 2 -Quiet) {'VMH_SI'} else {'VMH_NO'}\"") || die "no se pudo comprobar la IP desde el hipervisor"
  else
    out=$(hssh "if ping -c 2 -W 1 $IP >/dev/null 2>&1; then echo VMH_SI; else echo VMH_NO; fi") || die "no se pudo comprobar la IP desde el hipervisor"
  fi
  case $out in *VMH_SI*) return 0 ;; *) return 1 ;; esac
}

write_ssh_config() {
  {
    if [ "$HOST" != local ]; then
      printf 'Host %s\n' "${HOST#*@}"
      case $HOST in *@*) printf '  User %s\n' "${HOST%@*}" ;; esac
      printf '  IdentityFile "%s"\n  IdentitiesOnly yes\n\n' "$KEY"
    fi
    # Ansible conecta por la IP y el resto por el nombre: el bloque debe valer para los dos.
    printf 'Host %s %s\n  HostName %s\n  User %s\n  IdentityFile "%s"\n  IdentitiesOnly yes\n' "$NAME" "$IP" "$IP" "$SSHUSER" "$STATE/id_ed25519"
    printf '  UserKnownHostsFile "%s"\n  StrictHostKeyChecking accept-new\n' "$STATE/known_hosts"
    [ "$HOST" = local ] || printf '  ProxyJump %s\n' "${HOST#*@}"
    printf '\nMatch all\n'
    [ ! -f "$HOME/.ssh/config" ] || printf 'Include "%s"\n' "$HOME/.ssh/config"
  } > "$CONF"
}

write_seed() {
  local pub; pub=$(cat "$STATE/id_ed25519.pub")
  cp "$STATE/id_ed25519.pub" "$STATE/vm.pub"
  cat > "$STATE/user-data" <<C
#cloud-config
hostname: $NAME
users:
  - name: deploy
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys: ["$pub"]
ssh_pwauth: false
package_update: true
packages: [openssh-server, python3]
C
  printf 'instance-id: %s\nlocal-hostname: %s\n' "$NAME" "$NAME" > "$STATE/meta-data"
  local match="match: {macaddress: \"$MAC\"}
    set-name: eth0"
  [ "$HV" != lxc ] || match="dhcp4: false"
  cat > "$STATE/network-config" <<C
version: 2
ethernets:
  eth0:
    $match
    addresses: [$IPCIDR]
    routes: [{to: default, via: $GW}]
    nameservers: {addresses: [$DNS]}
C
  case $HV in kvm|virtualbox|hyperv) ;; *) return 0 ;; esac
  local src=$STATE/cidata
  mkdir -p "$src"; cp "$STATE/user-data" "$STATE/meta-data" "$STATE/network-config" "$src/"
  rm -f "$STATE/seed.iso"
  if command -v hdiutil >/dev/null; then
    hdiutil makehybrid -quiet -iso -joliet -default-volume-name cidata -o "$STATE/seed.iso" "$src"
  else
    local mk; mk=$(command -v genisoimage || command -v mkisofs) || die "instala genisoimage en el equipo de control"
    "$mk" -quiet -output "$STATE/seed.iso" -volid cidata -joliet -rock "$src"
  fi
}

comprobar() {
  fase comprobaciones
  if [ -n "$CLOUD" ]; then run_host comprobar; echo "Comprobaciones previas correctas"; return; fi
  if [ "$HOST" != local ]; then
    hssh -o BatchMode=yes -o ConnectTimeout=15 "echo ok" </dev/null >/dev/null || die "sin acceso SSH a $HOST. Revisa que esté encendido (tailscale status), la clave $KEY y que su huella esté en known_hosts"
    # Ansible conecta por la IP y el resto por el nombre: los dos deben saltar por el hipervisor.
    local d
    for d in "$NAME" "$IP"; do
      command ssh -G -F "$CONF" "$d" </dev/null 2>/dev/null | grep -qi "^proxyjump ${HOST#*@}$" || die "la configuración SSH no salta por el hipervisor para '$d'"
    done
  fi
  run_host comprobar || die "el hipervisor no cumple los requisitos"
  ! ip_alive || die "la IP $IP ya responde a ping: elige otra"
  echo "Comprobaciones previas correctas"
}

# ---------- túnel ----------
SOCKDIR=$HOME/.ssh
sock() { echo "$SOCKDIR/vmh-$NAME.sock"; }
port_busy() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

tunnel_close() {
  [ ! -S "$(sock)" ] || ssh -F "$CONF" -S "$(sock)" -O exit "$NAME" 2>/dev/null || true
  rm -f "$STATE/tunel.txt"
}

tunnel_open() {
  tunnel_close
  mkdir -p "$SOCKDIR"
  local pairs="http:8080:80" e p label local_p remote_p args=""
  [ "$TLS" = none ] || pairs="$pairs https:8443:443"
  for e in $(echo "$EXTRAS" | tr ',' ' '); do
    case $e in
      portainer) pairs="$pairs portainer:9443:9443" ;;
      postgres) pairs="$pairs postgres:15432:5432" ;;
      redis) pairs="$pairs redis:16379:6379" ;;
      node-exporter) pairs="$pairs node-exporter:19100:9100" ;;
    esac
  done
  : > "$STATE/tunel.txt"
  for p in $pairs; do
    label=${p%%:*}; remote_p=${p##*:}; local_p=${p#*:}; local_p=${local_p%:*}
    while port_busy "$local_p"; do local_p=$((local_p + 1)); done
    args="$args -L 127.0.0.1:$local_p:127.0.0.1:$remote_p"
    echo "$label localhost:$local_p -> $NAME:$remote_p" >> "$STATE/tunel.txt"
  done
  # shellcheck disable=SC2086
  # El ssh en segundo plano no debe heredar la salida: dejaría colgada cualquier tubería.
  ssh -F "$CONF" -f -N -M -S "$(sock)" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 $args "$NAME" \
    </dev/null >/dev/null 2>"$STATE/tunel.log" || { cat "$STATE/tunel.log" >&2; die "no se pudo abrir el túnel"; }
  echo "Túnel abierto:"; cat "$STATE/tunel.txt"
  echo "Cerrar: $0 --cerrar-tunel --nombre $NAME"
}

provision() {
  mkdir -p "$ROOT/actividad"
  printf '%s ansible_host=%s ansible_user=%s\n' "$NAME" "$IP" "$SSHUSER" > "$STATE/inventory.ini"
  local tls="-e tls_mode=none -e dns_suffix=$DNSSUF"
  if [ "$TLS" != none ]; then
    local staging=true; [ "$TLS" != prod ] || staging=false
    tls="-e tls_mode=letsencrypt -e dns_suffix=$DNSSUF -e acme_staging=$staging -e acme_email=$EMAIL"
  fi
  local json="" e
  for e in $(echo "$EXTRAS" | tr ',' ' '); do json="$json\"$e\","; done
  ANSIBLE_LOG_PATH="$STATE/ansible.log" ansible-playbook -i "$STATE/inventory.ini" \
    --ssh-common-args "-F '$CONF'" "$SKILL/ansible/site.yml" \
    $tls -e "{\"extras\": [${json%,}]}"
  cp "$STATE/ansible.log" "$ROOT/actividad/$NAME-ansible.log"
}

validate() {
  [ ! -f "$STATE/ansible.log" ] || { mkdir -p "$ROOT/actividad"; cp "$STATE/ansible.log" "$ROOT/actividad/$NAME-ansible.log"; }
  bash "$SKILL/scripts/evidencias.sh" "$STATE" "$NAME" "$IP" "$HV" "$HOST" "$EXTRAS" "$(sock)" \
    "$(run_host estado 2>&1 || true)"
}

trap on_exit EXIT
save_env() {
  local v
  for v in HV HOST KEY HOSTOS IPCIDR GW DNS BRIDGE CPU RAM DISK EXTRAS KERNEL MAC CLOUD REGION ZONA TIPO PERFIL SUSCRIPCION PROYECTO SSHCIDR TLS SSHUSER DNSSUF; do
    printf '%s=%q\n' "$v" "${!v}"
  done > "$ENVF"
}
new_mac() { printf '52:54:00:%02x:%02x:%02x' $((RANDOM % 256)) $((RANDOM % 256)) $((RANDOM % 256)); }

case $ACTION in
  comprobar)
    TMPSTATE=$(mktemp -d); STATE=$TMPSTATE; CONF=$STATE/ssh_config; MAC=$(new_mac)
    if [ -n "$CLOUD" ]; then ssh-keygen -q -t ed25519 -N '' -f "$STATE/id_ed25519" -C "$NAME"
    else : > "$STATE/id_ed25519"; write_ssh_config; fi
    comprobar ;;
  crear)
    [ ! -f "$ENVF" ] || die "ya existe estado de '$NAME'. Usa --validar, --tunel o --borrar"
    MAC=$(new_mac)
    if [ -n "$CLOUD" ]; then
      echo "Plan: spot en $CLOUD (${REGION:-región por defecto}) · VM $NAME · ${TIPO:-tipo por defecto, 4 vCPU/8 GB} · ${DISK} GB · SSH desde $SSHCIDR · 80/443 abiertos · TLS: $TLS · extras: ${EXTRAS:-ninguno}"
    else
      echo "Plan: $HV en $HOST ($HOSTOS) · VM $NAME · ${CPU} vCPU · ${RAM} MB · ${DISK} GB · $IPCIDR gw $GW · red en puente ${BRIDGE:-(por defecto)} · extras: ${EXTRAS:-ninguno}"
    fi
    [ "$PLAN" = 0 ] || { trap - EXIT; exit 0; }
    for c in ssh ssh-keygen ansible-playbook curl python3; do command -v $c >/dev/null || die "falta $c"; done
    umask 077; mkdir -p "$STATE"
    TMPSTATE=$STATE    # si las comprobaciones fallan no queda nada
    ssh-keygen -q -t ed25519 -N '' -f "$STATE/id_ed25519" -C "$NAME"
    [ -n "$CLOUD" ] || write_ssh_config
    comprobar
    if [ -n "$CLOUD" ] && [ "$YES" != 1 ]; then
      printf 'Se van a crear los recursos del plan, con coste. Escribe el nombre para confirmar: '
      read -r answer || answer=
      [ "$answer" = "$NAME" ] || die "cancelado"
    fi
    TMPSTATE=
    [ -n "$CLOUD" ] || { fase "cloud-init e ISO"; write_seed; }
    save_env    # antes de crear: permite --borrar si algo falla a medias
    CREANDO=1
    if [ -n "$CLOUD" ]; then
      fase "terraform apply"
      run_host crear
      IP=$(tf output -raw public_ip); SSHUSER=$(tf output -raw ssh_user)
      check "IP pública" "$IP" '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
      IPCIDR=$IP/32
      save_env
      write_ssh_config
    else
      fase "crear en el hipervisor"
      run_host crear
    fi
    fase "esperar SSH y cloud-init"
    echo "Esperando SSH en $IP..."
    n=0
    until ssh -F "$CONF" -o ConnectTimeout=5 -o BatchMode=yes "$NAME" true 2>/dev/null; do
      n=$((n + 1)); [ $n -lt 90 ] || die "SSH no responde. Revisa la red (bridge, IP y gateway; en la nube, --ssh-cidr). Limpiar: $0 --borrar --nombre $NAME"
      sleep 5
    done
    ssh -F "$CONF" "$NAME" 'if command -v cloud-init >/dev/null; then sudo cloud-init status --wait || [ $? -eq 2 ]; fi'
    fase ansible
    provision
    fase túnel
    tunnel_open
    CREANDO=0
    fase validación
    rc=0; validate || rc=1
    echo "Acceso: ssh -F $CONF $NAME"
    [ $rc = 0 ] || die "máquina creada, pero la validación tiene fallos (ver RESUMEN.md)" ;;
  instalar)
    if [ "$ACMEPROD" = 1 ]; then [ "$TLS" != none ] || die "la máquina se creó sin TLS"; TLS=prod; fi
    [ "$TLS" = none ] || [[ $EMAIL =~ ^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die "indica --email"
    fase ansible; provision; save_env
    fase túnel; tunnel_open
    fase validación; validate ;;
  tunel) fase túnel; tunnel_open ;;
  cerrar) fase "cerrar túnel"; tunnel_close; echo "Túnel cerrado" ;;
  validar) fase validación; [ -S "$(sock)" ] || tunnel_open; validate ;;
  borrar)
    if [ "$YES" != 1 ]; then
      printf 'Se borrará %s (%s) con sus discos. Escribe el nombre para confirmar: ' "$NAME" "${CLOUD:-$HV en $HOST}"
      read -r answer; [ "$answer" = "$NAME" ] || die "cancelado"
    fi
    fase borrado
    tunnel_close
    rm -f "$STATE/seed.iso"
    run_host borrar
    out=$ROOT/evidencias-borrado/$NAME-$(date +%Y%m%d-%H%M%S).txt
    mkdir -p "$(dirname "$out")"
    left=$(run_host estado 2>&1 || true)
    alive=no; [ -n "$CLOUD" ] || ! ip_alive || alive=si
    { echo "VM: $NAME · $HV en ${CLOUD:+la nube}${CLOUD:-$HOST} · $IP"; echo "--- estado en el hipervisor o en Terraform"; echo "$left"
      echo "--- responde a ping: $alive"; echo "--- socket del túnel: $([ -S "$(sock)" ] && echo presente || echo cerrado)"; } > "$out"
    echo "Evidencia del borrado: $out"
    jlog evidencia "borrado confirmado: ver evidencias-borrado" 0 0
    case $left in *VMH_AUSENTE*) ;; *) die "no se ha podido confirmar el borrado; se conserva $STATE" ;; esac
    [ "$alive" = no ] || die "$IP sigue respondiendo; se conserva $STATE"
    # Las evidencias de validación no se pierden con la máquina.
    if [ -d "$STATE/evidencias" ]; then
      mv "$STATE/evidencias" "${out%.txt}-validaciones"
      echo "Validaciones conservadas: ${out%.txt}-validaciones"
    fi
    rm -rf "$STATE"
    echo "Borrada $NAME" ;;
esac
