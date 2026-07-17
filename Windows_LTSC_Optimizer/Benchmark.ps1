#Requires -Version 5.1
<#
.SYNOPSIS
Captures a JSON performance snapshot without changing the operating system.
#>
[CmdletBinding()]
param(
    [ValidateSet('Before', 'After', 'Manual')]
    [string]$Label = 'Manual',
    [ValidateRange(1, 60)]
    [int]$SampleSeconds = 5
)

$ErrorActionPreference = 'Stop'
$moduleRoot = Join-Path $PSScriptRoot 'Modules'
foreach ($moduleFile in @('Logging.ps1', 'Core.ps1', 'Hardware.ps1', 'Benchmark.ps1')) {
    . (Join-Path $moduleRoot $moduleFile)
}

$context = New-WOContext -RootPath $PSScriptRoot -Profile "Benchmark-$Label" -DryRun:$false -Cmdlet $PSCmdlet
$context.Hardware = Get-WOHardwareInventory -Context $context
$result = Measure-WOBenchmark -Context $context -Label $Label -SampleSeconds $SampleSeconds
$result | ConvertTo-Json -Depth 8
