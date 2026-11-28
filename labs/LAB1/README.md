# LAB1 - From JSON to Backlog, Repeatably

**What you will learn:** turning a JSON file into a backlog structure (Epic → Feature → User Story → Task) and running that conversion through a pipeline, so the same structure can be created again and again from one definition.

**Difficulty:** Starter · about 30 minutes

---

## The idea

The backlog's shape lives in one file: [`data/templates/process-template.json`](data/templates/process-template.json). A script reads that file and creates the matching work items in Azure DevOps, with each item linked to its parent as it goes. A pipeline runs the script, so anyone can create the same structure by clicking **Run pipeline**.

Three things to notice as you work through it:

- **The JSON is the source of truth.** You change the structure by editing the file, not the script.
- **The pipeline makes it repeatable.** Each run creates a new hierarchy from the same definition.
- **A dry run comes first.** It shows what would be created without writing anything.

## Prerequisites

| Requirement | Pipeline run | Local run |
| --- | --- | --- |
| An Azure DevOps project you can write work items to | Yes | Yes |
| A team in that project with a default area path | Recommended | Recommended |
| Pipeline access token (`System.AccessToken`) | Automatic | Not needed |
| Personal Access Token with *Work Items: Read & Write* | Not needed | Yes |
| Windows PowerShell 5.1 | Provided by agent | Yes |

The pipeline's build service account must be allowed to create work items in the project (Project Settings → Permissions).

## The hierarchy it creates

The sample template creates this for an epic named `Epic1`:

```
Epic1
├── Feature1
│   └── User Story 1
│       └── Task 1
├── Feature2
│   └── User Story 1
│       └── Task 1
└── Feature3
    └── User Story 1
        └── Task 1
```

The names are placeholders on purpose. Replace them with your own in the JSON.

## The template

Each feature has a list of `userStories`, and each story has a list of `tasks`:

```json
{
  "id": "F1",
  "title": "Feature1",
  "description": "",
  "userStories": [
    { "title": "User Story 1", "description": "", "tasks": [ { "title": "Task 1" } ] }
  ]
}
```

To change the structure, edit the file, commit it, and run the pipeline again. Stories can also be plain strings when they have no tasks or description. Tasks can be plain strings too.

## Configure it

Edit [`config/lab.config.json`](config/lab.config.json) and set your values:

| Key | Meaning |
| --- | --- |
| `organization` | Your Azure DevOps organization name, as it appears in `https://dev.azure.com/<organization>` |
| `project` | The project to create the Epic in. The pipeline overrides this with its own project |
| `team` | The team whose default area path is used for new items |
| `areaPath` | Fallback area path, used if the team default cannot be resolved |

## Run it

### Option A: pipeline (recommended)

1. Create a pipeline from [`pipelines/azure-pipelines.yml`](pipelines/azure-pipelines.yml) in your project.
2. Click **Run pipeline**. The **Epic Name** defaults to `Epic1`.
3. Leave **Dry run** ticked for the first run. It shows what would be created without writing anything.
4. Untick **Dry run** and run again to create the work items.
5. Run it a second time without changing anything. You get a second, separate hierarchy. That is the repeatable part, and it means you should delete the copies you don't want. Deleted work items go to the Recycle Bin.

### Option B: local PowerShell

From the `labs/LAB1` folder:

```powershell
# Dry run: nothing is sent to Azure DevOps. Any non-empty token works here.
$env:SYSTEM_ACCESSTOKEN = 'dry-run-placeholder'
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic1" -DryRun

# Real run: use a PAT with Work Items: Read & Write. Never commit or share it.
$env:SYSTEM_ACCESSTOKEN = Read-Host 'Paste PAT'
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic1"
```

Useful optional parameters:

| Parameter | Default | Description |
| --- | --- | --- |
| `-DryRun` | off | Simulates the run with mock IDs and makes no API writes |
| `-ParentEpicId` | `0` | Attach the new Epic under an existing Epic instead of at the top level |
| `-ConfigPath` | `config/lab.config.json` | Alternate config file |
| `-JsonPath` | bundled template | Alternate process template |

The script prints a JSON summary of everything it created (or would create in a dry run).

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `TF401347: Invalid tree name` in the log | The area path does not exist | The script falls back to the team default, then to the project root. The warnings show which path was used |
| `401 Unauthorized` | Expired PAT or missing permission | Regenerate the PAT with *Work Items: Read & Write*, or grant the build service work item permissions |
| `No PAT provided` | Token not set locally | Set `$env:SYSTEM_ACCESSTOKEN` or pass `-Pat` |
| Items land at the project root | The team has no default area path | Set it under Project Settings → Team configuration → Areas |
| Script blocked locally | Restrictive execution policy | `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force` |

## Next step

[LAB2](../LAB2/README.md) uses the same idea with a reference table and placeholders in titles.
