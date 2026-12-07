#!/usr/bin/env bash
# Pruebas sin hipervisor: sustituyen ssh/ping por dobles. Ejecutar tras tocar la skill.
set -uo pipefail
SKILL=${SKILL:-$(cd -P "$(dirname "$0")/.." && pwd)}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
REAL_SSH=$(command -v ssh)
mkdir "$T/bin" "$T/home" "$T/home/.ssh"
cat > "$T/bin/ssh" <<D
#!/usr/bin/env bash
case " \$* " in
  *" -G "*) exec $REAL_SSH "\$@" ;;
  *" -f "*) sleep 20 & exit 0 ;;          # como ssh -f: deja un proceso en segundo plano
  *VMH_SI*) echo "\${FAKE_IP:-VMH_NO}" ;;
  *ACTION=estado*) echo VMH_AUSENTE ;;
esac
exit 0
D
printf '#!/bin/sh\nexit 0\n' > "$T/bin/scp"
printf '#!/bin/sh\n[ -z "$ANSIBLE_LOG_PATH" ] || : > "$ANSIBLE_LOG_PATH"\necho "$@" >> "$FAKE_LOG"\n' > "$T/bin/ansible-playbook"
cat > "$T/bin/terraform" <<'D'
#!/bin/sh
echo "terraform $*" >> "$FAKE_LOG"
dir=${1#-chdir=}; shift
case "$1 $2" in
  "apply "*) touch "$dir/creado" ;;
  "destroy "*) rm -f "$dir/creado" ;;
  "state list") [ ! -f "$dir/creado" ] || echo aws_instance.vm ;;
  "state show") echo '    spot_instance_request_id = "sir-abc123"' ;;
  "output -raw") case $3 in public_ip) echo 203.0.113.20 ;; ssh_user) echo ubuntu ;; esac ;;
esac
D
printf '#!/bin/sh\necho "aws $*" >> "$FAKE_LOG"\n' > "$T/bin/aws"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/curl"
chmod +x "$T"/bin/*
: > "$T/key"
export PATH="$T/bin:$PATH" VMH_HOME="$T/state" HOME="$T/home" FAKE_LOG="$T/calls.log"
: > "$FAKE_LOG"
unset CLAUDE_CODE_SESSION_ID
FAILS=0
ok() { echo "ok    $1"; }
ko() { echo "FALLO $1"; FAILS=$((FAILS + 1)); }
vm() { /bin/bash "$SKILL/scripts/vm.sh" "$@"; }
ARGS=(--nombre t1 --hipervisor kvm --host u@hv.invalid --clave "$T/key" --ip 192.0.2.10/24 --gateway 192.0.2.1)

for f in "$SKILL"/scripts/*.sh; do /bin/bash -n "$f" || ko "sintaxis $f"; done

# 1. La IP ocupada se detecta desde el hipervisor y no queda estado
out=$(FAKE_IP=VMH_SI vm "${ARGS[@]}" 2>&1)
case $out in *"ya responde"*) [ ! -d "$T/state/t1" ] && ok "IP ocupada vista desde el hipervisor" || ko "IP ocupada: queda estado" ;;
  *) ko "no detecta la IP ocupada" ;; esac

# 2. El salto por el hipervisor vale para el nombre y para la IP (Ansible usa la IP)
out=$(vm --comprobar "${ARGS[@]}" 2>&1) && ok "comprobaciones previas" || ko "comprobaciones previas: $out"
mkdir -p "$T/state/t2"
sed -n '/^write_ssh_config() {/,/^}/p' "$SKILL/scripts/vm.sh" > "$T/fn.sh"
( . "$T/fn.sh"; HOST=u@hv.invalid KEY=$T/key NAME=t2 IP=192.0.2.11 SSHUSER=deploy STATE=$T/state/t2 CONF=$T/state/t2/ssh_config; write_ssh_config )
for d in t2 192.0.2.11; do
  "$REAL_SSH" -G -F "$T/state/t2/ssh_config" "$d" </dev/null 2>/dev/null | grep -qi '^proxyjump hv.invalid$' && ok "salto para $d" || ko "sin salto para $d"
done

# 3. El túnel no deja colgada una tubería
printf 'HV=kvm\nHOST=u@hv.invalid\nKEY=%q\nHOSTOS=linux\nIPCIDR=192.0.2.11/24\nGW=192.0.2.1\nEXTRAS=\nMAC=52:54:00:00:00:01\n' "$T/key" > "$T/state/t2/vm.env"
SECONDS=0
vm --tunel --nombre t2 2>&1 | cat >/dev/null
[ $SECONDS -lt 10 ] && ok "túnel con tubería" || ko "la tubería queda colgada (${SECONDS} s)"

# 4. Entradas peligrosas y redes NAT
vm --nombre 'a;b' --plan >/dev/null 2>&1 && ko "acepta un nombre peligroso" || ok "rechaza nombres peligrosos"
grep -q 'virbr\*|lxdbr\*' "$SKILL/scripts/host-linux.sh" && ok "rechaza bridges NAT" || ko "no rechaza bridges NAT"

# 5. Se registra la actividad y se genera el informe
vm --informe --nombre t2 --salida "$T/i.html" >/dev/null && grep -q 'túnel' "$T/i.html" && ok "informe HTML" || ko "informe HTML"

# 6. Flujo completo con hipervisor (dobles): llega hasta la validación y borra
vm --nombre t3 --hipervisor kvm --host u@hv.invalid --clave "$T/key" --ip 192.0.2.12/24 --gateway 192.0.2.1 >"$T/t3.log" 2>&1
grep -q '"nombre":"validación"' "$T/state/actividad/t3.jsonl" 2>/dev/null && ok "creación con hipervisor llega a validar" || { ko "creación con hipervisor"; tail -5 "$T/t3.log"; }

# 6b. Borrar conserva las evidencias de validación
vm --borrar --nombre t3 --si >"$T/b3.log" 2>&1
ls "$T"/state/evidencias-borrado/t3-*-validaciones/*/RESUMEN.md >/dev/null 2>&1 && [ ! -d "$T/state/t3" ] \
  && ok "borrar conserva las evidencias" || { ko "borrar pierde las evidencias"; tail -5 "$T/b3.log"; }

# 7. Nube: sin confirmación no se aplica nada ni queda estado
CL=(--nombre c1 --cloud aws --ssh-cidr 198.51.100.1/32 --email a@example.com)
echo no | vm "${CL[@]}" >/dev/null 2>&1
{ ! grep -q ' apply ' "$FAKE_LOG" && [ ! -d "$T/state/c1" ]; } && ok "nube: sin confirmar no crea" || ko "nube: crea sin confirmación"

# 8. Nube: crea con Terraform, sin salto SSH, usuario de la imagen y TLS de staging
vm "${CL[@]}" --si >"$T/c1.log" 2>&1
cfg=$("$REAL_SSH" -G -F "$T/state/c1/ssh_config" c1 </dev/null 2>/dev/null)
{ echo "$cfg" | grep -qx 'user ubuntu' && echo "$cfg" | grep -qx 'hostname 203.0.113.20' && ! echo "$cfg" | grep -qi '^proxyjump'; } \
  && ok "nube: SSH directo con el usuario correcto" || { ko "nube: ssh_config"; tail -5 "$T/c1.log"; }
grep -q 'tls_mode=letsencrypt.*acme_staging=true' "$FAKE_LOG" && ok "nube: TLS de staging por defecto" || ko "nube: TLS"

# 9. Nube: borrar destruye y cancela la solicitud spot
vm --borrar --nombre c1 --si >"$T/b.log" 2>&1
{ grep -q ' destroy ' "$FAKE_LOG" && grep -q 'cancel-spot-instance-requests.*sir-abc123' "$FAKE_LOG" && [ ! -d "$T/state/c1" ]; } \
  && ok "nube: destroy y cancelación spot" || { ko "nube: borrado"; tail -5 "$T/b.log"; }

# 10. Nube y opciones de hipervisor no se mezclan
vm --nombre c2 --cloud aws --ssh-cidr 198.51.100.1/32 --sin-tls --ip 192.0.2.9/24 --plan >/dev/null 2>&1 && ko "mezcla --cloud e --ip" || ok "no mezcla nube e hipervisor"

echo "$FAILS fallos"
[ $FAILS -eq 0 ]
