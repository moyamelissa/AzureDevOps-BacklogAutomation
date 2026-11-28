Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-LookupEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Code,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Departments
    )

    $padded = $Code.PadLeft(3, '0')
    $entry = $Departments | Where-Object { $_.code -eq $padded } | Select-Object -First 1
    if (-not $entry) {
        throw "Code '$Code' was not found in the lookup file. Check the code or add the department to data/lookup.json."
    }
    if (-not ($entry.PSObject.Properties.Name -contains 'acronym') -or -not $entry.acronym) {
        throw "Department '$($entry.name)' (code $Code) has no acronym. Add an 'acronym' field to its entry and run again."
    }

    return $entry
}

function Test-TagList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Tags,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $FeatureIds
    )

    $seen = @{}
    $clean = foreach ($tag in $Tags) {
        $name = ([string]$tag.name).Trim()
        if (-not $name) { throw 'A tag in the tag list has an empty name.' }
        if ($name -match ';') { throw "Tag '$name' contains ';'. Azure DevOps separates tags with semicolons, so remove it." }

        $key = $name.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { throw "Tag '$name' is listed more than once (names are compared ignoring case)." }
        $seen[$key] = $true

        $features = if ($tag.PSObject.Properties.Name -contains 'features') { @($tag.features | Where-Object { $_ }) } else { @() }
        foreach ($featureId in $features) {
            if ($FeatureIds -notcontains $featureId) {
                throw "Tag '$name' points at feature '$featureId', which is not in the process template."
            }
        }

        [pscustomobject]@{ name = $name; features = $features }
    }

    return @($clean)
}

function Get-FeatureTags {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $BaseTags,
        [Parameter(Mandatory)] [string] $FeatureId,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TagList
    )

    $bound = @($TagList | Where-Object { $_.features -contains $FeatureId } | ForEach-Object { $_.name })
    $all = @($BaseTags) + $bound

    return @($all | Where-Object { $_ } | Select-Object -Unique)
}

function New-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string]   $Type,
        [Parameter(Mandatory)] [string]   $Title,
        [Parameter()]          [string]   $Description,
        [Parameter()]          [int]      $ParentId = 0,
        [Parameter()]          [string[]] $Tags = @(),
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

function Invoke-OnboardingHierarchyCreation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $DeptCode,
        [Parameter(Mandatory)] [string] $Organization,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $AreaPath,
        [Parameter(Mandatory)] [string] $LookupPath,
        [Parameter(Mandatory)] [string] $TagsPath,
        [Parameter(Mandatory)] [string] $JsonPath,
        [string] $Pat,
        [string] $ApiVersion = '7.1-preview.3',
        [switch] $DryRun
    )

    if (-not $Pat -and $env:SYSTEM_ACCESSTOKEN) { $Pat = $env:SYSTEM_ACCESSTOKEN }
    if (-not $Pat) { throw 'No PAT provided. Pass -Pat <token> or set SYSTEM_ACCESSTOKEN.' }

    foreach ($path in @($LookupPath, $TagsPath, $JsonPath)) {
        if (-not (Test-Path $path)) { throw "File not found: $path" }
    }

    $auth    = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$Pat"))
    $headers = @{ Authorization = "Basic $auth"; Accept = 'application/json' }
    $orgUri  = "https://dev.azure.com/$Organization/" + [uri]::EscapeDataString($Project)

    $lookup     = Get-Content -Raw -Encoding UTF8 -Path $LookupPath | ConvertFrom-Json
    $entry      = Find-LookupEntry -Code $DeptCode -Departments @($lookup.departments)
    $template   = Get-Content -Raw -Encoding UTF8 -Path $JsonPath | ConvertFrom-Json
    $featureIds = @($template.features | ForEach-Object { [string]$_.id })
    $tagDefs    = (Get-Content -Raw -Encoding UTF8 -Path $TagsPath | ConvertFrom-Json).tags
    $tagList    = Test-TagList -Tags @($tagDefs | Where-Object { $_ }) -FeatureIds $featureIds

    $epicTitle = $template.epic.title.Replace('[CODE]', $entry.code).Replace('[PARTNER]', $entry.acronym)
    $baseTags  = @($entry.code, $entry.acronym) + @($template.tags | Where-Object { $_ })

    $script:nextId = 200000

    function Add-WorkItem {
        param([string] $Type, [string] $Title, [string] $Description, [int] $ParentId, [string[]] $Tags)

        if ($DryRun) {
            $script:nextId++
            return [pscustomobject]@{ id = $script:nextId }
        }
        return New-WorkItem -Type $Type -Title $Title -Description $Description -ParentId $ParentId -Tags $Tags -AreaPath $AreaPath -OrgUri $orgUri -Headers $headers -ApiVersion $ApiVersion
    }

    $epic   = Add-WorkItem -Type 'Epic' -Title $epicTitle -Description ([string]$template.epic.description) -ParentId 0 -Tags $baseTags
    $epicId = [int]$epic.id

    $createdFeatures = [System.Collections.Generic.List[object]]::new()

    foreach ($feature in $template.features) {
        $featureTags  = Get-FeatureTags -BaseTags $baseTags -FeatureId ([string]$feature.id) -TagList $tagList
        $featureTitle = $feature.title.Replace('[DEPTNAME]', $entry.name)

        $newFeature = Add-WorkItem -Type 'Feature' -Title $featureTitle -Description ([string]$feature.description) -ParentId $epicId -Tags $featureTags
        $featureId  = [int]$newFeature.id

        $createdStories = [System.Collections.Generic.List[object]]::new()

        foreach ($story in $feature.userStories) {
            $newStory = Add-WorkItem -Type 'User Story' -Title $story.title -Description ([string]$story.description) -ParentId $featureId -Tags $featureTags
            $storyId  = [int]$newStory.id

            $createdTasks = [System.Collections.Generic.List[object]]::new()
            foreach ($task in $story.tasks) {
                $newTask = Add-WorkItem -Type 'Task' -Title $task.title -Description '' -ParentId $storyId -Tags $featureTags
                $createdTasks.Add([pscustomobject]@{ Id = [int]$newTask.id; Title = $task.title }) | Out-Null
            }

            $createdStories.Add([pscustomobject]@{ Id = $storyId; Title = $story.title; Tasks = $createdTasks.ToArray() }) | Out-Null
        }

        $createdFeatures.Add([pscustomobject]@{
            Id                = $featureId
            TemplateFeatureId = [string]$feature.id
            Title             = $featureTitle
            Tags              = $featureTags
            UserStories       = $createdStories.ToArray()
        }) | Out-Null
    }

    return [pscustomobject]@{
        EpicId         = $epicId
        EpicTitle      = $epicTitle
        DeptCode       = $entry.code
        PartnerAcronym = $entry.acronym
        DeptName       = $entry.name
        DryRun         = [bool]$DryRun
        EpicTags       = $baseTags
        Features       = $createdFeatures.ToArray()
    }
}

Export-ModuleMember -Function Find-LookupEntry, Test-TagList, Get-FeatureTags, New-WorkItem, Invoke-OnboardingHierarchyCreation
