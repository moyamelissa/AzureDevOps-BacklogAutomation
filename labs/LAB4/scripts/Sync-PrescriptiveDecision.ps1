<#
.SYNOPSIS
    Reconciles the branch tasks of a decision group after a User Story's Decision Result changes.
    The selected branch's tasks are parented under the decision record; the other branch's tasks
    are unparented, never deleted. Run this from the work-item-updated webhook.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [int] $WorkItemId,

    [string] $ConfigPath,
    [string] $Organization,
    [string] $Project,
    [string] $JsonPath,
    [string] $Pat,
    [string] $ApiVersion = '7.1'
)

$ErrorActionPreference = 'Stop'

# Defaults are set here rather than in the param block: $PSScriptRoot is empty
# while parameter defaults are evaluated under Windows PowerShell 5.1.
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot '..\config\lab.config.json' }
if (-not $JsonPath)   { $JsonPath   = Join-Path $PSScriptRoot '..\data\templates\process-template.json' }

# Command-line values win; anything not passed comes from the lab config file.
$config = Get-Content -Raw -Encoding UTF8 -Path $ConfigPath | ConvertFrom-Json
if (-not $Organization) { $Organization = $config.organization }
if (-not $Project)      { $Project      = $config.project }

$modulePath = Join-Path $PSScriptRoot 'PrescriptiveOnboarding.psm1'
try {
    Import-Module $modulePath -Force -ErrorAction Stop
} catch {
    # Fallback for local environments with restrictive execution policy.
    Invoke-Expression (Get-Content -Raw -Encoding UTF8 -Path $modulePath)
}

$result = Invoke-DecisionSync `
    -WorkItemId $WorkItemId `
    -Organization $Organization `
    -Project $Project `
    -JsonPath $JsonPath `
    -Pat $Pat `
    -ApiVersion $ApiVersion

$result | ConvertTo-Json -Depth 6
