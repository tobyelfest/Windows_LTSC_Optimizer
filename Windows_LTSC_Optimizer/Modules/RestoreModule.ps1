function Restore-WOBackup {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$BackupPath)

    Add-WOFinding -Context $Context -Category 'Restore' -Message "Restoring backup: $BackupPath"
    Get-ChildItem -LiteralPath $BackupPath -Filter '*.reg' | ForEach-Object {
        Invoke-WOAction -Context $Context -Target $_.FullName -Operation 'Import registry backup' -ScriptBlock {
            $output = & reg.exe import $_.FullName 2>&1
            if ($LASTEXITCODE -ne 0) { throw ($output | Out-String) }
        } | Out-Null
    }
    $policySnapshot = Join-Path $BackupPath 'RegistryPolicyValues.json'
    if (Test-Path -LiteralPath $policySnapshot) {
        foreach ($entry in @(Get-Content -LiteralPath $policySnapshot -Raw | ConvertFrom-Json)) {
            $target = "$($entry.Path)\\$($entry.Name)"
            if ($entry.Exists) {
                Invoke-WOAction -Context $Context -Target $target -Operation 'Restore policy registry value' -ScriptBlock {
                    if (-not (Test-WORegistryPath -Path $entry.Path)) { New-Item -Path $entry.Path -Force | Out-Null }
                    New-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -PropertyType $entry.Kind -Value $entry.Value -Force | Out-Null
                } | Out-Null
            }
            elseif ($null -ne (Get-WORegistryValue -Path $entry.Path -Name $entry.Name)) {
                Invoke-WOAction -Context $Context -Target $target -Operation 'Remove policy value absent in backup' -ScriptBlock { Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction Stop } | Out-Null
            }
        }
    }
    $serviceFile = Join-Path $BackupPath 'Services.json'
    if (Test-Path -LiteralPath $serviceFile) {
        $services = @(Get-Content -LiteralPath $serviceFile -Raw | ConvertFrom-Json)
        foreach ($service in $services) {
            if (-not (Get-Service -Name $service.Name -ErrorAction SilentlyContinue)) { continue }
            $startupType = switch ($service.StartMode) { 'Auto' { 'Automatic' } 'Manual' { 'Manual' } 'Disabled' { 'Disabled' } default { $null } }
            if (-not $startupType) { continue }
            Invoke-WOAction -Context $Context -Target $service.Name -Operation "Restore service startup type to $startupType" -ScriptBlock { Set-Service -Name $service.Name -StartupType $startupType -ErrorAction Stop } | Out-Null
        }
    }
    $taskFile = Join-Path $BackupPath 'ScheduledTasks.json'
    if ((Test-Path -LiteralPath $taskFile) -and (Test-WOCommand -Name Get-ScheduledTask)) {
        foreach ($task in @(Get-Content -LiteralPath $taskFile -Raw | ConvertFrom-Json)) {
            $existing = Get-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction SilentlyContinue
            if (-not $existing) { continue }
            $operation = if ($task.Enabled) { 'Enable scheduled task' } else { 'Disable scheduled task' }
            Invoke-WOAction -Context $Context -Target ($task.TaskPath + $task.TaskName) -Operation $operation -ScriptBlock {
                if ($task.Enabled) { Enable-ScheduledTask -InputObject $existing -ErrorAction Stop | Out-Null } else { Disable-ScheduledTask -InputObject $existing -ErrorAction Stop | Out-Null }
            } | Out-Null
        }
    }
    $powerFile = Join-Path $BackupPath 'PowerPlan.txt'
    if (Test-Path -LiteralPath $powerFile) {
        $content = Get-Content -LiteralPath $powerFile -Raw
        $match = [regex]::Match($content, '[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}')
        if ($match.Success) { Invoke-WOExternalCommand -Context $Context -FilePath 'powercfg.exe' -Arguments @('/setactive', $match.Value) -Description 'Restore active power scheme' }
    }
}
