function New-WOContext {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RootPath,
        [Parameter(Mandatory)][string]$Profile,
        [switch]$DryRun,
        [System.Management.Automation.PSCmdlet]$Cmdlet
    )

    $context = @{
        RootPath = $RootPath; Profile = $Profile; DryRun = [bool]$DryRun; Cmdlet = $Cmdlet
        Action = if ($Profile -eq 'Restore') { 'Restore' } elseif ($Profile -like 'Benchmark-*') { 'Benchmark' } else { 'Optimize' }
        BackupPath = $null; ExportPath = $null; LogPath = $null; Hardware = $null; ProfileDefinition = $null
        Changes = [System.Collections.ArrayList]::new(); Findings = [System.Collections.ArrayList]::new()
    }
    Start-WOLog -Context $context
    return $context
}

function Add-WOFinding {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$Category, [Parameter(Mandatory)][string]$Message, [string]$Severity = 'Info')
    $null = $Context.Findings.Add([pscustomobject]@{ Timestamp = (Get-Date).ToUniversalTime().ToString('o'); Category = $Category; Severity = $Severity; Message = $Message })
    Write-WOLog -Context $Context -Level $Severity -Message "[$Category] $Message"
}

function Add-WOChange {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][string]$Operation, [string]$PreviousValue, [string]$NewValue)
    $null = $Context.Changes.Add([pscustomobject]@{ Timestamp = (Get-Date).ToUniversalTime().ToString('o'); Target = $Target; Operation = $Operation; PreviousValue = $PreviousValue; NewValue = $NewValue })
    if ($Context.BackupPath) {
        try { @($Context.Changes) | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Context.BackupPath 'Changes.json') -Encoding UTF8 } catch { Write-WOLog -Context $Context -Level Warn -Message "Unable to update change journal: $($_.Exception.Message)" }
    }
}

function Test-WOAdministrator {
    [CmdletBinding()]
    param()
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-WOCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    return [bool](Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function Test-WORegistryPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    return Test-Path -LiteralPath $Path
}

function Get-WORegistryValue {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    if (-not (Test-WORegistryPath -Path $Path)) { return $null }
    try { return (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name } catch { return $null }
}

function Invoke-WOAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][string]$Operation,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [string]$PreviousValue = '',
        [string]$NewValue = ''
    )

    if ($Context.DryRun) {
        Write-WOLog -Context $Context -Level Info -Message "DRY-RUN: $Operation => $Target"
        return $false
    }
    if ($Context.Cmdlet -and -not $Context.Cmdlet.ShouldProcess($Target, $Operation)) {
        Write-WOLog -Context $Context -Level Info -Message "WHATIF/SKIPPED: $Operation => $Target"
        return $false
    }
    try {
        & $ScriptBlock
        Add-WOChange -Context $Context -Target $Target -Operation $Operation -PreviousValue $PreviousValue -NewValue $NewValue
        Write-WOLog -Context $Context -Level Info -Message "APPLIED: $Operation => $Target"
        return $true
    }
    catch {
        Write-WOLog -Context $Context -Level Error -Message "FAILED: $Operation => $Target. $($_.Exception.Message)"
        return $false
    }
}

function Set-WORegistryDword {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][int]$Value)
    $previous = Get-WORegistryValue -Path $Path -Name $Name
    if ($previous -eq $Value) { Write-WOLog -Context $Context -Level Debug -Message "Already compliant: $Path\\$Name"; return }
    Invoke-WOAction -Context $Context -Target "$Path\\$Name" -Operation "Set DWORD to $Value" -PreviousValue ([string]$previous) -NewValue ([string]$Value) -ScriptBlock {
        if (-not (Test-WORegistryPath -Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -PropertyType DWord -Value $Value -Force | Out-Null
    } | Out-Null
}

function Invoke-WOExternalCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$FilePath, [string[]]$Arguments = @(), [Parameter(Mandatory)][string]$Description)
    Invoke-WOAction -Context $Context -Target ("$FilePath " + ($Arguments -join ' ')) -Operation $Description -ScriptBlock {
        $output = & $FilePath @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($output | Out-String) }
        Write-WOLog -Context $Context -Level Debug -Message ($output | Out-String).Trim()
    } | Out-Null
}

function Get-WOProfileOption {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$Name, $Default = $false)
    if ($Context.ProfileDefinition -and $Context.ProfileDefinition.Options.PSObject.Properties.Name -contains $Name) { return $Context.ProfileDefinition.Options.$Name }
    return $Default
}
