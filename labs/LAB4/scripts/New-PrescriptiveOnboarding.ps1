<#
.SYNOPSIS
    Wrapper script that creates a prescriptive onboarding backlog: an Epic, its Features,
    User Stories with a Decision Result field, one decision record per decision group,
    and branch tasks that start unparented.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $OnboardingName,

    [int]    $ParentEpicId       = 0,
    [string] $ConfigPath,
    [string] $Organization,
    [string] $Project,
    [string] $AreaPath,
    [string] $JsonPath,
    [string] $DecisionRecordType = 'Issue',
    [string] $Pat,
    [string] $ApiVersion         = '7.1',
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
if (-not $AreaPath)     { $AreaPath     = $config.areaPath }

$modulePath = Join-Path $PSScriptRoot 'PrescriptiveOnboarding.psm1'
try {
    Import-Module $modulePath -Force -ErrorAction Stop
} catch {
    # Fallback for local environments with restrictive execution policy.
    Invoke-Expression (Get-Content -Raw -Encoding UTF8 -Path $modulePath)
}

$result = Invoke-PrescriptiveOnboardingCreation `
    -OnboardingName $OnboardingName `
    -Organization $Organization `
    -Project $Project `
    -AreaPath $AreaPath `
    -JsonPath $JsonPath `
    -ParentEpicId $ParentEpicId `
    -DecisionRecordType $DecisionRecordType `
    -Pat $Pat `
    -ApiVersion $ApiVersion `
    -DryRun:$DryRun

$result | ConvertTo-Json -Depth 6
