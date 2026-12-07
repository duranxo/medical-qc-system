<#
Run this script in an elevated PowerShell on Windows Server 2016.
Example:
  .\create-hyperv-vm.ps1 -IsoPath "D:\ISO\ubuntu-24.04-live-server-amd64.iso"
#>
param(
    [string]$VmName = "MedicalQC-Ubuntu",
    [string]$VhdxPath = "D:\HyperV\MedicalQC\MedicalQC.vhdx",
    [string]$IsoPath = "D:\ISO\ubuntu-24.04-live-server-amd64.iso",
    [string]$SwitchName = "MedicalQC-External",
    [string]$AdapterName = "",
    [int]$MemoryGB = 4,
    [int]$VhdxGB = 60,
    [int]$CpuCount = 2
)

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Please run PowerShell as Administrator."
}

if (-not (Test-Path -LiteralPath $IsoPath)) {
    throw "Ubuntu ISO not found: $IsoPath"
}

$parent = Split-Path -Parent $VhdxPath
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

$switch = Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue
if (-not $switch) {
    if ([string]::IsNullOrWhiteSpace($AdapterName)) {
        $nic = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -notlike '*Hyper-V*' } | Select-Object -First 1
    } else {
        $nic = Get-NetAdapter -Name $AdapterName -ErrorAction SilentlyContinue
    }
    if (-not $nic) {
        throw "No physical NIC found. Specify -AdapterName with your LAN adapter name."
    }
    Write-Host "Creating external switch $SwitchName on NIC $($nic.Name)"
    New-VMSwitch -Name $SwitchName -NetAdapterName $nic.Name -AllowManagementOS $true | Out-Null
}

if (Get-VM -Name $VmName -ErrorAction SilentlyContinue) {
    throw "VM $VmName already exists. Rename it or remove the old VM first."
}

Write-Host "Creating VM $VmName ..."
New-VM -Name $VmName -Generation 2 -MemoryStartupBytes ($MemoryGB * 1GB) -NewVHDPath $VhdxPath -NewVHDSizeBytes ($VhdxGB * 1GB) -SwitchName $SwitchName | Out-Null
Set-VMProcessor -VMName $VmName -Count $CpuCount
Set-VMMemory -VMName $VmName -DynamicMemoryEnabled $true -MinimumBytes (2GB) -StartupBytes ($MemoryGB * 1GB) -MaximumBytes ($MemoryGB * 1GB)
Add-VMDvdDrive -VMName $VmName -Path $IsoPath
$dvd = Get-VMDvdDrive -VMName $VmName | Select-Object -First 1
Set-VMFirmware -VMName $VmName -FirstBootDevice $dvd
Start-VM -Name $VmName

Write-Host ""
Write-Host "VM created and started. Connect with Hyper-V Manager and install Ubuntu 24.04 Server."
Write-Host "Suggested hostname: medical-qc. Create user 'admin' and enable OpenSSH Server."
Write-Host "After install, set a static intranet IP, then copy the package to the VM and run install.sh."
