function Get-WOInstalledSoftware {
    [CmdletBinding()]
    param()
    $paths = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*')
    $items = foreach ($path in $paths) { Get-ItemProperty -Path $path -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | Select-Object -ExpandProperty DisplayName }
    return @($items | Sort-Object -Unique)
}

function Get-WOHardwareInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $os = Get-CimInstance Win32_OperatingSystem
    $computer = Get-CimInstance Win32_ComputerSystem
    $processors = @(Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed)
    $video = @(Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, AdapterRAM, CurrentHorizontalResolution, CurrentVerticalResolution, CurrentRefreshRate)
    $disks = @(Get-CimInstance Win32_DiskDrive | Select-Object Model, InterfaceType, MediaType, Size, FirmwareRevision)
    $adapters = @(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -and $_.NetEnabled } | Select-Object Name, MACAddress, Speed, NetConnectionStatus)
    $software = Get-WOInstalledSoftware
    $featureState = if (Test-WOCommand -Name Get-WindowsOptionalFeature) { Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -ErrorAction SilentlyContinue } else { $null }
    $inventory = [pscustomobject]@{
        OperatingSystem = [pscustomobject]@{ Caption = $os.Caption; Version = $os.Version; Build = $os.BuildNumber; Uefi = (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'); SecureBoot = $null }
        CPU = $processors
        Memory = [pscustomobject]@{ TotalGB = [math]::Round($computer.TotalPhysicalMemory / 1GB, 2); Modules = @(Get-CimInstance Win32_PhysicalMemory | Select-Object Manufacturer, Capacity, Speed, ConfiguredClockSpeed) }
        GPU = [pscustomobject]@{ Adapters = $video; Nvidia = [bool]($video.Name -match 'NVIDIA'); AMD = [bool]($video.Name -match 'AMD|Radeon') }
        Storage = $disks
        Network = $adapters
        Monitor = @(Get-CimInstance Win32_DesktopMonitor -ErrorAction SilentlyContinue | Select-Object Name, ScreenWidth, ScreenHeight, RefreshRate)
        HyperV = [pscustomobject]@{ Enabled = [bool]($featureState -and $featureState.State -eq 'Enabled'); Vbs = [bool](Get-CimInstance Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard -ErrorAction SilentlyContinue) }
        Software = [pscustomobject]@{ Docker = [bool]($software -match '^Docker Desktop'); WSL = [bool](Test-WOCommand -Name wsl.exe); MySQL = [bool]($software -match 'MySQL'); NodeJS = [bool]($software -match 'Node.js'); Python = [bool]($software -match 'Python'); VSCode = [bool]($software -match 'Visual Studio Code'); Ollama = [bool]($software -match 'Ollama'); Claude = [bool]($software -match 'Claude'); OBS = [bool]($software -match 'OBS Studio'); TikTokLiveStudio = [bool]($software -match 'TikTok LIVE Studio') }
    }
    try { $inventory.OperatingSystem.SecureBoot = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } catch { $inventory.OperatingSystem.SecureBoot = $null }
    Add-WOFinding -Context $Context -Category 'Hardware' -Message ("Detected CPU: {0}; RAM: {1} GB; GPU(s): {2}" -f (($processors.Name -join '; '), $inventory.Memory.TotalGB, ($video.Name -join '; ')))
    return $inventory
}

function Get-WOProfileDefinition {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RootPath, [Parameter(Mandatory)][string]$Profile)
    $path = Join-Path (Join-Path $RootPath 'Profiles') ("$Profile.json")
    if (-not (Test-Path -LiteralPath $path)) { throw "Profile definition not found: $path" }
    return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json)
}
