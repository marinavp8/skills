---
name: docker-traefik
description: "Instala Docker y Traefik v3 con Ansible en un servidor Ubuntu/Debian, con routing por labels y TLS de Let's Encrypt sobre nip.io o sslip.io. Úsala cuando se pida \"instala Docker y Traefik\", \"pon HTTPS en el servidor\" o preparar un host para desplegar apps con Compose."
---

# Docker + Traefik con Ansible

## Variables
| Variable | Por defecto | Nota |
|---|---|---|
| `acme_email` | ninguna | **Preguntar al usuario**; obligatoria con TLS |
| `public_ip` | `ansible_host` | IP que resolverá el dominio |
| `dns_suffix` | `nip.io` | alternativa: `sslip.io` |
| `acme_staging` | `true` | `false` solo cuando staging funcione |
| `tls_mode` | `letsencrypt` | `none` para IP privada o LAN |

## Procedimiento
1. Comprobar antes de instalar: `docker --version` y `ss -ltnp '( sport = :80 or sport = :443 )'`.
   Si otro proceso usa 80/443 o ya hay un stack en `~/docker-stack`, parar y preguntar.
2. `ansible-playbook -i inventory.ini ansible/site.yml -e acme_email=... [--check]`
3. Verificar: `curl -vk https://whoami.<ip-con-guiones>.<dns_suffix>`
4. Pasar a producción con `-e acme_staging=false` y verificar con `curl` sin `-k`.

## Añadir una app
Unirla a la red `web` y poner labels:
```yaml
services:
  app:
    image: ghcr.io/org/app:1.0
    networks: [web]
    labels:
      - traefik.enable=true
      - traefik.http.routers.app.rule=Host(`app.203-0-113-10.nip.io`)
      - traefik.http.routers.app.entrypoints=websecure
      - traefik.http.routers.app.tls.certresolver=le
      - traefik.http.services.app.loadbalancer.server.port=3000
networks:
  web:
    external: true
```

## Límites
- No publicar puertos de bases de datos ni el dashboard de Traefik sin autenticación.
- `cp compose.yml compose.yml.bak` antes de editar un stack existente.
- El socket de Docker da control del host aunque se monte en solo lectura.
