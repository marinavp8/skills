# Se ejecuta EN el hipervisor Windows (Hyper-V o VirtualBox). Hyper-V exige sesion de administrador.
# Solo ASCII: Windows PowerShell 5.1 interpreta mal UTF-8 sin BOM.
param(
  [Parameter(Mandatory)][ValidateSet('comprobar','crear','borrar','estado')][string]$Accion,
  [Parameter(Mandatory)][ValidateSet('hyperv','virtualbox')][string]$Hipervisor,
  [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{1,30}$')][string]$Nombre,
  [int]$Cpu = 2, [int]$RamMB = 4096, [int]$DiscoGB = 20,
  [string]$Mac, [string]$Red
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Data  = if ($Hipervisor -eq 'hyperv') { "$env:ProgramData\vm-hypervisor" } else { "$env:USERPROFILE\vm-hypervisor" }
$Dir   = "$Data\vms\$Nombre"      # marca de que la maquina la creo esta skill
$Cache = "$Data\cache"
$Url   = 'https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64'

function VBox {
  $exe = "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe"
  if (-not (Test-Path $exe)) { throw "No esta VirtualBox en $exe" }
  & $exe @args
  if ($LASTEXITCODE -ne 0) { throw "VBoxManage fallo: $args" }
}

function Test-Vm {
  if ($Hipervisor -eq 'hyperv') { return [bool](Get-VM -Name $Nombre -ErrorAction SilentlyContinue) }
  return [bool](VBox list vms | Select-String -SimpleMatch "`"$Nombre`"")
}

function Get-Image($ext) {
  New-Item -ItemType Directory -Force -Path $Cache | Out-Null
  $f = "$Cache\noble.$ext"
  if (-not (Test-Path $f)) {
    Invoke-WebRequest -UseBasicParsing -Uri "$Url.$ext" -OutFile "$f.tmp"
    Move-Item "$f.tmp" $f
  }
  return $f
}

function New-HyperV {
  if (-not (Get-Command New-VM -ErrorAction SilentlyContinue)) { throw 'Hyper-V no esta disponible' }
  if (-not (Get-Command qemu-img -ErrorAction SilentlyContinue)) { throw 'Falta qemu-img en el host (convierte la imagen a VHDX)' }
  $externos = @(Get-VMSwitch -SwitchType External)
  $sw = if ($Red) { $externos | Where-Object Name -eq $Red } else { $externos | Select-Object -First 1 }
  if (-not $sw) { throw 'No hay un switch EXTERNO (puente). Crealo antes; no se usa Default Switch porque es NAT' }
  $img = Get-Image 'img'
  $vhdx = "$Dir\disk.vhdx"
  qemu-img convert -O vhdx -o subformat=dynamic $img $vhdx
  if ($LASTEXITCODE -ne 0) { throw 'qemu-img fallo' }
  fsutil sparse setflag $vhdx 0 | Out-Null
  Resize-VHD -Path $vhdx -SizeBytes ($DiscoGB * 1GB)
  Copy-Item "$PSScriptRoot\seed.iso" "$Dir\seed.iso"
  New-VM -Name $Nombre -Generation 2 -MemoryStartupBytes ($RamMB * 1MB) -VHDPath $vhdx -SwitchName $sw.Name -Path $Dir | Out-Null
  Set-VMProcessor $Nombre -Count $Cpu
  Set-VMMemory $Nombre -DynamicMemoryEnabled $false
  Set-VMNetworkAdapter $Nombre -StaticMacAddress ($Mac -replace ':', '')
  Set-VMFirmware $Nombre -SecureBootTemplate MicrosoftUEFICertificateAuthority
  Add-VMDvdDrive $Nombre -Path "$Dir\seed.iso"
  Set-VMFirmware $Nombre -FirstBootDevice (Get-VMHardDiskDrive $Nombre)
  Start-VM $Nombre
}

function New-VBox {
  if (-not $Red) { VBox list bridgedifs | Select-String '^Name:'; throw 'Indica --bridge con una de esas interfaces' }
  $img = Get-Image 'vmdk'
  VBox clonemedium disk $img "$Dir\disk.vdi" --format VDI
  VBox closemedium disk $img
  VBox modifymedium disk "$Dir\disk.vdi" --resize ($DiscoGB * 1024)
  Copy-Item "$PSScriptRoot\seed.iso" "$Dir\seed.iso"
  VBox createvm --name $Nombre --ostype Ubuntu_64 --basefolder "$Data\vbox" --register
  VBox modifyvm $Nombre --cpus $Cpu --memory $RamMB --ioapic on --nic1 bridged --bridgeadapter1 $Red --macaddress1 ($Mac -replace ':', '') --uart1 0x3F8 4 --uartmode1 disconnected
  VBox storagectl $Nombre --name SATA --add sata --portcount 2
  VBox storageattach $Nombre --storagectl SATA --port 0 --device 0 --type hdd --medium "$Dir\disk.vdi"
  VBox storageattach $Nombre --storagectl SATA --port 1 --device 0 --type dvddrive --medium "$Dir\seed.iso"
  VBox startvm $Nombre --type headless
}

switch ($Accion) {
  'comprobar' {
    if (Test-Vm) { throw "Ya hay una maquina llamada $Nombre" }
    if (Test-Path $Dir) { throw "Ya existe $Dir" }
    if ($Hipervisor -eq 'hyperv') {
      if (-not (Get-Command qemu-img -ErrorAction SilentlyContinue)) { throw 'Falta qemu-img en el host' }
      $ext = @(Get-VMSwitch -SwitchType External)
      if ($Red) { $ext = @($ext | Where-Object Name -eq $Red) }
      if (-not $ext) { throw 'No hay un switch EXTERNO (puente)' }
    } elseif (-not $Red) { throw 'Indica --bridge con la interfaz fisica' }
    $libre = [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)
    if ($libre -lt $RamMB) { throw "Memoria libre $libre MB, se piden $RamMB MB" }
    'Hipervisor: requisitos correctos'
  }
  'crear' {
    if (Test-Vm) { throw "Ya hay una maquina llamada $Nombre" }
    if (Test-Path $Dir) { throw "Ya existe $Dir" }
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    if ($Hipervisor -eq 'hyperv') { New-HyperV } else { New-VBox }
  }
  'borrar' {
    if (-not (Test-Path $Dir)) {
      $hay = $false
      try { $hay = Test-Vm } catch { Write-Host 'Hipervisor no disponible' }
      if ($hay) { throw "$Nombre no tiene marca en ${Dir}: no se borra" }
      break
    }
    if (Test-Vm) {
      if ($Hipervisor -eq 'hyperv') {
        Stop-VM -Name $Nombre -TurnOff -Force -ErrorAction SilentlyContinue
        Remove-VM -Name $Nombre -Force
      } else {
        try { VBox controlvm $Nombre poweroff } catch { Write-Host 'Ya estaba apagada' }
        Start-Sleep 3
        VBox unregistervm $Nombre --delete
      }
    }
    Remove-Item -Recurse -Force $Dir
  }
  'estado' {
    $hay = $false
    try { $hay = Test-Vm } catch { if (Test-Path $Dir) { throw } }
    if (-not $hay) { 'VMH_AUSENTE'; break }
    if ($Hipervisor -eq 'hyperv') {
      Get-VM $Nombre | Format-List Name, State, ProcessorCount, MemoryStartup
      Get-VMNetworkAdapter $Nombre | Format-List SwitchName, MacAddress
    } else {
      VBox showvminfo $Nombre | Select-String '^(Name|State|Number of CPUs|Memory size|NIC 1)'
    }
  }
}
