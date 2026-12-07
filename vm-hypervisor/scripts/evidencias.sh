#!/usr/bin/env bash
# Genera evidencias de validación. Uso interno de vm.sh.
set -uo pipefail
STATE=$1 NAME=$2 IP=$3 HV=$4 HOST=$5 EXTRAS=$6 SOCK=$7 HVSTATE=$8
OUT=$STATE/evidencias/$(date +%Y%m%d-%H%M%S)
mkdir -p "$OUT"
FAILS=0 ROWS=""
CLOUD=$(sed -n "s/^CLOUD=//p" "$STATE/vm.env" | tr -d "'")
TLS=$(sed -n "s/^TLS=//p" "$STATE/vm.env")
TLS=${TLS:-none}
SUF=$(sed -n "s/^DNSSUF=//p" "$STATE/vm.env")
DOMAIN=whoami.$(echo "$IP" | tr . -).${SUF:-nip.io}

vm() { ssh -F "$STATE/ssh_config" -o BatchMode=yes "$NAME" "$@"; }
ev() { # <fichero> <descripción> <orden...>
  local file=$1 desc=$2 rc res=OK; shift 2
  { echo "# $desc"; echo "# $(date '+%F %T %z')"; printf '$'; printf ' %q' "$@"; echo; "$@"; } >"$OUT/$file.txt" 2>&1
  rc=$?
  [ $rc -eq 0 ] || { res="FALLO (rc=$rc)"; FAILS=$((FAILS + 1)); }
  ROWS="$ROWS| $desc | $res | $file.txt |
"
}
tport() { awk -v l="$1" '$1 == l {split($2, a, ":"); print a[2]}' "$STATE/tunel.txt"; }
hv_ok() { echo "$HVSTATE"; [ -n "$HVSTATE" ] && ! echo "$HVSTATE" | grep -qE 'VMH_AUSENTE|ERROR'; }
vm_ip() { local o; o=$(vm "ip -4 -o addr show; ip route") || return 1; echo "$o"; echo "$o" | grep -qF " $IP/"; }
whoami_tunnel() {
  if [ "$TLS" = none ]; then curl -fsS --max-time 10 -H "Host: $DOMAIN" "http://127.0.0.1:$(tport http)/"
  else local p; p=$(tport https); curl -fsSk --max-time 15 --retry 5 --retry-all-errors --resolve "$DOMAIN:$p:127.0.0.1" "https://$DOMAIN:$p/"; fi
}
whoami_inside() {
  if [ "$TLS" != none ]; then vm "curl -fsSk --max-time 15 --retry 5 --retry-all-errors --resolve $DOMAIN:443:127.0.0.1 https://$DOMAIN/"
  elif [ -n "$CLOUD" ]; then vm "curl -fsS --max-time 10 -H 'Host: $DOMAIN' http://127.0.0.1/"
  else vm "curl -fsS --max-time 10 -H 'Host: $DOMAIN' http://$IP/"; fi
}
whoami_public() { # desde este equipo, por la IP pública
  if [ "$TLS" = none ]; then curl -fsS --max-time 15 -H "Host: $DOMAIN" "http://$IP/"
  else
    local k=-k; [ "$TLS" != prod ] || k=
    curl -fsS $k --max-time 20 --retry 8 --retry-delay 5 --retry-all-errors "https://$DOMAIN/"
  fi
}

ev 01-hipervisor "La máquina existe (${CLOUD:-$HV en $HOST})" hv_ok
ev 02-sistema "Sistema y recursos de la VM" vm 'hostname; cat /etc/os-release; uname -r; nproc; free -h; df -h /; uptime'
if [ -n "$CLOUD" ]; then
  ev 03-red "Interfaces y salida a Internet" vm 'ip -4 -o addr show; ip route; curl -fsS --max-time 10 -o /dev/null https://download.docker.com/ && echo salida-ok'
  ev 04-publico "Traefik responde por la IP pública (TLS: $TLS)" whoami_public
else
  ev 03-red "La VM tiene la IP de la LAN en su interfaz (sin NAT)" vm_ip
  if [ "$HOST" = local ]; then
    ev 04-alcance "La IP responde directamente desde este equipo" ping -c 3 "$IP"
  else
    if grep -q '^HOSTOS=windows' "$STATE/vm.env"; then pingcmd="ping -n 3 $IP; arp -a $IP"
    else pingcmd="ping -c 3 $IP && ip neigh show $IP"; fi
    ev 04-alcance "La IP responde en la LAN, vista desde el hipervisor" ssh -F "$STATE/ssh_config" -o BatchMode=yes "${HOST#*@}" "$pingcmd"
    ev 04b-gateway "La VM alcanza su gateway" vm 'ping -c 3 $(ip route | awk "/^default/ {print \$3; exit}")'
  fi
fi
ev 05-docker "Docker y Compose instalados" vm 'sudo docker version; sudo docker compose version; systemctl is-enabled docker'
ev 06-contenedor "Se puede ejecutar un contenedor" vm 'sudo docker run --rm hello-world'
ev 07-contenedores "Traefik y whoami en marcha" vm 'sudo docker ps; sudo docker ps --format "{{.Image}}" | grep -q "^traefik:"'
ev 08-traefik "Traefik enruta por la IP de la VM" whoami_inside
ev 09-tunel "El túnel está abierto" ssh -F "$STATE/ssh_config" -S "$SOCK" -O check "$NAME"
ev 10-tunel-http "Traefik responde a través del túnel" whoami_tunnel
for e in $(echo "$EXTRAS" | tr ',' ' '); do
  case $e in
    basicos) ev "11-$e" "Extra $e" vm 'git --version && jq --version && tmux -V && htop --version' ;;
    fail2ban) ev "11-$e" "Extra $e" vm 'sudo fail2ban-client status sshd' ;;
    node-exporter) ev "11-$e" "Extra $e" vm 'curl -fsS http://127.0.0.1:9100/metrics | head -5' ;;
    portainer) ev "11-$e" "Extra $e" vm 'curl -fskS --retry 10 --retry-delay 3 --retry-all-errors https://127.0.0.1:9443/api/system/status' ;;
    postgres) ev "11-$e" "Extra $e" vm 'sudo docker exec extras-postgres-1 pg_isready' ;;
    redis) ev "11-$e" "Extra $e" vm 'sudo docker exec extras-redis-1 sh -c "REDISCLI_AUTH=\$REDIS_PASSWORD redis-cli ping" | grep PONG' ;;
  esac
done
[ ! -f "$STATE/ansible.log" ] || cp "$STATE/ansible.log" "$OUT/ansible.log"

{
  echo "# Validación de $NAME"
  echo
  echo "- Fecha: $(date '+%F %T %z')"
  echo "- Hipervisor: $HV en $HOST"
  echo "- IP: $IP"
  echo "- Resultado: $([ $FAILS -eq 0 ] && echo CORRECTO || echo "$FAILS comprobaciones fallidas")"
  echo
  echo "## Túnel"
  sed 's/^/- /' "$STATE/tunel.txt"
  echo
  echo "## Comprobaciones"
  echo "| Comprobación | Resultado | Evidencia |"
  echo "|---|---|---|"
  printf '%s' "$ROWS"
} > "$OUT/RESUMEN.md"

cat "$OUT/RESUMEN.md"
echo "Evidencias: $OUT"
[ $FAILS -eq 0 ]
