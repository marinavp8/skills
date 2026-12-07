# Requisitos por hipervisor

Nube: `terraform` y la CLI del proveedor con sesión (`aws`, `az` o `gcloud`; en GCP además
`application-default login`), `ansible-playbook`, `ssh` y `curl`.

| Dónde | Necesita |
|---|---|
| Equipo de control | `ssh`, `ansible-playbook`, `curl`; `hdiutil` (macOS) o `genisoimage` |
| Linux (local o remoto) | `sudo` sin contraseña (salvo VirtualBox) |
| `kvm` | `/dev/kvm`, `virsh`, `virt-install`, `qemu-img`, `wget`, bridge |
| `lxc` | LXD o Incus inicializado, bridge del host |
| `firecracker` | `/dev/kvm`, `firecracker`, `debootstrap`, `e2fsprogs`, bridge, un `vmlinux` |
| `proxmox` | `qm`; bridge `vmbr0`; storage `local-lvm` |
| `virtualbox` | `VBoxManage`; interfaz física cableada |
| `hyperv` | OpenSSH Server, usuario administrador, `qemu-img` en el PATH, switch **externo** |

## Bridge en Linux (netplan)
Cambiar la red de un host remoto puede dejarlo inaccesible. Copia previa, `netplan try` (revierte solo) y
permiso del usuario.
```yaml
network:
  version: 2
  ethernets:
    eno1: {dhcp4: false}
  bridges:
    br0:
      interfaces: [eno1]
      dhcp4: true
```

### Con reversión automática (host remoto)
Probado en un Ubuntu con systemd-networkd e IP fija. Antes: comprobar que nada dependa del nombre de la
interfaz (`iptables-save`, `ufw status`, `grep -r <interfaz> /etc`). En `br0` poner la IP, rutas, DNS y la
**misma MAC** de la interfaz física, y quitárselos a esta. Con el fichero nuevo escrito:
```bash
B=/root/netplan-antes-br0   # aquí: copia del fichero anterior y revertir.sh (restaura, borra br0, netplan apply)
netplan generate                                                  # valida sin aplicar
systemd-run --unit=vmh-rollback --on-active=180 $B/revertir.sh    # primero la reversión
systemd-run --unit=vmh-apply --on-active=3 netplan apply          # aplicar sin depender de la sesión SSH
# reconectar y comprobar gateway, Internet, contenedores y VMs; solo entonces:
systemctl stop vmh-rollback.timer
```
Ejemplo completo: `test/hypervisor-kvm/crear-br0.sh` del repositorio de pruebas (valores de ese host).

## Portainer
Si no se crea el administrador poco después de arrancar, bloquea el asistente: reiniciar su contenedor.

## Switch externo en Hyper-V
Corta la red unos segundos; mejor hacerlo desde la consola del host.
```powershell
Get-NetAdapter
New-VMSwitch -Name externo -NetAdapterName "Ethernet" -AllowManagementOS $true
```

## Windows remoto: la clave
Para usuarios administradores, OpenSSH lee `C:\ProgramData\ssh\administrators_authorized_keys`,
no `~\.ssh\authorized_keys`.

## Firecracker
- `--kernel` es un `vmlinux` sin comprimir ya presente en el host. La guía oficial
  (`getting-started.md` del repositorio de Firecracker) indica cómo descargar uno.
- Docker exige en ese kernel cgroups, overlayfs, bridge, veth y netfilter. Los kernels mínimos pueden no
  traerlos: si Docker no arranca, hace falta otro kernel.
- La primera vez se construye el rootfs con `debootstrap` (varios minutos).

## LXC
Es un contenedor de sistema, no una VM: comparte el kernel del host. Se activa `security.nesting` para Docker.
