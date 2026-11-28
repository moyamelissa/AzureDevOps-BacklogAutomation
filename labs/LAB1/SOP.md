# LAB1 - Standard Operating Procedure

A step-by-step walkthrough. Follow it top to bottom the first time. The [README](README.md) explains the why; this file is only the how.

**You need:** an Azure DevOps organization where you can create a project, and this repository cloned on your machine.

---

## Part A - Prepare Azure DevOps

### Step 1 - Create a sandbox project

1. Open `https://dev.azure.com/<your-organization>`.
2. Click **New project**.
3. Name it `Backlog Lab`. Leave visibility as **Private**.
4. Open **Advanced** and make sure **Work item process** is **Agile**. The labs create *User Story* items, which only exist in the Agile process.
5. Click **Create**.

Checkpoint: the project opens and the left menu shows **Boards**, **Repos**, and **Pipelines**.

### Step 2 - Push this repository into the project

1. Go to **Repos**. The new repository is empty, so Azure DevOps shows a **Push an existing repository from command line** panel with two commands.
2. On your machine, open a terminal in the cloned repository folder and run those two commands.

Checkpoint: **Repos** shows the `labs` folder.

### Step 3 - Let the pipeline create work items

1. Go to **Project settings** (bottom left) → **Permissions**.
2. Search for **Backlog Lab Build Service**. The full name ends with your organization name.
3. Open it and set **Create and edit work items** and **View work items in this node** to **Allow**.

If the identity is not listed yet, skip this step, run the pipeline once in Step 7 (it will fail with a permission error), then come back.

Checkpoint: both permissions show **Allow**.

## Part B - Configure the lab

### Step 4 - Point the lab at your organization

1. Open `labs/LAB1/config/lab.config.json`.
2. Replace `your-org` with your organization name (the part after `dev.azure.com/`).
3. Replace `Sample Project` with `Backlog Lab`.
4. Commit and push the change.

Checkpoint: **Repos** shows your values in the file.

### Step 5 - Read the template

1. Open `labs/LAB1/data/templates/process-template.json`.
2. Find the three features and the `User Story 1` with its `Task 1` under each.
3. Change nothing yet. The first run should create exactly what the README shows, so you have something to compare against.

Checkpoint: you can point at where a fourth feature would go.

## Part C - Run it through the pipeline

### Step 6 - Create the pipeline

1. Go to **Pipelines** → **Create Pipeline**.
2. Choose **Azure Repos Git**, then the `Backlog Lab` repository.
3. Choose **Existing Azure Pipelines YAML file**.
4. Set **Branch** to `main` and **Path** to `/labs/LAB1/pipelines/azure-pipelines.yml`. Click **Continue**.
5. Click the arrow next to **Run** and choose **Save**. Do not run yet.

Checkpoint: the pipeline exists and its YAML shows an `epicTitle` parameter.

### Step 7 - Dry run

1. Click **Run pipeline**.
2. Leave **Epic Name** as `Epic1`.
3. Tick **Dry run**.
4. Click **Run** and wait for the job to finish (about a minute on a hosted agent).
5. Open the **Create epic hierarchy** step and read the JSON at the end of the log.

Checkpoint: the log shows `"DryRun": true` and three features, each with one story and one task. **Boards → Work items** is still empty.

### Step 8 - Real run

1. Click **Run pipeline** again.
2. Leave **Epic Name** as `Epic1` and leave **Dry run** unticked.
3. Click **Run** and wait for it to finish.

If the step fails with `401` or `TF401027`, the Build Service permission from Step 3 is missing. Fix it and rerun.

Checkpoint: **Boards → Backlogs**, with **Epics** chosen in the view dropdown, shows `Epic1`. Expand it: Feature1, Feature2, Feature3, each with User Story 1 and Task 1.

### Step 9 - Prove it is repeatable

1. In the template, rename `Feature3` to `Feature4` and give it a second story:
   ```json
   { "title": "User Story 2", "tasks": [ "Task 1" ] }
   ```
2. Commit, push, and run the pipeline with **Epic Name** set to `Epic2`.

Checkpoint: `Epic2` appears with your changed structure and `Epic1` is untouched. Delete whichever you do not want; deleted items go to the Recycle Bin.

## Part D - Run it locally (optional)

### Step 10 - Create a personal access token

1. Click the **User settings** icon (top right) → **Personal access tokens** → **New Token**.
2. Name it `backlog-lab`, give it a short expiry, and under **Work Items** tick **Read & write**.
3. Click **Create** and copy the token. It is shown only once. Never paste it into a file in this repository.

### Step 11 - Run the script

Open PowerShell in `labs/LAB1` and run:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
$env:SYSTEM_ACCESSTOKEN = Read-Host 'Paste PAT'
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic3" -DryRun
.\scripts\New-BacklogHierarchy.ps1 -EpicTitle "Epic3"
```

Checkpoint: the first command prints the JSON summary and creates nothing; the second creates `Epic3` in the backlog.

## Done

You turned a JSON file into a backlog, twice, through a pipeline. Continue with [LAB2](../LAB2/SOP.md), which fills in descriptions, tags, area path and fields on the same template.
