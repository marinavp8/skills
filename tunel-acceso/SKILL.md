---
name: tunel-acceso
description: "Prepara un túnel para conectarse a una máquina o a un servicio que no es accesible directamente (SSH local/remoto/SOCKS, ProxyJump, Tailscale o Cloudflare Tunnel). Úsala cuando se pida \"prepara un túnel\", \"conéctame a la máquina/base de datos/panel\", o publicar algo que está detrás de NAT."
---

# Túnel de acceso

## Elegir el tipo (preguntar solo si no se deduce)
| Necesidad | Solución |
|---|---|
| Entrar por SSH a través de un bastión | `ProxyJump` |
| Ver desde mi equipo un puerto remoto (BD, dashboard) | `ssh -L` → `scripts/tunel.sh` |
| Que el remoto alcance un puerto de mi equipo | `ssh -R` |
| Navegar por la red remota | `ssh -D 1080` |
| Acceso permanente y privado entre equipos | Tailscale (`tailscale serve`) |
| Publicar en Internet sin abrir puertos | Cloudflare Tunnel |

## Procedimiento
1. `ssh -G <destino>` y `ssh <destino> true` para validar el camino.
2. En el remoto, confirmar dónde escucha el servicio: `ss -ltnp`.
3. Comprobar que el puerto local está libre: `lsof -iTCP:<puerto> -sTCP:LISTEN`.
4. Abrir el túnel y verificarlo (`curl`, `nc -z localhost <puerto>`).
5. Entregar: comando para abrir, URL local y comando para cerrar.

## ProxyJump (`~/.ssh/config`, hacer copia antes)
```
Host mi-vm
  HostName 192.168.1.50
  User deploy
  IdentityFile ~/.ssh/mi-vm
  ProxyJump mi-bastion
```

## Límites
- Escuchar en `127.0.0.1`, nunca en `0.0.0.0`.
- `-R` público, `tailscale funnel` y Cloudflare Tunnel exponen el servicio fuera: confirmar antes.
- Los inicios de sesión (`tailscale up`, `cloudflared tunnel login`) los lanza el usuario con `!`.
