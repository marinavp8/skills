---
name: vm-hypervisor
description: "Crea, valida o borra una máquina Linux con Docker y Traefik (Ansible), túnel SSH y evidencias: en un hipervisor local o remoto (KVM, LXC, Firecracker, Proxmox, VirtualBox, Hyper-V) con red en puente, o como máquina spot en la nube con Terraform (AWS, Azure, GCP) con IP pública y TLS de Let's Encrypt. Úsala cuando se pida \"crea una VPS/VM en la máquina X\", \"crea una máquina spot\", \"una VM barata en la nube\", \"borra la VM\" o \"abre el túnel a la VM\"."
argument-hint: "[--comprobar|--instalar|--borrar|--tunel|--cerrar-tunel|--validar|--informe] <nombre>"
---

# Máquinas en un hipervisor propio o en la nube

**Primero decidir dónde** (preguntar si no se deduce): hipervisor propio (`--hipervisor`) o nube (`--cloud`).
Lo único que cambia es quién crea la máquina: el hipervisor o Terraform. Ansible, túnel, validación,
borrado e informe son los mismos. La sección "Nube" indica lo que difiere.

Todo pasa por `scripts/vm.sh` (rutas relativas a la carpeta de esta skill). Se ejecuta en macOS, Linux o WSL.

## Acciones según el parámetro
| Parámetro | Qué hace |
|---|---|
| (ninguno) / `--crear` | Crea, instala con Ansible, abre el túnel y valida |
| `--borrar` | Cierra el túnel, borra la máquina y deja evidencia |
| `--tunel` | Abre (o reabre) el túnel |
| `--cerrar-tunel` | Lo cierra |
| `--instalar` | Repite Ansible, túnel y validación en una máquina ya creada |
| `--validar` | Repite las comprobaciones y genera evidencias nuevas |
| `--comprobar` | Requisitos, red e IP con las opciones de crear, sin crear nada |
| `--informe` | HTML de actividad, llamadas y tokens (`--salida fichero.html`) |

## Compatibilidad
| Sistema del hipervisor | `--hipervisor` |
|---|---|
| Linux | `kvm`, `lxc` (LXD o Incus), `firecracker`, `proxmox`, `virtualbox` |
| Windows | `hyperv`, `virtualbox` |
| macOS | `virtualbox` (solo Intel) |

Cada uno funciona en local (`--host local`) o remoto por SSH. Windows local: desde WSL en terminal de administrador.

## Hipervisor: datos que hay que preguntar (con AskUserQuestion, solo lo que falte)
1. Nombre de la máquina.
2. Local o remoto. Si es remoto: host (alias o `usuario@host`) y **qué clave privada usar**.
   Preguntarlo siempre, aunque `~/.ssh/config` tenga una. Se puede listar `ls ~/.ssh` para ofrecer
   opciones; **nunca leer ni copiar el contenido** de una clave privada.
3. Sistema del hipervisor e hipervisor (se puede detectar, ver abajo).
4. IP libre de la LAN con prefijo, gateway y bridge/switch/interfaz.
5. vCPU / RAM / disco (2 / 4096 MB / 20 GB).
6. Extras opcionales: `basicos`, `fail2ban`, `node-exporter`, `portainer`, `postgres`, `redis`.

## Procedimiento
1. **Acceso** (remoto): `ssh -i <clave> -o IdentitiesOnly=yes <host> hostname`.
   Hosts Windows/PowerShell: usar Terminal.app, la integración de Warp rompe la sesión.
   Si el host aún no está en `known_hosts`, esta primera conexión la hace el usuario para verificar la huella.
   Si la clave tiene passphrase, el usuario la carga antes con `! ssh-add <clave>`.
2. **Detectar** (solo lectura). Linux: `command -v virsh lxc incus firecracker qm VBoxManage; ip -br link; ip route`.
   Windows: `Get-Command New-VM; Get-VMSwitch`.
3. **Requisitos**: ver `hipervisores.md`. Si falta algo en el host (paquetes, bridge, switch), explicarlo
   y pedir permiso; no instalar ni tocar su red por cuenta propia.
4. **Plan y comprobación**: ejecutar con `--plan`, y después `--comprobar` con las mismas opciones.
   Enseñar ambos resultados y esperar confirmación. Si `--comprobar` falla, no seguir.
5. **Crear**:
   ```bash
   scripts/vm.sh --nombre lab1 --hipervisor kvm --host usuario@servidor --clave ~/.ssh/mi_clave \
     --ip 192.168.1.60/24 --gateway 192.168.1.1 --bridge br0 --extras basicos,portainer
   ```
   Para Windows añadir `--so-host windows`; para Firecracker, `--kernel /ruta/vmlinux`.
6. **Entregar**: comando SSH, URLs del túnel, ruta de `RESUMEN.md` y las comprobaciones fallidas si las hay.
7. **Informe**: al terminar todo el trabajo, `scripts/vm.sh --informe --nombre <vm>` y dar la ruta.

## Nube (spot con Terraform)
Preguntar, con AskUserQuestion, lo que falte:
1. Nombre, proveedor y región; perfil (aws), suscripción (azure) o proyecto y zona (gcp).
2. **Email para Let's Encrypt**. Preguntarlo siempre: no deducirlo de git, del sistema ni de la sesión.
3. **Origen permitido para SSH**: recomendar solo la IP actual (`curl -s https://checkip.amazonaws.com` + `/32`).
4. Tipo, disco y extras.

| Proveedor | Tipo por defecto (4 vCPU, 8 GB) | Disco | Usuario SSH |
|---|---|---|---|
| aws | `c6a.xlarge` | 20 GB | `ubuntu` |
| azure | `Standard_F4s_v2` | **30 GB** (mínimo de la imagen; avisar) | `azureuser` |
| gcp | `e2-custom-4-8192` | 20 GB | `deploy` |

1. `scripts/vm.sh --comprobar ...`: comprueba la sesión y ejecuta `init`, `validate` y `plan`. Sin sesión,
   el usuario hace el login con `!`.
2. **Enseñar el plan y el coste aproximado** (consultar el precio spot actual, no de memoria) y esperar un "sí".
3. Solo entonces crear con `--si`:
   ```bash
   scripts/vm.sh --nombre demo --cloud aws --region eu-west-1 --perfil <perfil> \
     --ssh-cidr <ip>/32 --email <email> --si
   ```
4. El certificado es de **staging**. Cuando la validación pase:
   `scripts/vm.sh --instalar --nombre demo --email <email> --acme-produccion`

- **Spot**: el proveedor puede interrumpirla. Se detiene, no se borra; disco e IP siguen costando. No guardar
  datos sin copia.
- **nip.io** convierte la IP pública en nombre (`whoami.203-0-113-10.nip.io`). Si Let's Encrypt limita las
  emisiones, `--sufijo-dns sslip.io`. Sin certificado: `--sin-tls`.
- Puertos 80 y 443 abiertos a Internet; 22 solo desde `--ssh-cidr`. Los extras escuchan en `127.0.0.1`.
- El **estado de Terraform** vive en `~/.vm-hypervisor/<nombre>/terraform/`. No borrar esa carpeta a mano:
  quedarían recursos facturando sin forma de destruirlos desde aquí.
- Nunca crear ni borrar sin confirmación en ese momento. Tras borrar, comprobar en el proveedor que no queda
  nada facturando (en AWS, también la solicitud spot).
- No imprimir ni commitear credenciales, estado de Terraform ni claves.

## Red del hipervisor: puente, nunca NAT
La máquina recibe una IP fija de la LAN. No usar `virbr0`, `lxdbr0`, Default Switch de Hyper-V ni NAT de
VirtualBox: son NAT. La interfaz Wi-Fi no suele admitir puente.

## Túnel (se crea siempre)
`ssh -L` en `127.0.0.1` hasta la VM, saltando por el hipervisor si es remoto: HTTP de Traefik en 8080 y un
puerto por cada extra. Si un puerto está ocupado se usa el siguiente libre.
Probar: `curl -H 'Host: whoami.<ip-con-guiones>.nip.io' http://127.0.0.1:8080/`

## Borrar
`scripts/vm.sh --borrar --nombre lab1`. Destruye los discos: confirmar con el usuario antes y solo entonces
añadir `--si`. Solo borra máquinas creadas por esta skill.

## Evidencias
`~/.vm-hypervisor/<nombre>/evidencias/<fecha>/`: `RESUMEN.md`, una salida por comprobación y `ansible.log`.
Las de borrado, en `~/.vm-hypervisor/evidencias-borrado/`, donde `--borrar`
mueve también las de validación para que no se pierdan. Informar el resultado real: no dar por buena una
validación con fallos.

## Informe de actividad
`~/.vm-hypervisor/informes/<vm>.html`. Se genera solo al crear, validar y borrar; `--informe` lo actualiza.
- Skill: ejecuciones, fases con duración y resultado, llamadas SSH/SCP, recap de Ansible y validación.
- Sesión de Claude Code: llamadas al modelo y a herramientas, errores y tokens por petición, herramienta y
  modelo. Sale del transcript de `$CLAUDE_CODE_SESSION_ID`.

Contiene el principio de cada petición del usuario: revisarlo antes de compartirlo. No publicarlo sin permiso.

## Reglas para no repetir fallos
Salen de pruebas reales; cada una de las tres primeras tiene una prueba en `tests/regresion.sh`.
1. El equipo de control puede estar en otra red: todo lo de la LAN se comprueba **desde el hipervisor**.
2. Toda conexión a la VM, por nombre **o por IP**, salta por el hipervisor.
3. Un proceso que queda en segundo plano no hereda la salida (`</dev/null >/dev/null 2>log`).
4. Host que no responde: mirar `tailscale status`. Puede haber nodos distintos con el mismo nombre; pedir
   al usuario el nombre completo de la tailnet y no insistir con una IP apagada.
5. Sin bridge no se improvisa NAT ni se toca la red sin permiso: seguir `hipervisores.md` (con reversión).
6. IP fija: que no responda a ping no basta; pedir confirmación de que está fuera del rango DHCP.
7. Una creación fallida se limpia con `--borrar` antes de reintentar.
8. Antes de modificar la skill y después: `tests/regresion.sh`. Un fallo nuevo se corrige **y** se le añade prueba.

## Estado y secretos
`~/.vm-hypervisor/<nombre>/` guarda `vm.env`, `ssh_config` y una clave nueva y propia de la VM. No se modifica
`~/.ssh/config`. Las contraseñas de los extras se generan dentro de la VM, en `/opt/extras/.env`.

## Límites
- No apagar, borrar ni redimensionar máquinas que no haya creado esta skill.
- En hipervisor propio Traefik queda en HTTP: con IP privada no hay Let's Encrypt por HTTP-01.
- Solo x86_64.
