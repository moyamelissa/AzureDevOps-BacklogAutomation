Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Normalize-Story {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [object] $Story)

    if ($Story -is [string]) {
        return [pscustomobject]@{
            title = $Story
            description = ''
            tasks = @()
            tags = @()
            fields = @{}
        }
    }

    $title = ''
    if ($Story.PSObject.Properties.Name -contains 'title' -and $Story.title) {
        $title = [string]$Story.title
    }

    $description = ''
    if ($Story.PSObject.Properties.Name -contains 'description' -and $Story.description) {
        $description = [string]$Story.description
    }

    $tags = @()
    if ($Story.PSObject.Properties.Name -contains 'tags' -and $Story.tags) { $tags = @($Story.tags) }

    $fields = @{}
    if ($Story.PSObject.Properties.Name -contains 'fields' -and $Story.fields) {
        foreach ($p in $Story.fields.PSObject.Properties) { $fields[$p.Name] = $p.Value }
    }

    $tasks = @()
    if ($Story.PSObject.Properties.Name -contains 'tasks' -and $Story.tasks) {
        $tasks = @($Story.tasks)
    }

    return [pscustomobject]@{
        title = $title
        description = $description
        tasks = $tasks
        tags = $tags
        fields = $fields
    }
}

function Get-ItemExtras {
    # Returns the optional tags and fields declared on a template item (feature, story or task).
    [CmdletBinding()]
    param([Parameter(Mandatory)] [object] $Item)

    $tags = @(); $fields = @{}
    if ($Item -isnot [string]) {
        if ($Item.PSObject.Properties.Name -contains 'tags' -and $Item.tags) { $tags = @($Item.tags) }
        if ($Item.PSObject.Properties.Name -contains 'fields' -and $Item.fields) {
            foreach ($p in $Item.fields.PSObject.Properties) { $fields[$p.Name] = $p.Value }
        }
    }
    return [pscustomobject]@{ Tags = $tags; Fields = $fields }
}

function New-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string]   $Type,
        [Parameter(Mandatory)] [string]   $Title,
        [Parameter()]          [string]   $Description,
        [Parameter()]          [int]      $ParentId = 0,
        [Parameter()]          [string[]] $Tags = @(),
        [Parameter()]          [hashtable] $Fields = @{},
        [Parameter(Mandatory)] [string]   $AreaPath,
        [Parameter(Mandatory)] [string]   $OrgUri,
        [Parameter(Mandatory)] [hashtable]$Headers,
        [Parameter(Mandatory)] [string]   $ApiVersion
    )

    $ops = [System.Collections.Generic.List[object]]::new()
    $ops.Add(@{ op = 'add'; path = '/fields/System.Title'; value = $Title }) | Out-Null
    $ops.Add(@{ op = 'add'; path = '/fields/System.AreaPath'; value = $AreaPath }) | Out-Null

    if ($Description) {
        $ops.Add(@{ op = 'add'; path = '/fields/System.Description'; value = $Description }) | Out-Null
    }
    if ($Tags -and $Tags.Count -gt 0) {
        $ops.Add(@{ op = 'add'; path = '/fields/System.Tags'; value = ($Tags -join '; ') }) | Out-Null
    }
    foreach ($refName in $Fields.Keys) {
        $ops.Add(@{ op = 'add'; path = "/fields/$refName"; value = $Fields[$refName] }) | Out-Null
    }
    if ($Type -eq 'Epic' -or $Type -eq 'Feature') {
        $utcNoon = [datetime]::Now.Date.AddHours(12).ToUniversalTime()
        $ops.Add(@{
            op = 'add'
            path = '/fields/Microsoft.VSTS.Scheduling.StartDate'
            value = $utcNoon.ToString('yyyy-MM-ddTHH:mm:ssZ')
        }) | Out-Null
    }
    if ($ParentId -gt 0) {
        $ops.Add(@{
            op = 'add'
            path = '/relations/-'
            value = @{
                rel = 'System.LinkTypes.Hierarchy-Reverse'
                url = "$OrgUri/_apis/wit/workitems/$ParentId"
            }
        }) | Out-Null
    }

    $body = ConvertTo-Json -InputObject $ops -Depth 8 -Compress
    $uri = '{0}/_apis/wit/workitems/${1}?api-version={2}' -f $OrgUri, $Type, $ApiVersion

    Invoke-RestMethod -Method Post -Uri $uri `
        -Headers ($Headers + @{ 'Content-Type' = 'application/json-patch+json' }) `
        -Body ([Text.Encoding]::UTF8.GetBytes($body))
}

function Get-TeamDefaultAreaPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string]    $Organization,
        [Parameter(Mandatory)] [string]    $Project,
        [Parameter(Mandatory)] [string]    $Team,
        [Parameter(Mandatory)] [hashtable] $Headers,
        [string] $ApiVersion = '7.1-preview.1'
    )

    $uri = 'https://dev.azure.com/{0}/{1}/{2}/_apis/work/teamsettings/teamfieldvalues?api-version={3}' -f `
        $Organization, [uri]::EscapeDataString($Project), [uri]::EscapeDataString($Team), $ApiVersion

    try {
        $result = Invoke-RestMethod -Method Get -Uri $uri -Headers $Headers
        if ($result -and $result.PSObject.Properties.Name -contains 'defaultValue' -and $result.defaultValue) {
            return [string]$result.defaultValue
        }
        Write-Warning "Team '$Team' has no default area path configured."
    }
    catch {
        Write-Warning "Could not resolve default area path for team '$Team': $($_.Exception.Message)"
    }

    return $null
}

function Invoke-BacklogHierarchyCreation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $EpicTitle,
        [string] $Organization = 'your-org',
        [string] $Project      = 'Sample Project',
        [string] $Team         = 'Sample Team',
        [string] $AreaPath     = 'Sample Project\Sample Team',
        [string] $JsonPath,
        [int]    $ParentEpicId = 0,
        [string] $Pat,
        [string] $ApiVersion   = '7.1-preview.3',
        [switch] $DryRun
    )

    if (-not $Pat -and $env:SYSTEM_ACCESSTOKEN) { $Pat = $env:SYSTEM_ACCESSTOKEN }
    if (-not $Pat) { throw 'No PAT provided. Pass -Pat <token> or set SYSTEM_ACCESSTOKEN.' }

    if (-not $JsonPath) {
        $JsonPath = Join-Path $PSScriptRoot '..\data\templates\process-template.json'
    }
    if (-not (Test-Path $JsonPath)) { throw "Template not found: $JsonPath" }

    $auth    = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$Pat"))
    $headers = @{ Authorization = "Basic $auth"; Accept = 'application/json' }
    $orgUri  = "https://dev.azure.com/$Organization/" + [uri]::EscapeDataString($Project)

    # Area path candidates, tried in order: the team's default, the configured path, then the project root.
    $trimmedAreaPath = $AreaPath.Trim().Trim('\')
    $found = [System.Collections.Generic.List[string]]::new()
    if (-not $DryRun -and $Team) {
        $teamAreaPath = Get-TeamDefaultAreaPath -Organization $Organization -Project $Project -Team $Team -Headers $headers
        if ($teamAreaPath) {
            Write-Host "Resolved default area path for team '$Team': $teamAreaPath"
            $found.Add($teamAreaPath) | Out-Null
        }
    }
    if ($trimmedAreaPath) {
        $found.Add($trimmedAreaPath) | Out-Null
        if ($trimmedAreaPath -notlike ($Project + '\*')) {
            $found.Add($Project + '\' + $trimmedAreaPath) | Out-Null
        }
    }
    $found.Add($Project) | Out-Null
    $candidates = @($found | Where-Object { $_ } | Select-Object -Unique)

    $template = Get-Content -Raw -Encoding UTF8 -Path $JsonPath | ConvertFrom-Json

    # In dry run nothing is sent, so work items get mock ids from this counter.
    $script:nextId = 100000
    $script:resolvedAreaPath = $null

    function New-OrMockWorkItem {
        param([string]$Type,[string]$Title,[string]$Description,[int]$ParentId,[string[]]$Tags,[hashtable]$Fields = @{})

        if ($DryRun) {
            $script:nextId++
            return [pscustomobject]@{ id = $script:nextId }
        }

        if ($script:resolvedAreaPath) {
            return New-WorkItem -Type $Type -Title $Title -Description $Description -ParentId $ParentId -Tags $Tags -Fields $Fields -AreaPath $script:resolvedAreaPath -OrgUri $orgUri -Headers $headers -ApiVersion $ApiVersion
        }

        $lastAreaError = $null
        foreach ($candidate in $candidates) {
            try {
                $created = New-WorkItem -Type $Type -Title $Title -Description $Description -ParentId $ParentId -Tags $Tags -Fields $Fields -AreaPath $candidate -OrgUri $orgUri -Headers $headers -ApiVersion $ApiVersion
                $script:resolvedAreaPath = $candidate
                if ($candidate -ne $AreaPath) {
                    Write-Warning "AreaPath '$AreaPath' was invalid. Using '$candidate'."
                }
                return $created
            }
            catch {
                $errorDetails = ''
                if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
                    $errorDetails = [string]$_.ErrorDetails.Message
                }
                $message = "$($_.Exception.Message) $errorDetails"
                if ($message -match 'TF401347|Invalid tree name|System\.AreaPath|\(400\)') {
                    Write-Warning "AreaPath candidate '$candidate' rejected. Trying next candidate."
                    $lastAreaError = $_
                    continue
                }
                throw
            }
        }

        if ($lastAreaError) {
            throw "Unable to resolve a valid AreaPath. Tried: $($candidates -join ', '). Last error: $($lastAreaError.Exception.Message)"
        }
        throw 'Unable to create work item because no valid AreaPath candidates were available.'
    }

    $epicDescription = ''
    if ($template.epic.PSObject.Properties.Name -contains 'description') {
        $epicDescription = [string]$template.epic.description
    }

    $baseTags = @()
    if ($template.PSObject.Properties.Name -contains 'tags' -and $template.tags) {
        $baseTags = @($template.tags)
    }

    $epic   = New-OrMockWorkItem -Type 'Epic' -Title $EpicTitle -Description $epicDescription -ParentId $ParentEpicId -Tags $baseTags
    $epicId = [int]$epic.id

    $createdFeatures = [System.Collections.Generic.List[object]]::new()

    foreach ($feature in $template.features) {
        $featureDescription = ''
        if ($feature.PSObject.Properties.Name -contains 'description') {
            $featureDescription = [string]$feature.description
        }

        $fx = Get-ItemExtras $feature
        $newFeature = New-OrMockWorkItem -Type 'Feature' -Title ([string]$feature.title) -Description $featureDescription -ParentId $epicId -Tags ($baseTags + $fx.Tags) -Fields $fx.Fields
        $featureId  = [int]$newFeature.id

        $createdStories = [System.Collections.Generic.List[object]]::new()

        foreach ($rawStory in $feature.userStories) {
            $story = Normalize-Story -Story $rawStory
            $newStory = New-OrMockWorkItem -Type 'User Story' -Title $story.title -Description $story.description -ParentId $featureId -Tags ($baseTags + $story.tags) -Fields $story.fields
            $storyId  = [int]$newStory.id

            $createdTasks = [System.Collections.Generic.List[object]]::new()

            foreach ($task in $story.tasks) {
                $taskTitle = if ($task -is [string]) { [string]$task } else { [string]$task.title }
                if (-not $taskTitle) { continue }

                $tx = Get-ItemExtras $task
                $newTask = New-OrMockWorkItem -Type 'Task' -Title $taskTitle -Description '' -ParentId $storyId -Tags ($baseTags + $tx.Tags) -Fields $tx.Fields
                $createdTasks.Add([pscustomobject]@{ Id = [int]$newTask.id; Title = $taskTitle }) | Out-Null
            }

            $createdStories.Add([pscustomobject]@{
                Id    = $storyId
                Title = $story.title
                Tasks = $createdTasks.ToArray()
            }) | Out-Null
        }

        $createdFeatures.Add([pscustomobject]@{
            Id                = $featureId
            Title             = [string]$feature.title
            UserStories       = $createdStories.ToArray()
        }) | Out-Null
    }

    return [pscustomobject]@{
        EpicId    = $epicId
        EpicTitle = $EpicTitle
        DryRun    = [bool]$DryRun
        Features  = $createdFeatures.ToArray()
    }
}

Export-ModuleMember -Function Normalize-Story, Get-ItemExtras, New-WorkItem, Get-TeamDefaultAreaPath, Invoke-BacklogHierarchyCreation
