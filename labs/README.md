# Backlog Automation Labs

Three hands-on labs for automating Azure DevOps backlogs with PowerShell. Each one is self-contained: clone the repo, point the lab's config at your own organization, and run it. The sample data is generic.

Work through them in order. Each lab adds one idea to the one before it.

| Lab | Concept | Difficulty | Time | Start here |
| --- | --- | --- | --- | --- |
| [LAB1](LAB1/README.md) | Turn a JSON file into a backlog structure, repeatably through a pipeline | Starter | ~30 min | Yes |
| [LAB2](LAB2/README.md) | Drive the template from a lookup table, and apply tags from a separate tag list | Intermediate | ~45 min | After LAB1 |
| [LAB3](LAB3/README.md) | Keep decision state in Azure DevOps: a decision record, Related-link markers, and a webhook-driven sync | Advanced | ~90 min + setup | After LAB2 |

## What every lab has

- `README.md`: what you will learn, prerequisites, how to run it, and troubleshooting
- `config/lab.config.json`: your organization, project, and area path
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

