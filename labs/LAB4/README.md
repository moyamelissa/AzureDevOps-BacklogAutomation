# LAB4 - Prescriptive Onboarding with Decision Branches

**What you will learn:** driving a backlog from a decision. A User Story has a Decision Result (`Pending`, `Yes`, or `No`). A webhook fires when it changes, and the sync job links the tasks for the selected branch under a decision record and unlinks the others without deleting them. It also covers Related-link markers as a way to store state in Azure DevOps.

**Difficulty:** Advanced · about 90 minutes, plus one-time Azure DevOps setup

**Builds on:** [LAB1](../LAB1/README.md), [LAB2](../LAB2/README.md) and [LAB3](../LAB3/README.md). All three are needed first.

---

## What is new compared with LAB3

| Concept | LAB3 | LAB4 |
| --- | --- | --- |
| Trigger | Manual run | Manual create, plus a webhook that runs the sync on every decision change |
| State | None kept | A Decision Result field on each decision story, and one decision record per group |
| Links | Parent-child only | Parent links, plus Related links whose comment marks the group and branch |
| Tasks | Always created under their story | Branch tasks are created with no parent, then linked or unlinked as the decision changes |

## Prerequisites

- An Azure DevOps project where you can add a field, set up a service hook, and create a pipeline
- A pipeline Build Service identity with *View* and *Edit* work items in the project
- Windows PowerShell 5.1

## The three rules

Each decision group has a list of member stories and two branches of tasks. The sync evaluates the group after every change:

| Members' Decision Result | Selected branch | Decision record tag | Yes tasks | No tasks |
| --- | --- | --- | --- | --- |
| Every member is `Yes` | Yes | `Yes` | Linked under the record | Unlinked |
| Any member is `No` | No | `No` | Unlinked | Linked under the record |
| Anything else (including blank) | Pending | `Pending` | Unlinked | Unlinked |

Two safety rules apply:

- **Nothing is deleted.** An unlinked task keeps its history and edits. It stays visible as a Related item on the decision record, and it is linked again if its branch is selected later.
- **Foreign parents are not touched.** If a branch task already has a parent other than its decision record, the sync stops with an error rather than rewiring it.

Running the sync again on an unchanged state makes no changes.

## How the decision is tracked

The template ([`data/templates/process-template.json`](data/templates/process-template.json)) defines each decision group by the story ids that belong to it and the id of an anchor story. The create job then writes three kinds of link. Each one has a comment that starts with `AutoDecision`:

```
decision record  <-> member story  :  AutoDecision;group=decision-01;anchor=<record id>;role=member
decision record  <-> branch task   :  AutoDecision;group=decision-01;anchor=<record id>;branch=Yes
```

The sync reads these comments to find the group, its members, and its branch tasks. You can inspect them in the **Links** tab of any of those work items.

## The hierarchy it creates

For the sample template and onboarding name *"Sample Group"*:

```
Epic: Sample Group
├── Feature: Step 1 - Confirm the group is ready              (Phase 1 - Readiness)
│   ├── User Story: Confirm the security group is onboarded   (member of decision-01)
│   ├── User Story: Confirm the approver is identified        (member of decision-01, anchor)
│   └── Issue: Decision record - Step 1 ...                   (state: Pending)
├── Feature: Step 2 - Confirm administrator credentials       (Phase 2 - Access Readiness)
│   ├── User Story: Confirm administrators have hardware tokens
│   ├── User Story: Confirm administrator accounts are separate  (member of decision-02, anchor)
│   └── Issue: Decision record - Step 2 ...                   (state: Pending)
└── Feature: Step 3 - Configure access                        (Phase 3 - Configuration)
    └── User Story: Configure the access groups

Branch tasks (no parent until the sync links them):
  decision-01 Yes: 2 tasks    decision-01 No: 4 tasks
  decision-02 Yes: 0 tasks    decision-02 No: 2 tasks
```

The output summary reports 3 features, 5 user stories, 2 decision records, and 8 branch tasks.

## One-time Azure DevOps setup

These steps are needed once per project. Nothing here is stored in the repository.

1. **Decision Result field.** In the process, add a picklist (string) field named `Custom.DecisionResult` with the values `Pending`, `Yes`, and `No`, default `Pending`. Add it to the **User Story** type and to the type used for decision records (`Issue` by default; change it with `-DecisionRecordType`). The process must have this field before any run.
2. **Permissions.** Grant the pipeline's Build Service *View* and *Edit* work items. The scripts use `System.AccessToken`, so no PAT is stored.
3. **Incoming webhook service connection.** In Project Settings → Service connections, create an *Incoming WebHook* connection named `DecisionWebhook` with the webhook name `WebHook`.
4. **Service hook.** In Project Settings → Service hooks, add a *Web Hooks* subscription for **Work item updated**. Set the work item type to **User Story** and the field to **Decision Result**. The URL is `https://dev.azure.com/{organization}/_apis/public/distributedtask/webhooks/WebHook?api-version=6.0-preview`.
5. **Pipeline.** Create a pipeline from [`pipelines/azure-pipelines.yml`](pipelines/azure-pipelines.yml). On the first run, authorize the webhook connection.

## Run it

### Create a backlog

Run the pipeline manually and enter an **Onboarding name**. Leave **Parent Epic ID** as `0` for a top-level Epic. A positive ID puts the Epic under an existing Epic and inherits its area path.

Running the create job twice creates two independent hierarchies. Delete the one you don't need. Deleted work items go to the Recycle Bin.

### Make a decision

Set **Decision Result** on a decision story to `Yes` or `No`. The service hook triggers the pipeline, the sync job runs for that story's group, and the decision record's tag and the branch links are updated.

### Local use

From `labs/LAB4`:

```powershell
$pat = $env:AZDO_PAT   # Work Items: Read & Write
.\scripts\New-PrescriptiveOnboarding.ps1 -OnboardingName 'Sample Group' -ParentEpicId 0 -Pat $pat -DryRun
.\scripts\New-PrescriptiveOnboarding.ps1 -OnboardingName 'Sample Group' -ParentEpicId 0 -Pat $pat
.\scripts\Sync-PrescriptiveDecision.ps1 -WorkItemId 12345 -Pat $pat
```

Use `-DryRun` on the create script first. It prints the counts without writing anything. The sync script has no dry run, because it changes state as it runs.

## What is not verified

- **Live Azure DevOps.** No live run has been done. Behaviour such as reverse Related links copying their comment to the story side is an assumption until you run it in a project.
- **Webhook payload.** The pipeline reads the changed work item id from `${{ parameters.WebHook.resource.id }}`. This expression is carried over from the source pipeline and has not been checked against a real webhook. If the sync job receives no id, check the payload in the service hook's delivery log.
- **Pipeline YAML.** It has not been parsed or run.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `Unsupported decision value 'X'` | A decision story has a value other than Pending, Yes, or No | Set the field to one of the three values |
| `Decision group 'decision-NN' is not defined in the template` | The story's marker names a group the template no longer has | Restore the group in the template, or remove the stale link |
| `has no member stories linked to decision record` | The record's member links were deleted by hand | Re-add a Related link to each member with a `role=member` comment, or re-create the onboarding |
| `has a parent other than the decision record; refusing to change it` | A branch task was given another parent | Remove that parent link, then set the decision again |
| `Field 'Custom.DecisionResult'` errors on create | The field is missing from the process, or from the record type | Complete setup step 1 |
| The sync job never runs | The service hook filter does not match, or the webhook connection is not authorized | Check the hook's filters and deliveries, then authorize the connection on the next run |

## Next step

This is the last lab in the series. Go back to the [labs index](../README.md) to compare the four, or to LAB1 to see how the same template model began.
