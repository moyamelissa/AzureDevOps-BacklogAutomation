<#
.SYNOPSIS
    Creates an Epic > Feature > User Story > Task hierarchy in Azure DevOps from a JSON template.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $EpicTitle,

    [string] $ConfigPath,
    [string] $Organization,
    [string] $Project,
    [string] $JsonPath,
    [int]    $ParentEpicId = 0,
    [string] $Pat,
    [string] $ApiVersion   = '7.1',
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

Import-Module (Join-Path $PSScriptRoot 'BacklogHierarchy.psm1') -Force

$result = Invoke-BacklogHierarchyCreation `
    -EpicTitle $EpicTitle `
    -Organization $Organization `
    -Project $Project `
    -JsonPath $JsonPath `
    -ParentEpicId $ParentEpicId `
    -Pat $Pat `
    -ApiVersion $ApiVersion `
    -DryRun:$DryRun

$result | ConvertTo-Json -Depth 10
