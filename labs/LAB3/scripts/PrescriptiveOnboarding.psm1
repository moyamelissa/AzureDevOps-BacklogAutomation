Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Related-link comments that mark decision membership and branch tasks:
#   AutoDecision;group=<key>;anchor=<decision record id>;role=member
#   AutoDecision;group=<key>;anchor=<decision record id>;branch=Yes|No
$script:MarkerPattern = '^AutoDecision;group=(?<group>decision-\d+);anchor=(?<anchor>\d+);(?:role=(?<role>member)|branch=(?<branch>Yes|No))$'

function Test-Property {
    [CmdletBinding()]
    param(
        [AllowNull()] $Object,
        [Parameter(Mandatory)] [string] $Name
    )

    return [bool]($Object -and @($Object.PSObject.Properties | Where-Object { $_.Name -eq $Name }).Count)
}

function Get-CleanTags {
    [CmdletBinding()]
    param([AllowNull()] [object[]] $Tags)

    $clean = foreach ($tag in @($Tags)) {
        if ($tag -isnot [string]) { continue }
        $value = $tag.Trim()
        if (-not $value) { continue }
        if ($value -match '[,;]') {
            throw "Tag '$value' contains a comma or semicolon. Azure DevOps uses both as separators."
        }
        $value
    }

    return @($clean | Select-Object -Unique)
}

function Get-DecisionSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Outcomes,
        [Parameter(Mandatory)] [string] $Pending,
        [Parameter(Mandatory)] [string] $Yes,
        [Parameter(Mandatory)] [string] $No
    )

    if ($Outcomes.Count -eq 0) { throw 'A decision group has no member outcomes to evaluate.' }

    $values = foreach ($outcome in $Outcomes) {
        $value = if ($outcome) { $outcome } else { $Pending }
        if ($value -notin @($Pending, $Yes, $No)) { throw "Unsupported decision value '$value'." }
        $value
    }

    if ($values -contains $No) { return $No }
    if (@($values | Where-Object { $_ -ne $Yes }).Count -eq 0) { return $Yes }
    return $Pending
}

function Get-MarkerInfo {
    [CmdletBinding()]
    param([AllowNull()] [string] $Comment)

    if (-not $Comment -or $Comment -notmatch $script:MarkerPattern) { return $null }

    return [pscustomobject]@{
        Group  = $Matches['group']
        Anchor = [int]$Matches['anchor']
        Role   = $Matches['role']
        Branch = $Matches['branch']
    }
}

function Get-FieldValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Fields,
        [Parameter(Mandatory)] [string] $Name
    )

    if (Test-Property -Object $Fields -Name $Name) { return [string]$Fields.$Name }
    return ''
}

function Get-RelationComment {
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Relation)

    if ((Test-Property -Object $Relation -Name 'attributes') -and $Relation.attributes -and
        (Test-Property -Object $Relation.attributes -Name 'comment')) {
        return [string]$Relation.attributes.comment
    }
    return ''
}

function Get-RelationTargetId {
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Relation)

    return [int](([string]$Relation.url).TrimEnd('/') -split '/')[-1]
}

function Get-MarkerLinks {
    [CmdletBinding()]
    param([AllowNull()] [object[]] $Relations)

    foreach ($relation in @($Relations | Where-Object { $_ })) {
        if ($relation.rel -ne 'System.LinkTypes.Related') { continue }
        $info = Get-MarkerInfo -Comment (Get-RelationComment -Relation $relation)
        if ($info) { [pscustomobject]@{ Relation = $relation; Info = $info } }
    }
}

function Get-TaskParentState {
    [CmdletBinding()]
    param(
        [AllowNull()] [object[]] $Relations,
        [Parameter(Mandatory)] [int] $AnchorId
    )

    $relationList = @($Relations | Where-Object { $_ })
    $anchorIndexes = [System.Collections.Generic.List[int]]::new()
    $hasOtherParent = $false

    for ($i = 0; $i -lt $relationList.Count; $i++) {
        $relation = $relationList[$i]
        if ($relation.rel -ne 'System.LinkTypes.Hierarchy-Reverse') { continue }
        if ((Get-RelationTargetId -Relation $relation) -eq $AnchorId) {
            $anchorIndexes.Add($i)
        }
        else {
            $hasOtherParent = $true
        }
    }

    return [pscustomobject]@{
        AnchorLinkIndexes = $anchorIndexes.ToArray()
        HasOtherParent    = $hasOtherParent
    }
}

function Get-BranchPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [int] $TaskId,
        [Parameter(Mandatory)] [string] $SelectedBranch,
        [Parameter(Mandatory)] [string] $Branch,
        [Parameter(Mandatory)] [bool] $IsLinked,
        [Parameter(Mandatory)] [bool] $HasOtherParent
    )

    if ($HasOtherParent) {
        throw "Task #$TaskId has a parent other than the decision record; refusing to change it."
    }

    $isSelected = ($Branch -eq $SelectedBranch)
    if ($isSelected -and -not $IsLinked) { return 'Link' }
    if (-not $isSelected -and $IsLinked) { return 'Unlink' }
    return 'None'
}

function Get-DecisionRecordOperations {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Fields,
        [Parameter(Mandatory)] [string] $Field,
        [Parameter(Mandatory)] [string] $Selected,
        [Parameter(Mandatory)] [string[]] $DecisionValues
    )

    $operations = [System.Collections.Generic.List[object]]::new()

    $hasField = Test-Property -Object $Fields -Name $Field
    if ((Get-FieldValue -Fields $Fields -Name $Field) -ne $Selected) {
        $operation = if ($hasField) { 'replace' } else { 'add' }
        $operations.Add(@{ op = $operation; path = "/fields/$Field"; value = $Selected })
    }

    $existing = Get-CleanTags -Tags ((Get-FieldValue -Fields $Fields -Name 'System.Tags') -split ';')
    $staleTags = @($existing | Where-Object { $_ -in $DecisionValues -and $_ -ne $Selected })
    if ($existing -notcontains $Selected -or $staleTags.Count -gt 0) {
        $kept = @($existing | Where-Object { $_ -notin $DecisionValues })
        $hasTags = Test-Property -Object $Fields -Name 'System.Tags'
        $operation = if ($hasTags) { 'replace' } else { 'add' }
        $operations.Add(@{ op = $operation; path = '/fields/System.Tags'; value = (@($kept + $Selected) -join '; ') })
    }

    return $operations.ToArray()
}

function New-RelatedLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $OrgUri,
        [Parameter(Mandatory)] [int] $TargetId,
        [Parameter(Mandatory)] [string] $Comment
    )

    return @{
        rel        = 'System.LinkTypes.Related'
        url        = "$OrgUri/_apis/wit/workitems/$TargetId"
        attributes = @{ comment = $Comment }
    }
}

function New-ParentLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $OrgUri,
        [Parameter(Mandatory)] [int] $ParentId
    )

    return @{
        rel = 'System.LinkTypes.Hierarchy-Reverse'
        url = "$OrgUri/_apis/wit/workitems/$ParentId"
    }
}

function New-AdoContext {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Organization,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $Pat,
        [string] $ApiVersion = '7.1'
    )

    $auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$Pat"))
    return [pscustomobject]@{
        OrgUri     = "https://dev.azure.com/$Organization/" + [uri]::EscapeDataString($Project)
        Headers    = @{ Authorization = "Basic $auth"; Accept = 'application/json' }
        ApiVersion = $ApiVersion
    }
}

function Get-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Context,
        [Parameter(Mandatory)] [int] $Id
    )

    $uri = '{0}/_apis/wit/workitems/{1}?api-version={2}&$expand=relations' -f $Context.OrgUri, $Id, $Context.ApiVersion
    return Invoke-RestMethod -Method Get -Uri $uri -Headers $Context.Headers
}

function Update-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Context,
        [Parameter(Mandatory)] [int] $Id,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Operations
    )

    if ($Operations.Count -eq 0) { return }

    $uri = '{0}/_apis/wit/workitems/{1}?api-version={2}' -f $Context.OrgUri, $Id, $Context.ApiVersion
    $body = ConvertTo-Json -InputObject $Operations -Depth 10 -Compress
    Invoke-RestMethod -Method Patch -Uri $uri `
        -Headers ($Context.Headers + @{ 'Content-Type' = 'application/json-patch+json' }) `
        -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
}

function New-WorkItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Context,
        [Parameter(Mandatory)] [string] $Type,
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $AreaPath,
        [string] $Description = '',
        [int] $ParentId = 0,
        [string[]] $Tags = @(),
        [hashtable] $ExtraFields = @{},
        [object[]] $ExtraRelations = @()
    )

    $ops = [System.Collections.Generic.List[object]]::new()
    $ops.Add(@{ op = 'add'; path = '/fields/System.Title'; value = $Title.Trim() })
    $ops.Add(@{ op = 'add'; path = '/fields/System.AreaPath'; value = $AreaPath })
    if ($Description) { $ops.Add(@{ op = 'add'; path = '/fields/System.Description'; value = $Description }) }
    if ($Tags.Count -gt 0) { $ops.Add(@{ op = 'add'; path = '/fields/System.Tags'; value = ($Tags -join '; ') }) }
    foreach ($key in $ExtraFields.Keys) { $ops.Add(@{ op = 'add'; path = "/fields/$key"; value = $ExtraFields[$key] }) }
    if ($ParentId -gt 0) { $ops.Add(@{ op = 'add'; path = '/relations/-'; value = (New-ParentLink -OrgUri $Context.OrgUri -ParentId $ParentId) }) }
    foreach ($relation in $ExtraRelations) { $ops.Add(@{ op = 'add'; path = '/relations/-'; value = $relation }) }

    $uri = '{0}/_apis/wit/workitems/${1}?api-version={2}' -f $Context.OrgUri, [uri]::EscapeDataString($Type), $Context.ApiVersion
    $body = ConvertTo-Json -InputObject $ops -Depth 10 -Compress
    return Invoke-RestMethod -Method Post -Uri $uri `
        -Headers ($Context.Headers + @{ 'Content-Type' = 'application/json-patch+json' }) `
        -Body ([Text.Encoding]::UTF8.GetBytes($body))
}

function Invoke-PrescriptiveOnboardingCreation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $OnboardingName,
        [Parameter(Mandatory)] [string] $Organization,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $AreaPath,
        [Parameter(Mandatory)] [string] $JsonPath,
        [int] $ParentEpicId = 0,
        [string] $DecisionRecordType = 'Issue',
        [string] $Pat,
        [string] $ApiVersion = '7.1',
        [switch] $DryRun
    )

    if (-not $Pat -and $env:SYSTEM_ACCESSTOKEN) { $Pat = $env:SYSTEM_ACCESSTOKEN }
    if (-not $Pat) { throw 'No PAT provided. Pass -Pat or set SYSTEM_ACCESSTOKEN.' }
    if (-not (Test-Path -LiteralPath $JsonPath)) { throw "Template not found: $JsonPath" }

    $template = Get-Content -Raw -Encoding UTF8 -LiteralPath $JsonPath | ConvertFrom-Json
    $field    = [string]$template.decisionOutcome.fieldRefName
    $pending  = [string]$template.decisionOutcome.pendingValue
    $yes      = [string]$template.decisionOutcome.yesValue
    $no       = [string]$template.decisionOutcome.noValue
    if (-not $field) { throw 'The template must define decisionOutcome.fieldRefName.' }

    $ctx = New-AdoContext -Organization $Organization -Project $Project -Pat $Pat -ApiVersion $ApiVersion

    if ($ParentEpicId -gt 0 -and -not $DryRun) {
        $parent = Get-WorkItem -Context $ctx -Id $ParentEpicId
        $AreaPath = Get-FieldValue -Fields $parent.fields -Name 'System.AreaPath'
    }

    # In dry run nothing is sent, so work items get mock ids from this counter.
    $script:nextId = 300000
    function Add-Item {
        param(
            [string] $Type,
            [string] $Title,
            [string] $Description = '',
            [int] $ParentId = 0,
            [string[]] $Tags = @(),
            [hashtable] $ExtraFields = @{},
            [object[]] $ExtraRelations = @()
        )
        if ($DryRun) {
            $script:nextId++
            return [pscustomobject]@{ id = $script:nextId }
        }
        return New-WorkItem -Context $ctx -Type $Type -Title $Title -AreaPath $AreaPath -Description $Description `
            -ParentId $ParentId -Tags $Tags -ExtraFields $ExtraFields -ExtraRelations $ExtraRelations
    }

    $ruleByStoryId = @{}
    foreach ($rule in @($template.decisionRules)) {
        foreach ($sourceId in @($rule.sourceStoryIds)) {
            if ($ruleByStoryId.ContainsKey([string]$sourceId)) {
                throw "User Story source ID '$sourceId' belongs to more than one decision rule."
            }
            $ruleByStoryId[[string]$sourceId] = $rule
        }
    }

    $epicTitle = ([string]$template.epic.title).Replace('[ONBOARDING NAME]', $OnboardingName.Trim())
    $epic   = Add-Item -Type 'Epic' -Title $epicTitle -Description ([string]$template.epic.description) `
                       -ParentId $ParentEpicId -Tags (Get-CleanTags -Tags @($template.epic.tags))
    $epicId = [int]$epic.id

    $storyIds  = @{}
    $storyMeta = @{}
    $featureCount = 0
    foreach ($feature in @($template.features)) {
        $created = Add-Item -Type 'Feature' -Title $feature.title -Description ([string]$feature.description) `
                            -ParentId $epicId -Tags (Get-CleanTags -Tags @($feature.tags))
        $featureId = [int]$created.id
        $featureCount++

        foreach ($story in @($feature.userStories)) {
            $sourceId = [string]$story.sourceId
            if ($storyIds.ContainsKey($sourceId)) { throw "Duplicate User Story source ID '$sourceId'." }

            $extra = @{}
            if ($ruleByStoryId.ContainsKey($sourceId)) { $extra[$field] = $pending }
            $createdStory = Add-Item -Type 'User Story' -Title $story.title -Description ([string]$story.description) `
                                     -ParentId $featureId -Tags (Get-CleanTags -Tags @($story.tags)) -ExtraFields $extra
            $storyIds[$sourceId]  = [int]$createdStory.id
            $storyMeta[$sourceId] = @{ FeatureId = $featureId; FeatureTitle = [string]$feature.title }
        }
    }

    $decisionRecordCount = 0
    $branchTaskCount = 0
    foreach ($rule in @($template.decisionRules)) {
        $anchorSourceId = [string]$rule.anchorSourceId
        if (-not $storyIds.ContainsKey($anchorSourceId)) {
            throw "Anchor story '$anchorSourceId' for $($rule.key) was not created."
        }
        $meta = $storyMeta[$anchorSourceId]

        # The decision record sits under the anchor story's feature and holds the group's state.
        $record = Add-Item -Type $DecisionRecordType -Title "Decision record - $($meta.FeatureTitle)" `
                           -Description "Automated decision record for $($rule.key)." `
                           -ParentId $meta.FeatureId -Tags @($pending) -ExtraFields @{ $field = $pending }
        $anchorId = [int]$record.id
        $decisionRecordCount++
        $prefix = "AutoDecision;group=$($rule.key);anchor=$anchorId"

        $memberOps = @(foreach ($sourceId in @($rule.sourceStoryIds)) {
            $link = New-RelatedLink -OrgUri $ctx.OrgUri -TargetId $storyIds[[string]$sourceId] -Comment "$prefix;role=member"
            @{ op = 'add'; path = '/relations/-'; value = $link }
        })
        if (-not $DryRun) { Update-WorkItem -Context $ctx -Id $anchorId -Operations $memberOps }

        foreach ($branch in @($yes, $no)) {
            $branchTasks = if ($branch -eq $yes) { @($rule.yesTasks) } else { @($rule.noTasks) }
            foreach ($task in $branchTasks) {
                # Branch tasks start with no parent; the sync job links the selected branch under the record.
                $branchLink = New-RelatedLink -OrgUri $ctx.OrgUri -TargetId $anchorId -Comment "$prefix;branch=$branch"
                $null = Add-Item -Type 'Task' -Title $task.title -Description ([string]$task.description) -ParentId 0 `
                                 -Tags (Get-CleanTags -Tags @($task.tags)) -ExtraRelations @($branchLink)
                $branchTaskCount++
            }
        }
    }

    return [pscustomobject]@{
        EpicId          = $epicId
        EpicTitle       = $epicTitle
        AreaPath        = $AreaPath
        Features        = $featureCount
        UserStories     = $storyIds.Count
        DecisionRecords = $decisionRecordCount
        BranchTasks     = $branchTaskCount
        DryRun          = [bool]$DryRun
    }
}

function Invoke-DecisionSync {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [int] $WorkItemId,
        [Parameter(Mandatory)] [string] $Organization,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $JsonPath,
        [string] $Pat,
        [string] $ApiVersion = '7.1'
    )

    if (-not $Pat -and $env:SYSTEM_ACCESSTOKEN) { $Pat = $env:SYSTEM_ACCESSTOKEN }
    if (-not $Pat) { throw 'No PAT provided. Pass -Pat or set SYSTEM_ACCESSTOKEN.' }
    if (-not (Test-Path -LiteralPath $JsonPath)) { throw "Template not found: $JsonPath" }

    $template = Get-Content -Raw -Encoding UTF8 -LiteralPath $JsonPath | ConvertFrom-Json
    $field    = [string]$template.decisionOutcome.fieldRefName
    $pending  = [string]$template.decisionOutcome.pendingValue
    $yes      = [string]$template.decisionOutcome.yesValue
    $no       = [string]$template.decisionOutcome.noValue
    $ctx = New-AdoContext -Organization $Organization -Project $Project -Pat $Pat -ApiVersion $ApiVersion

    $changed = Get-WorkItem -Context $ctx -Id $WorkItemId
    if ((Get-FieldValue -Fields $changed.fields -Name 'System.WorkItemType') -ne 'User Story') {
        return [pscustomobject]@{ WorkItemId = $WorkItemId; Action = 'Skipped'; Reason = 'Not a User Story' }
    }

    $markers = @(Get-MarkerLinks -Relations $changed.relations)
    if ($markers.Count -eq 0) {
        return [pscustomobject]@{ WorkItemId = $WorkItemId; Action = 'Skipped'; Reason = 'Not part of an automated decision' }
    }

    $groupKey = $markers[0].Info.Group
    $anchorId = $markers[0].Info.Anchor
    $rule = @($template.decisionRules | Where-Object { $_.key -eq $groupKey }) | Select-Object -First 1
    if (-not $rule) { throw "Decision group '$groupKey' is not defined in the template." }

    $anchor = Get-WorkItem -Context $ctx -Id $anchorId
    $groupMarkers = @(Get-MarkerLinks -Relations $anchor.relations | Where-Object { $_.Info.Group -eq $groupKey })
    $memberIds = @($groupMarkers | Where-Object { $_.Info.Role -eq 'member' } |
        ForEach-Object { Get-RelationTargetId -Relation $_.Relation })
    $branchTasks = @($groupMarkers | Where-Object { $_.Info.Branch } | ForEach-Object {
        [pscustomobject]@{ Id = (Get-RelationTargetId -Relation $_.Relation); Branch = $_.Info.Branch }
    })

    if ($memberIds.Count -eq 0) { throw "Group '$groupKey' has no member stories linked to decision record #$anchorId." }
    if ($memberIds.Count -ne @($rule.sourceStoryIds).Count) {
        Write-Warning "Group '$groupKey' has $($memberIds.Count) member stories but the template defines $(@($rule.sourceStoryIds).Count)."
    }

    $outcomes = @(foreach ($memberId in $memberIds) {
        $item = if ($memberId -eq $WorkItemId) { $changed } else { Get-WorkItem -Context $ctx -Id $memberId }
        Get-FieldValue -Fields $item.fields -Name $field
    })
    $selected = Get-DecisionSelection -Outcomes $outcomes -Pending $pending -Yes $yes -No $no

    $recordOps = @(Get-DecisionRecordOperations -Fields $anchor.fields -Field $field -Selected $selected -DecisionValues @($pending, $yes, $no))
    if ($recordOps.Count -gt 0) { Update-WorkItem -Context $ctx -Id $anchorId -Operations $recordOps }

    $taskActions = @(foreach ($branchTask in $branchTasks) {
        $task  = Get-WorkItem -Context $ctx -Id $branchTask.Id
        $state = Get-TaskParentState -Relations $task.relations -AnchorId $anchorId
        $action = Get-BranchPlan -TaskId $branchTask.Id -SelectedBranch $selected -Branch $branchTask.Branch `
                                 -IsLinked ($state.AnchorLinkIndexes.Count -gt 0) -HasOtherParent $state.HasOtherParent

        if ($action -eq 'Link') {
            $parentLink = New-ParentLink -OrgUri $ctx.OrgUri -ParentId $anchorId
            Update-WorkItem -Context $ctx -Id $branchTask.Id -Operations @(@{ op = 'add'; path = '/relations/-'; value = $parentLink })
        }
        elseif ($action -eq 'Unlink') {
            # Remove the highest index first so the lower indexes stay valid.
            $removals = @($state.AnchorLinkIndexes | Sort-Object -Descending | ForEach-Object { @{ op = 'remove'; path = "/relations/$_" } })
            Update-WorkItem -Context $ctx -Id $branchTask.Id -Operations $removals
        }

        [pscustomobject]@{ TaskId = $branchTask.Id; Branch = $branchTask.Branch; Action = $action }
    })

    return [pscustomobject]@{
        WorkItemId       = $WorkItemId
        Action           = 'Synchronized'
        DecisionGroup    = $groupKey
        DecisionRecordId = $anchorId
        MemberStoryIds   = $memberIds
        MemberOutcomes   = $outcomes
        ActiveBranch     = $selected
        TaskActions      = $taskActions
    }
}

Export-ModuleMember -Function Get-CleanTags, Get-DecisionSelection, Get-MarkerInfo, Get-FieldValue, Get-RelationComment, Get-RelationTargetId, Get-MarkerLinks, Get-TaskParentState, Get-BranchPlan, Get-DecisionRecordOperations, New-RelatedLink, New-ParentLink, New-AdoContext, Get-WorkItem, Update-WorkItem, New-WorkItem, Invoke-PrescriptiveOnboardingCreation, Invoke-DecisionSync
