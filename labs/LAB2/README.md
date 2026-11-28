# LAB2 - Customise Every Work Item

**What you will learn:** going from titles-only to a fully described backlog. The same template from LAB1 now carries descriptions, tags, an area path, and any work item field you can name, and the pipeline still creates it in one run.

**Difficulty:** Starter

**Builds on:** [LAB1](../LAB1/README.md). Do that one first; this lab changes the template, not the idea.

---

## What is new compared with LAB1

| Concept | LAB1 | LAB2 |
| --- | --- | --- |
| Title and parent link | Yes | Yes |
| Description | No | Per item, plain text or HTML |
| Tags | No | Template-wide tags, plus extra tags per item |
| Area path | Project root | The team's default area, with a fallback chain |
| Other fields | No | Any field reference name, per item, such as priority or story points |

## The template

Every item in [`data/templates/process-template.json`](data/templates/process-template.json) can carry four optional keys:

```json
{
  "title": "User Story 1",
  "description": "<b>Acceptance criteria</b> can be written as HTML.",
  "tags": ["Frontend"],
  "fields": { "Microsoft.VSTS.Scheduling.StoryPoints": 3 },
  "tasks": [ "Task 1" ]
}
```

- `description` goes to `System.Description`. Azure DevOps renders it as HTML.
- `tags` are added to the template-wide `tags` list at the top of the file. Separate tags with list entries, never with `;` or `,` inside a name.
- `fields` is a map of field reference name to value. Find reference names under **Project settings → Process → your process → work item type → Fields**, or by hovering a field in the work item form with the `?` help. Common ones: `Microsoft.VSTS.Common.Priority`, `Microsoft.VSTS.Scheduling.StoryPoints`, `Microsoft.VSTS.Scheduling.OriginalEstimate`.
- Items that only need a title can stay plain strings, as in LAB1.

A field that does not exist on that work item type makes the whole request fail with a `TF51535` error naming the field. Fix the name or remove the entry.

## Area path

[`config/lab.config.json`](config/lab.config.json) adds two keys:

| Key | Meaning |
| --- | --- |
| `team` | The script asks Azure DevOps for this team's default area path and uses it |
| `areaPath` | Used if the team default cannot be resolved. If that is invalid too, items fall back to the project root |

The run log shows which path was used, with a warning for every fallback.

## Run it

Same as LAB1: create the pipeline from [`pipelines/azure-pipelines.yml`](pipelines/azure-pipelines.yml), run it once with **Dry run** ticked, then again without. Locally, from `labs/LAB2`:

```powershell
$env:SYSTEM_ACCESSTOKEN = Read-Host 'Paste PAT'
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic1" -DryRun
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic1"
```

Open `Epic1` in **Boards** afterwards: Feature1 has priority 1, its story has 3 story points and the tags `Lab2; Frontend`, and its task has an original estimate of 4 hours.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `TF51535: Cannot find field` | A `fields` key is misspelled or not on that work item type | Check the reference name in the process settings |
| `TF401347: Invalid tree name` | Neither the team default nor `areaPath` exists | Read the warnings; the script fell back to the project root |
| Tags look merged into one | A tag name contains `;` | Split it into separate list entries |
| Description shows raw tags | The text was HTML-escaped on the way in | Write the HTML directly in the JSON string |

## Next step

[LAB3](../LAB3/README.md) replaces the hard-coded epic name with a pipeline parameter that is looked up in a reference table.
