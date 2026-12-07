<#
Windows 11 Pro/Enterprise: prepare Hyper-V and create the Ubuntu 24.04 VM.
Run in an elevated PowerShell. If Hyper-V was just enabled, reboot and run again.

Example:
  .\create-hyperv-vm-win11.ps1 -IsoPath "D:\ISO\ubuntu-24.04-live-server-amd64.iso"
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

$caption = (Get-CimInstance Win32_OperatingSystem).Caption
if ($caption -like '*Home*') {
    throw "Windows 11 Home does not include Hyper-V. Use Pro/Enterprise/Education."
}

$feature = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -ErrorAction SilentlyContinue
if (-not $feature -or $feature.State -ne 'Enabled') {
    Write-Host "Enabling Hyper-V feature. A reboot is required."
    Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart | Out-Null
    Write-Host "Hyper-V enabled. Reboot the PC, then run this script again to create the VM."
    exit 0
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
        $nic = Get-NetAdapter | Where-Object {
            $_.Status -eq 'Up' -and
            $_.InterfaceDescription -notlike '*Hyper-V*' -and
            $_.InterfaceDescription -notlike '*Wireless*' -and
            $_.InterfaceDescription -notlike '*Wi-Fi*'
        } | Select-Object -First 1
    } else {
        $nic = Get-NetAdapter -Name $AdapterName -ErrorAction SilentlyContinue
    }
    if (-not $nic) {
        throw "No wired LAN adapter found. Specify -AdapterName with your LAN adapter name."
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
Write-Host "Do NOT use the built-in Default Switch: it is NAT-only and LAN clients cannot reach the VM."
Write-Host "After install, set a static intranet IP, copy the package to the VM, and run install.sh."
