# Backlog Automation Labs

These labs are a hands-on way to get familiar with Azure DevOps pipelines for backlog management. Creating the same set of work items by hand for every new initiative or onboarding is slow and easy to get wrong. The labs show how to describe that structure once, in a file, and let a pipeline create it whenever it is needed.

Each lab is self-contained. Clone the repo, point the config at your own organization, and run it. The sample data is generic, so you can experiment without touching a real backlog. Work through them in order, since each one builds on the last.

**Table 1 - Labs at a glance**

| Lab | Concept | Difficulty |
| --- | --- | --- |
| [LAB1](LAB1/README.md) | Turn a JSON file into a backlog structure, repeatably through a pipeline | Starter |
| [LAB2](LAB2/README.md) | Fully customise the backlog: descriptions, tags, area path and custom fields | Starter |
| [LAB3](LAB3/README.md) | Tie a pipeline parameter to a lookup value, such as a department code | Intermediate |
| [LAB4](LAB4/README.md) | Keep decision state in Azure DevOps: a decision record, Related-link markers, and a webhook-driven sync | Advanced |

## What every lab has

- `README.md`: what you will learn, prerequisites, how to run it, and troubleshooting
- `config/lab.config.json`: your organization and project; later labs add a team and area path
- `data/`: the template and any reference data
- `scripts/`: a thin wrapper plus a PowerShell module with the logic
- `pipelines/azure-pipelines.yml`: the same run, as an Azure Pipeline

## Before you start

1. Create a project in Azure DevOps you can experiment in, or use a sandbox project.
2. Create a personal access token with *Work Items: Read & Write* for local runs. Never commit it.
3. Set `organization` in each lab's `config/lab.config.json` to your organization name.
4. Use `-DryRun` first in every lab that supports it. It shows what would be created without writing anything.

## Requirements

Windows PowerShell 5.1. Each lab runs on a plain PowerShell session and needs no extra modules.

