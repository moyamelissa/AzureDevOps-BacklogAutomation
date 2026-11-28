Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ItemTitle {
    # Template entries can be a plain string or an object with a title.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [object] $Item)

    if ($Item -is [string]) { return $Item }
    return [string]$Item.title
}

function Get-ItemChildren {
    # Returns the child list under $Name (for example 'tasks'), or an empty list.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Item,
        [Parameter(Mandatory)] [string] $Name
    )

    if ($Item -is [string]) { return @() }
    if ($Item.PSObject.Properties.Name -contains $Name -and $Item.$Name) { return @($Item.$Name) }
    return @()
}

function New-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string]    $Type,
        [Parameter(Mandatory)] [string]    $Title,
        [Parameter()]          [int]       $ParentId = 0,
        [Parameter(Mandatory)] [string]    $OrgUri,
        [Parameter(Mandatory)] [hashtable] $Headers,
        [Parameter(Mandatory)] [string]    $ApiVersion
    )

    # A work item is created with a JSON Patch document: one operation per field or link.
    $ops = [System.Collections.Generic.List[object]]::new()
    $ops.Add(@{ op = 'add'; path = '/fields/System.Title'; value = $Title }) | Out-Null

    if ($ParentId -gt 0) {
        $ops.Add(@{
            op    = 'add'
            path  = '/relations/-'
            value = @{
                rel = 'System.LinkTypes.Hierarchy-Reverse'
                url = "$OrgUri/_apis/wit/workitems/$ParentId"
            }
        }) | Out-Null
    }

    $body = ConvertTo-Json -InputObject $ops -Depth 6 -Compress
    $uri  = '{0}/_apis/wit/workitems/${1}?api-version={2}' -f $OrgUri, [uri]::EscapeDataString($Type), $ApiVersion

    Invoke-RestMethod -Method Post -Uri $uri `
        -Headers ($Headers + @{ 'Content-Type' = 'application/json-patch+json' }) `
        -Body ([Text.Encoding]::UTF8.GetBytes($body))
}

function Invoke-BacklogHierarchyCreation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $EpicTitle,
        [Parameter(Mandatory)] [string] $Organization,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $JsonPath,
        [int]    $ParentEpicId = 0,
        [string] $Pat,
        [string] $ApiVersion   = '7.1',
        [switch] $DryRun
    )

    if (-not $Pat -and $env:SYSTEM_ACCESSTOKEN) { $Pat = $env:SYSTEM_ACCESSTOKEN }
    if (-not $Pat) { throw 'No PAT provided. Pass -Pat <token> or set SYSTEM_ACCESSTOKEN.' }
    if (-not (Test-Path $JsonPath)) { throw "Template not found: $JsonPath" }

    $auth    = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$Pat"))
    $headers = @{ Authorization = "Basic $auth"; Accept = 'application/json' }
    $orgUri  = "https://dev.azure.com/$Organization/" + [uri]::EscapeDataString($Project)

    $template = Get-Content -Raw -Encoding UTF8 -Path $JsonPath | ConvertFrom-Json

    # In dry run nothing is sent, so work items get mock ids from this counter.
    $script:nextId = 100000
    function Add-Item {
        param([string] $Type, [string] $Title, [int] $ParentId)

        if ($DryRun) {
            $script:nextId++
            return [pscustomobject]@{ id = $script:nextId }
        }
        return New-WorkItem -Type $Type -Title $Title -ParentId $ParentId -OrgUri $orgUri -Headers $headers -ApiVersion $ApiVersion
    }

    $epic   = Add-Item -Type 'Epic' -Title $EpicTitle -ParentId $ParentEpicId
    $epicId = [int]$epic.id

    $features = foreach ($feature in @($template.features)) {
        $featureId = [int](Add-Item -Type 'Feature' -Title (Get-ItemTitle $feature) -ParentId $epicId).id

        $stories = foreach ($story in (Get-ItemChildren $feature 'userStories')) {
            $storyId = [int](Add-Item -Type 'User Story' -Title (Get-ItemTitle $story) -ParentId $featureId).id

            $tasks = foreach ($task in (Get-ItemChildren $story 'tasks')) {
                $taskId = [int](Add-Item -Type 'Task' -Title (Get-ItemTitle $task) -ParentId $storyId).id
                [pscustomobject]@{ Id = $taskId; Title = (Get-ItemTitle $task) }
            }

            [pscustomobject]@{ Id = $storyId; Title = (Get-ItemTitle $story); Tasks = @($tasks) }
        }

        [pscustomobject]@{ Id = $featureId; Title = (Get-ItemTitle $feature); UserStories = @($stories) }
    }

    return [pscustomobject]@{
        EpicId    = $epicId
        EpicTitle = $EpicTitle
        DryRun    = [bool]$DryRun
        Features  = @($features)
    }
}

Export-ModuleMember -Function Get-ItemTitle, Get-ItemChildren, New-WorkItem, Invoke-BacklogHierarchyCreation
