#Requires -Version 5.1
<#
.SYNOPSIS
Restores policy, service, task, and active power-plan state from a framework backup.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string]$BackupPath,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$moduleRoot = Join-Path $PSScriptRoot 'Modules'
foreach ($moduleFile in @('Logging.ps1', 'Core.ps1', 'Validation.ps1', 'RestoreModule.ps1')) {
    . (Join-Path $moduleRoot $moduleFile)
}

$context = New-WOContext -RootPath $PSScriptRoot -Profile 'Restore' -DryRun:$DryRun -Cmdlet $PSCmdlet
try {
    Assert-WOPrerequisites -Context $context
    Restore-WOBackup -Context $context -BackupPath (Resolve-Path -LiteralPath $BackupPath).Path
    Export-WOExecutionSummary -Context $context | Out-Null
    Write-WOLog -Context $context -Level Info -Message 'Restore completed. Restart Windows if the restored policy or service state requires it.'
}
catch {
    if ($context) { Write-WOLog -Context $context -Level Error -Message $_.Exception.Message }
    throw
}
