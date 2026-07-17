function Get-WOCounterSample {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Counter, [Parameter(Mandatory)][int]$SampleSeconds)
    try {
        $sample = Get-Counter -Counter $Counter -SampleInterval $SampleSeconds -MaxSamples 1 -ErrorAction Stop
        $values = @{}
        foreach ($item in $sample.CounterSamples) { $values[$item.Path] = [math]::Round($item.CookedValue, 3) }
        return $values
    }
    catch { return @{ Error = $_.Exception.Message } }
}

function Get-WOBootMetric {
    [CmdletBinding()]
    param([int]$EventId)
    try {
        $event = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = $EventId } -MaxEvents 1 -ErrorAction Stop
        return [pscustomobject]@{ TimeCreated = $event.TimeCreated; DurationMs = $event.Properties[0].Value }
    }
    catch { return $null }
}

function Measure-WOBenchmark {
    <#
    .SYNOPSIS
    Captures CPU idle, available memory, commit, services, process count, disk latency, boot/shutdown event data, and gateway ping.
    .DESCRIPTION
    DPC latency requires a specialized tracing tool and is returned as a recommendation rather than a fabricated measurement.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$Label, [ValidateRange(1, 60)][int]$SampleSeconds = 5)

    $counterPaths = @('\Processor Information(_Total)\% Idle Time', '\Memory\Available MBytes', '\Memory\Committed Bytes', '\Memory\Commit Limit', '\PhysicalDisk(_Total)\Avg. Disk sec/Transfer', '\PhysicalDisk(_Total)\Current Disk Queue Length')
    $counters = Get-WOCounterSample -Counter $counterPaths -SampleSeconds $SampleSeconds
    $gateway = $null
    try { $gateway = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1).IPv4DefaultGateway.NextHop } catch { }
    $ping = $null
    if ($gateway) {
        try { $ping = @(Test-Connection -ComputerName $gateway -Count 4 -ErrorAction Stop | Select-Object Address, ResponseTime, Status) } catch { $ping = [pscustomobject]@{ Error = $_.Exception.Message } }
    }
    $os = Get-CimInstance Win32_OperatingSystem
    $result = [pscustomobject]@{
        Label = $Label; TimestampUtc = (Get-Date).ToUniversalTime().ToString('o'); SampleSeconds = $SampleSeconds
        CpuIdlePercent = $counters['\\Processor Information(_Total)\\% Idle Time']
        MemoryAvailableMB = $counters['\\Memory\\Available MBytes']
        CommitUsedBytes = $counters['\\Memory\\Committed Bytes']
        CommitLimitBytes = $counters['\\Memory\\Commit Limit']
        DiskAverageTransferSeconds = $counters['\\PhysicalDisk(_Total)\\Avg. Disk sec/Transfer']
        DiskQueueLength = $counters['\\PhysicalDisk(_Total)\\Current Disk Queue Length']
        CounterErrors = $counters.Error
        RunningServices = @(Get-Service | Where-Object Status -eq 'Running').Count
        RunningProcesses = @(Get-Process).Count
        SystemUptime = ((Get-Date) - $os.LastBootUpTime).ToString()
        LastBoot = Get-WOBootMetric -EventId 100
        LastShutdown = Get-WOBootMetric -EventId 200
        Gateway = $gateway; GatewayPing = $ping
        DpcLatency = 'Not measured. Use a current DPC/ISR tracing tool such as LatencyMon or Windows Performance Recorder for a workload-specific diagnosis.'
        Hardware = $Context.Hardware
    }
    $directory = Join-Path $Context.RootPath 'Exports'
    $path = Join-Path $directory ("Benchmark-{0}-{1}.json" -f $Label, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $result | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $path -Encoding UTF8
    Add-WOFinding -Context $Context -Category 'Benchmark' -Message "Benchmark '$Label' written to $path."
    return $result
}
