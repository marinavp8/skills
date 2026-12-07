#!/usr/bin/env bash
# Se ejecuta EN el hipervisor Linux (o macOS con VirtualBox). Lo invoca vm.sh por variables de entorno.
set -euo pipefail
umask 022   # libvirt y el rootfs necesitan permisos normales aunque vm.sh use 077
: "${ACTION:?}" "${HV:?}" "${NAME:?}"
die() { echo "ERROR: $*" >&2; exit 1; }
need() { for c in "$@"; do command -v "$c" >/dev/null || die "falta $c en el hipervisor"; done; }

if [ "$HV" = virtualbox ]; then DATA=$HOME/vm-hypervisor; else DATA=/var/lib/vm-hypervisor; fi
DIR=$DATA/vms/$NAME          # su existencia marca que la máquina la creó esta skill
CACHE=$DATA/cache
IMG_URL=https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64
lxcli() { command -v incus || command -v lxc; }
pve_id() { qm list | awk -v n="$NAME" '$2 == n {print $1}'; }

exists() {
  case $HV in
    kvm) virsh dominfo "$NAME" >/dev/null 2>&1 ;;
    lxc) "$(lxcli)" info "$NAME" >/dev/null 2>&1 ;;
    proxmox) [ -n "$(pve_id)" ] ;;
    virtualbox) VBoxManage showvminfo "$NAME" >/dev/null 2>&1 ;;
    firecracker) [ -f "/etc/systemd/system/vmh-$NAME.service" ] ;;
  esac
}

preflight() {
  case $HV in
    kvm) need virsh virt-install qemu-img wget; virsh list >/dev/null; [ -e /dev/kvm ] || die "no hay /dev/kvm" ;;
    lxc) [ -n "$(lxcli)" ] || die "falta LXD o Incus"; "$(lxcli)" list >/dev/null ;;
    proxmox) need qm pvesh wget ;;
    virtualbox) need VBoxManage curl; VBoxManage list vms >/dev/null ;;
    firecracker) need firecracker debootstrap mkfs.ext4 ip systemctl; [ -e /dev/kvm ] || die "no hay /dev/kvm" ;;
  esac
  [ "$(uname -m)" = x86_64 ] || die "solo se admite x86_64"
}

check_bridge() {
  [ -d "/sys/class/net/$1/bridge" ] || die "no existe el bridge $1. Créalo antes (ver hipervisores.md); la skill no cambia la red del host"
}

cloud_img() { # $1 = extensión
  mkdir -p "$CACHE"
  local f=$CACHE/noble.$1
  if [ ! -f "$f" ]; then
    if command -v wget >/dev/null; then wget -qO "$f.tmp" "$IMG_URL.$1"; else curl -fsSLo "$f.tmp" "$IMG_URL.$1"; fi
    mv "$f.tmp" "$f"
  fi
  echo "$f"
}

create_kvm() {
  local br=${BRIDGE:-br0}; check_bridge "$br"
  local base; base=$(cloud_img img)
  qemu-img create -q -f qcow2 -F qcow2 -b "$base" "$DIR/disk.qcow2" "${DISK}G"
  cp "$IN/seed.iso" "$DIR/seed.iso"
  virt-install --name "$NAME" --vcpus "$CPU" --memory "$RAM" --import \
    --disk "$DIR/disk.qcow2" --disk "$DIR/seed.iso,device=cdrom" \
    --os-variant detect=on,require=off --network "bridge=$br,model=virtio,mac=$MAC" \
    --graphics none --noautoconsole --autostart
}

create_lxc() {
  local br=${BRIDGE:-br0} c image=ubuntu:24.04; check_bridge "$br"
  c=$(lxcli)
  case $c in *incus) image=images:ubuntu/24.04/cloud ;; esac
  "$c" init "$image" "$NAME" \
    -c limits.cpu="$CPU" -c limits.memory="${RAM}MiB" \
    -c security.nesting=true -c security.syscalls.intercept.mknod=true -c security.syscalls.intercept.setxattr=true \
    -c boot.autostart=true \
    -c cloud-init.user-data="$(cat "$IN/user-data")" \
    -c cloud-init.network-config="$(cat "$IN/network-config")"
  "$c" config device add "$NAME" eth0 nic nictype=bridged parent="$br" name=eth0 hwaddr="$MAC"
  "$c" config device override "$NAME" root size="${DISK}GiB" || echo "AVISO: no se pudo limitar el disco"
  "$c" start "$NAME"
}

create_proxmox() {
  local br=${BRIDGE:-vmbr0} id base storage=${STORAGE:-local-lvm}; check_bridge "$br"
  id=$(pvesh get /cluster/nextid); base=$(cloud_img img)
  qm create "$id" --name "$NAME" --memory "$RAM" --cores "$CPU" --net0 "virtio=$MAC,bridge=$br" --onboot 1
  qm set "$id" --scsihw virtio-scsi-pci --scsi0 "$storage:0,import-from=$base"
  qm set "$id" --ide2 "$storage:cloudinit" --boot order=scsi0 --serial0 socket --vga serial0
  qm set "$id" --ciuser deploy --sshkeys "$IN/vm.pub" --ipconfig0 "ip=$IPCIDR,gw=$GW" --nameserver "$DNS"
  qm disk resize "$id" scsi0 "${DISK}G"
  qm start "$id"
}

create_virtualbox() {
  [ -n "${BRIDGE:-}" ] || { VBoxManage list bridgedifs | grep '^Name:' >&2; die "indica --bridge con una de esas interfaces"; }
  local base; base=$(cloud_img vmdk)
  VBoxManage clonemedium disk "$base" "$DIR/disk.vdi" --format VDI
  VBoxManage closemedium disk "$base"
  VBoxManage modifymedium disk "$DIR/disk.vdi" --resize $((DISK * 1024))
  cp "$IN/seed.iso" "$DIR/seed.iso"
  VBoxManage createvm --name "$NAME" --ostype Ubuntu_64 --basefolder "$DATA/vbox" --register
  VBoxManage modifyvm "$NAME" --cpus "$CPU" --memory "$RAM" --ioapic on \
    --nic1 bridged --bridgeadapter1 "$BRIDGE" --macaddress1 "$(echo "$MAC" | tr -d ':')" \
    --uart1 0x3F8 4 --uartmode1 disconnected
  VBoxManage storagectl "$NAME" --name SATA --add sata --portcount 2
  VBoxManage storageattach "$NAME" --storagectl SATA --port 0 --device 0 --type hdd --medium "$DIR/disk.vdi"
  VBoxManage storageattach "$NAME" --storagectl SATA --port 1 --device 0 --type dvddrive --medium "$DIR/seed.iso"
  VBoxManage startvm "$NAME" --type headless
}

create_firecracker() {
  local br=${BRIDGE:-br0}; check_bridge "$br"
  [ -f "$KERNEL" ] || die "no existe el kernel $KERNEL"
  local root=$CACHE/rootfs-noble
  if [ ! -f "$root/.completo" ]; then
    rm -rf "$root"; mkdir -p "$CACHE"
    debootstrap --variant=minbase --components=main,universe \
      --include=systemd-sysv,openssh-server,sudo,python3,iproute2,iptables,ca-certificates,curl,iputils-ping,udev \
      noble "$root" http://archive.ubuntu.com/ubuntu
    touch "$root/.completo"
  fi
  local r=$DIR/rootfs
  cp -a "$root" "$r"
  echo "$NAME" > "$r/etc/hostname"
  printf '127.0.0.1 localhost\n127.0.1.1 %s\n' "$NAME" > "$r/etc/hosts"
  rm -f "$r/etc/resolv.conf"; echo "nameserver $DNS" > "$r/etc/resolv.conf"
  mkdir -p "$r/etc/systemd/network"
  printf '[Match]\nName=eth0\n[Network]\nAddress=%s\nGateway=%s\n' "$IPCIDR" "$GW" > "$r/etc/systemd/network/10-eth0.network"
  chroot "$r" systemctl enable systemd-networkd ssh
  chroot "$r" useradd -m -s /bin/bash deploy
  echo 'deploy ALL=(ALL) NOPASSWD:ALL' > "$r/etc/sudoers.d/deploy"; chmod 440 "$r/etc/sudoers.d/deploy"
  install -d -m 700 "$r/home/deploy/.ssh"
  install -m 600 "$IN/vm.pub" "$r/home/deploy/.ssh/authorized_keys"
  chroot "$r" chown -R deploy:deploy /home/deploy/.ssh
  chroot "$r" ssh-keygen -A
  truncate -s "${DISK}G" "$DIR/rootfs.ext4"
  mkfs.ext4 -q -F -d "$r" "$DIR/rootfs.ext4"
  rm -rf "$r"
  cp "$KERNEL" "$DIR/vmlinux"
  local tap; tap=fc$(echo "$MAC" | tr -d ':' | tail -c 9)
  cat > "$DIR/config.json" <<J
{
  "boot-source": {"kernel_image_path": "$DIR/vmlinux", "boot_args": "console=ttyS0 reboot=k panic=1 pci=off net.ifnames=0"},
  "drives": [{"drive_id": "rootfs", "path_on_host": "$DIR/rootfs.ext4", "is_root_device": true, "is_read_only": false}],
  "network-interfaces": [{"iface_id": "eth0", "guest_mac": "$MAC", "host_dev_name": "$tap"}],
  "machine-config": {"vcpu_count": $CPU, "mem_size_mib": $RAM}
}
J
  local ipbin; ipbin=$(command -v ip)
  cat > "/etc/systemd/system/vmh-$NAME.service" <<U
[Unit]
Description=microVM $NAME
After=network-online.target
[Service]
ExecStartPre=-$ipbin link del $tap
ExecStartPre=$ipbin tuntap add dev $tap mode tap
ExecStartPre=$ipbin link set $tap master $br up
ExecStart=$(command -v firecracker) --no-api --config-file $DIR/config.json
ExecStopPost=-$ipbin link del $tap
[Install]
WantedBy=multi-user.target
U
  systemctl daemon-reload
  systemctl enable --now "vmh-$NAME.service"
}

destroy() {
  if [ ! -d "$DIR" ]; then
    ! exists 2>/dev/null || die "$NAME no tiene marca en $DIR: no la creó esta skill, no se borra"
    return 0   # la creación falló antes de crear nada
  fi
  preflight
  if exists; then
    case $HV in
      kvm) virsh destroy "$NAME" >/dev/null 2>&1 || true; virsh undefine "$NAME" --nvram 2>/dev/null || virsh undefine "$NAME" ;;
      lxc) "$(lxcli)" delete "$NAME" --force ;;
      proxmox) id=$(pve_id); qm stop "$id" || true; qm destroy "$id" --purge ;;
      virtualbox) VBoxManage controlvm "$NAME" poweroff >/dev/null 2>&1 || true; sleep 3; VBoxManage unregistervm "$NAME" --delete ;;
      firecracker) systemctl disable --now "vmh-$NAME.service"; rm -f "/etc/systemd/system/vmh-$NAME.service"; systemctl daemon-reload ;;
    esac
  fi
  rm -rf "$DIR"
}

status() {
  if [ ! -d "$DIR" ] && ! exists 2>/dev/null; then echo VMH_AUSENTE; return; fi
  preflight
  if ! exists; then echo VMH_AUSENTE; return; fi
  case $HV in
    kvm) virsh dominfo "$NAME"; virsh domiflist "$NAME" ;;
    lxc) "$(lxcli)" info "$NAME"; "$(lxcli)" config device show "$NAME" ;;
    proxmox) qm config "$(pve_id)"; qm status "$(pve_id)" ;;
    virtualbox) VBoxManage showvminfo "$NAME" | grep -E '^(Name|State|Number of CPUs|Memory size|NIC 1)' ;;
    firecracker) systemctl status "vmh-$NAME.service" --no-pager -n 5; cat "$DIR/config.json" ;;
  esac
}

# Comprobaciones previas: no cambian nada.
comprobar() {
  preflight
  ! exists || die "ya hay una máquina llamada $NAME"
  [ ! -e "$DIR" ] || die "ya existe $DIR"
  if [ "$HV" != virtualbox ]; then
    local br=$BRIDGE p fisica=0
    [ -n "$br" ] || { br=br0; [ "$HV" != proxmox ] || br=vmbr0; }
    case $br in virbr*|lxdbr*|incusbr*|docker*) die "$br es una red NAT: usa un bridge sobre la interfaz física" ;; esac
    check_bridge "$br"
    for p in /sys/class/net/"$br"/brif/*; do
      [ ! -e "/sys/class/net/${p##*/}/device" ] || fisica=1
    done
    [ $fisica = 1 ] || echo "AVISO: $br no tiene una interfaz física directa (correcto solo si cuelga de un bond o VLAN)"
  fi
  [ "$HV" != firecracker ] || [ -f "$KERNEL" ] || die "no existe el kernel $KERNEL"
  if [ -r /proc/meminfo ]; then
    local libre; libre=$(awk '/^MemAvailable/ {print int($2/1024)}' /proc/meminfo)
    [ "$libre" -ge "$RAM" ] || die "memoria disponible ${libre} MB, se piden ${RAM} MB"
    local disco; disco=$(df -Pk /var/lib | awk 'NR==2 {print int($4/1048576)}')
    [ "$disco" -ge "$DISK" ] || die "disco libre ${disco} GB, se piden ${DISK} GB"
  fi
  echo "Hipervisor: requisitos correctos"
}

case $ACTION in
  comprobar) comprobar ;;
  crear)
    preflight
    ! exists || die "ya hay una máquina llamada $NAME"
    [ ! -e "$DIR" ] || die "ya existe $DIR"
    mkdir -p "$DIR"
    "create_$HV" ;;
  borrar) destroy ;;
  estado) status ;;
  *) die "acción desconocida: $ACTION" ;;
esac
