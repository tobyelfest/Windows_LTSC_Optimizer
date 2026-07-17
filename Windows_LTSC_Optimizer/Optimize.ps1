#Requires -Version 5.1
<#
.SYNOPSIS
Applies a conservative, backed-up Windows 10/11 optimization profile.
.DESCRIPTION
Every state-changing action is routed through ShouldProcess, logged, and preceded by a rollback backup.
Use -WhatIf to preview changes and -DryRun for a framework-level non-mutating preview.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Balanced', 'Gaming', 'Streaming', 'Development', 'AI')]
    [string]$Profile = 'Balanced',
    [switch]$DryRun,
    [switch]$DeferThirdPartyUpdaters,
    [switch]$DisableBluetooth,
    [switch]$DisablePrinting,
    [switch]$RunReTrim,
    [switch]$EnableFastStartup,
    [switch]$UseUltimatePerformance
)

$ErrorActionPreference = 'Stop'
$moduleRoot = Join-Path $PSScriptRoot 'Modules'
$moduleFiles = @(
    'Logging.ps1', 'Core.ps1', 'Hardware.ps1', 'Validation.ps1', 'Backup.ps1',
    'Registry.ps1', 'Privacy.ps1', 'Telemetry.ps1', 'Services.ps1',
    'ScheduledTasks.ps1', 'Startup.ps1', 'WindowsFeatures.ps1', 'Storage.ps1',
    'Memory.ps1', 'Power.ps1', 'Network.ps1', 'Gaming.ps1', 'Streaming.ps1',
    'Development.ps1', 'AI.ps1', 'Explorer.ps1', 'Nvidia.ps1', 'AMD.ps1',
    'Benchmark.ps1'
)

foreach ($moduleFile in $moduleFiles) {
    $path = Join-Path $moduleRoot $moduleFile
    if (-not (Test-Path -LiteralPath $path)) { throw "Required module is missing: $path" }
    . $path
}

$context = New-WOContext -RootPath $PSScriptRoot -Profile $Profile -DryRun:$DryRun -Cmdlet $PSCmdlet
try {
    Write-WOLog -Context $context -Level Info -Message "Starting profile '$Profile'."
    Assert-WOPrerequisites -Context $context
    $context.Hardware = Get-WOHardwareInventory -Context $context
    $profileDefinition = Get-WOProfileDefinition -RootPath $PSScriptRoot -Profile $Profile
    $context.ProfileDefinition = $profileDefinition
    Test-WOProfileCompatibility -Context $context -Definition $profileDefinition

    $profileDefinition.Options.DeferThirdPartyUpdaters = [bool]$DeferThirdPartyUpdaters
    $profileDefinition.Options.DisableBluetooth = [bool]$DisableBluetooth
    $profileDefinition.Options.DisablePrinting = [bool]$DisablePrinting
    $profileDefinition.Options.RunReTrim = [bool]$RunReTrim
    $profileDefinition.Options.EnableFastStartup = [bool]$EnableFastStartup
    if ($UseUltimatePerformance) { $profileDefinition.Options.PowerPlan = 'UltimatePerformance' }

    if (-not $DryRun -and -not $WhatIfPreference) { New-WOBackup -Context $context | Out-Null }
    else { Write-WOLog -Context $context -Level Info -Message 'Dry-run/WhatIf selected; no backup or configuration change will be made.' }

    Invoke-WORegistryPolicies -Context $context
    Invoke-WOPrivacyConfiguration -Context $context
    Invoke-WOTelemetryConfiguration -Context $context
    Invoke-WOServiceConfiguration -Context $context
    Invoke-WOScheduledTaskConfiguration -Context $context
    Invoke-WOStartupAudit -Context $context
    Invoke-WOWindowsFeatureAudit -Context $context
    Invoke-WOStorageConfiguration -Context $context
    Invoke-WOMemoryAssessment -Context $context
    Invoke-WOPowerConfiguration -Context $context
    Invoke-WONetworkAssessment -Context $context
    Invoke-WOGamingConfiguration -Context $context
    Invoke-WOStreamingAssessment -Context $context
    Invoke-WODevelopmentAssessment -Context $context
    Invoke-WOAIAssessment -Context $context
    Invoke-WOExplorerAssessment -Context $context
    Invoke-WONvidiaAssessment -Context $context
    Invoke-WOAMDAssessment -Context $context
    Export-WOExecutionSummary -Context $context | Out-Null

    Write-WOLog -Context $context -Level Info -Message "Completed profile '$Profile'. Review $($context.LogPath) and $($context.ExportPath)."
}
catch {
    if ($context) { Write-WOLog -Context $context -Level Error -Message $_.Exception.Message }
    throw
}
