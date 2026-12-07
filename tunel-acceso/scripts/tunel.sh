#!/usr/bin/env bash
# Uso: tunel.sh abrir <host-ssh> <puerto_local> <puerto_remoto> [destino_remoto]
#      tunel.sh estado|cerrar <host-ssh> <puerto_local>
set -euo pipefail
ACTION=${1:?abrir|estado|cerrar}; HOST=${2:?host}; LPORT=${3:?puerto local}
SOCK="$HOME/.ssh/tunel-$HOST-$LPORT.sock"
case $ACTION in
  abrir)
    RPORT=${4:?puerto remoto}; DEST=${5:-127.0.0.1}
    ssh -f -N -M -S "$SOCK" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
      -L "127.0.0.1:$LPORT:$DEST:$RPORT" "$HOST"
    echo "Abierto: localhost:$LPORT -> $HOST -> $DEST:$RPORT" ;;
  estado) ssh -S "$SOCK" -O check "$HOST" ;;
  cerrar) ssh -S "$SOCK" -O exit "$HOST" ;;
  *) echo "Acción desconocida: $ACTION" >&2; exit 1 ;;
esac
