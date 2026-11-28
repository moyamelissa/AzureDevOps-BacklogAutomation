<#
.SYNOPSIS
    Wrapper script that creates an epic backlog hierarchy in Azure DevOps.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $EpicTitle,

    [string] $ConfigPath,
    [string] $Organization,
    [string] $Project,
    [string] $Team,
    [string] $AreaPath,
    [string] $JsonPath,
    [int]    $ParentEpicId       = 0,
    [string] $Pat,
    [string] $ApiVersion         = '7.1-preview.3',
    [switch] $DryRun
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
if (-not $Team)         { $Team         = $config.team }
if (-not $AreaPath)     { $AreaPath     = $config.areaPath }

$modulePath = Join-Path $PSScriptRoot 'BacklogHierarchy.psm1'
try {
    Import-Module $modulePath -Force -ErrorAction Stop
} catch {
    # Fallback for local environments with restrictive execution policy.
    Invoke-Expression (Get-Content -Raw -Encoding UTF8 -Path $modulePath)
}

$result = Invoke-BacklogHierarchyCreation `
    -EpicTitle $EpicTitle `
    -Organization $Organization `
    -Project $Project `
    -Team $Team `
    -AreaPath $AreaPath `
    -JsonPath $JsonPath `
    -ParentEpicId $ParentEpicId `
    -Pat $Pat `
    -ApiVersion $ApiVersion `
    -DryRun:$DryRun

$result | ConvertTo-Json -Depth 10
