<#
.SYNOPSIS
    Wrapper script that creates a partner onboarding hierarchy in Azure DevOps.
    The department code is looked up in data/lookup.json, and tags come from data/tags.json.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $DeptCode,

    [string] $ConfigPath,
    [string] $LookupPath,
    [string] $TagsPath,
    [string] $JsonPath,
    [string] $Organization,
    [string] $Project,
    [string] $AreaPath,
    [string] $Pat,
    [string] $ApiVersion = '7.1-preview.3',
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'

# Defaults are set here rather than in the param block: $PSScriptRoot is empty
# while parameter defaults are evaluated under Windows PowerShell 5.1.
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot '..\config\lab.config.json' }
if (-not $LookupPath) { $LookupPath = Join-Path $PSScriptRoot '..\data\lookup.json' }
if (-not $TagsPath)   { $TagsPath   = Join-Path $PSScriptRoot '..\data\tags.json' }
if (-not $JsonPath)   { $JsonPath   = Join-Path $PSScriptRoot '..\data\templates\process-template.json' }

# Command-line values win; anything not passed comes from the lab config file.
$config = Get-Content -Raw -Encoding UTF8 -Path $ConfigPath | ConvertFrom-Json
if (-not $Organization) { $Organization = $config.organization }
if (-not $Project)      { $Project      = $config.project }
if (-not $AreaPath)     { $AreaPath     = $config.areaPath }

$modulePath = Join-Path $PSScriptRoot 'OnboardingHierarchy.psm1'
try {
    Import-Module $modulePath -Force -ErrorAction Stop
} catch {
    # Fallback for local environments with restrictive execution policy.
    Invoke-Expression (Get-Content -Raw -Encoding UTF8 -Path $modulePath)
}

$result = Invoke-OnboardingHierarchyCreation `
    -DeptCode $DeptCode `
    -Organization $Organization `
    -Project $Project `
    -AreaPath $AreaPath `
    -LookupPath $LookupPath `
    -TagsPath $TagsPath `
    -JsonPath $JsonPath `
    -Pat $Pat `
    -ApiVersion $ApiVersion `
    -DryRun:$DryRun

$result | ConvertTo-Json -Depth 10
