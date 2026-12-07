# Skills para los proyectos del curso (nov-2026)

Fuente de los proyectos: `~/ia4dev-software/nov-2026-proyectos/index.html`.

## Infraestructura base (con código)
| Skill | Para qué |
|---|---|
| `vm-hypervisor` | Máquina en hipervisor local o remoto (KVM, LXC, Firecracker, Proxmox, Hyper-V, VirtualBox) o spot en AWS, Azure o GCP con Terraform; Docker, Traefik, túnel, evidencias e informe |
| `tunel-acceso` | Túneles para llegar a máquinas y servicios |
| `docker-traefik` | Docker y Traefik con Ansible, TLS sobre nip.io |
| `instalar-temps` | Instala Temps (local, servidor o nube) y despliega el primer proyecto con la guía oficial |

## Por bloque de proyectos (guías de procedimiento)
| Bloque | Skills |
|---|---|
| Setup | `gitlab-cicd`, `tunel-acceso`, `docker-traefik`, `secretos`, `identidad-oidc` |
| Especificación | `especificacion-sdd` |
| Infraestructura | `docker-traefik`, `vm-hypervisor`, `cloud-aws`, `identidad-oidc`, `secretos`, `kubernetes`, `observabilidad` |
| Desarrollo | `apps-api-frontend`, `datos-y-colas`, `identidad-oidc`, `observabilidad` |
| IA | `proyectos-ia`, `datos-y-colas` |
| Automatización | `automatizacion-puesto`, `proyectos-ia` |
| Seguridad | `seguridad-laboratorio`, `observabilidad` |

OpenStack (proyecto de infraestructura) no tiene skill propia todavía.

## Instalar
Claude Code las lee de `.claude/skills/` (proyecto) o `~/.claude/skills/` (usuario):

```bash
mkdir -p ~/.claude/skills
for d in "$PWD"/*/; do ln -s "${d%/}" ~/.claude/skills/; done   # ejecutar dentro de skills/
```

## Ejemplos
- "Crea una VPS en el hipervisor de `<host>` con Docker y Traefik y prepárame un túnel"
- "Crea una máquina spot en AWS para el proyecto demo"

## Estado
- Terraform (aws, azure, gcp), dentro de `vm-hypervisor`: `validate` correcto. Con `vm.sh` no se ha creado nada en la nube.
- Ansible: `--syntax-check` correcto; la plantilla Compose valida. No se ha ejecutado en un servidor.
- Scripts shell: solo sintaxis. `vm-hypervisor`: probada de verdad solo con KVM remoto (`test/hypervisor-kvm/`); el resto de hipervisores, sin probar.
