# LAB3 - Lookup-Driven Onboarding with Tags

**What you will learn:** driving a backlog template from a reference table (a department code is looked up to fill in names), and applying tags from a separate tag list so each feature, story, and task gets the tags that apply to it.

**Difficulty:** Intermediate · about 45 minutes

**Builds on:** [LAB2](../LAB2/README.md). If you have not done LAB1 and LAB2 yet, start there.

---

## What is new compared with LAB2

| Concept | LAB2 | LAB3 |
| --- | --- | --- |
| Input | An Epic name you type | A department code, looked up in `data/lookup.json` |
| Placeholders | None | `[CODE]`, `[PARTNER]`, and `[DEPTNAME]` are filled in from the lookup |
| Tags | Written in the template, per item | Defined once in `data/tags.json` and bound to features by id; the lookup adds the code and acronym as tags |

## Prerequisites

| Requirement | Pipeline run | Local run |
| --- | --- | --- |
| An Azure DevOps project you can write work items to | Yes | Yes |
| A personal access token with *Work Items: Read & Write* | Not needed | Yes |
| Windows PowerShell 5.1 | Provided by agent | Yes |

## The three data files

**`data/lookup.json`** is the reference table. Each entry has a three-digit `code`, an `acronym`, and a `name`. The code is the only input a run needs.

**`data/templates/process-template.json`** is the backlog template. Its title and feature names contain placeholders:

- `[CODE]` becomes the department code, for example `101-Onboarding-ALPHA`.
- `[PARTNER]` becomes the acronym.
- `[DEPTNAME]` becomes the department name in feature titles.

**`data/tags.json`** is the tag list. Each tag names the template features it applies to:

```json
{
  "tags": [
    { "name": "Site A", "features": ["F1", "F5"] },
    { "name": "Site B", "features": ["F3", "F5"] }
  ]
}
```

Tags are applied as follows:

- The epic gets the base tags: the department code, the acronym, and any tags in the template.
- Each feature gets the base tags plus the tags from the tag list whose `features` include that feature's id.
- Its stories and tasks get the same tags as their feature.

### About "creating" tags

Azure DevOps has no separate tag-creation API. A tag comes into existence the first time it is set on a work item. The tag list is therefore the one place where tags are defined. The script checks it before creating anything:

| Rule | Why |
| --- | --- |
| A tag name cannot be empty | An empty tag is useless and would be rejected |
| A tag name cannot contain `;` | Azure DevOps separates tags with semicolons |
| Each name must be unique, ignoring case | Two names that differ only by case would be confusing |
| Each bound feature id must exist in the template | A tag pointing at a missing feature would silently do nothing |

## The hierarchy it creates

For department code `102`, which the lookup maps to `BRAVO` / *Bravo Agency*:

```
Epic: 102-Onboarding-BRAVO                tags: 102, BRAVO, Partner Onboarding
├── F1 Production Site A (Bravo Agency)   tags: ... + Site A
│   └── User Stories with Tasks
├── F2 Infrastructure readiness           tags: ... + Infrastructure
├── F3 Production Site B (Bravo Agency)   tags: ... + Site B
├── F4 Active directory preparation       tags: ... + Directory
└── F5 Monitoring and logs                tags: ... + Site A, Site B
```

The `...` stands for the base tags `102, BRAVO, Partner Onboarding`.

## Configure it

Edit [`config/lab.config.json`](config/lab.config.json):

| Key | Meaning |
| --- | --- |
| `organization` | Your Azure DevOps organization name |
| `project` | The project to create the Epic in. The pipeline overrides this with its own project |
| `areaPath` | The area path to stamp on every created item |

Add departments to `data/lookup.json`, and add tags to `data/tags.json`. Each tag must point at features that exist in the template.

## Run it

### Option A: pipeline

1. Create a pipeline from [`pipelines/azure-pipelines.yml`](pipelines/azure-pipelines.yml).
2. Enter a **Department code** (default `101`), tick **Dry run** for the first run, and run it.
3. Untick **Dry run** and run again to create the work items.

### Option B: local PowerShell

From the `labs/LAB3` folder:

```powershell
# Dry run: nothing is sent to Azure DevOps. Any non-empty token works here.
$env:SYSTEM_ACCESSTOKEN = 'dry-run-placeholder'
.\scripts\New-OnboardingHierarchy.ps1 -DeptCode 102 -DryRun

# Real run: use a PAT with Work Items: Read & Write. Never commit or share it.
$env:SYSTEM_ACCESSTOKEN = Read-Host 'Paste PAT'
.\scripts\New-OnboardingHierarchy.ps1 -DeptCode 102
```

The script prints a JSON summary. Each feature in the summary lists its tags, so you can check the tag list before a real run.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `was not found in the lookup file` | The code is not in `data/lookup.json` | Check the code, or add the department |
| `has no acronym` | The lookup entry is missing `acronym` | Add the field to that entry |
| `contains ';'` | A tag name has a semicolon | Rename the tag |
| `is listed more than once` | Two tags differ only by case | Remove one of them |
| `not in the process template` | A tag points at a feature id that does not exist | Fix the `features` list in `tags.json` |
| `401 Unauthorized` | Expired PAT or missing permission | Regenerate the PAT with *Work Items: Read & Write* |

## Next step

[LAB4](../LAB4/README.md) is the most advanced lab: a fixed Epic, a golden template, and output you can compare against an expected result.
