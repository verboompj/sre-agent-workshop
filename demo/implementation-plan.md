# VM02 IIS Add-on Implementation Plan

> **For agentic workers:** Use executing-plans to implement this plan inline.
> Steps use checkbox syntax for tracking.

**Goal:** Build Bash tooling that adds IIS monitoring to existing VM02 without
redeploying the CPU environment or injecting faults.

**Architecture:** Read existing VM and workspace resources with Azure CLI.
Deploy an incremental Bicep template containing only a demo event DCR,
VM02 association, and initially disabled IIS alert. Keep evidence, tests,
and all new files in this directory.

**Tech Stack:** Bash, Azure CLI, jq, Bicep, Node.js built-in test runner.

**Spec:** [README.md](README.md), VM monitoring and isolation requirements,
plus the approved in-chat additive deployment design.

## Global Constraints

- No edits outside `demo/`; no publication to `main`. Branch-only commit/push
  subsequently authorized on 2026-12-07.
- No live Azure deployment or fault injection during implementation.
- Require an explicit subscription, resource group, VM02, and workspace.
- Never redeploy VMs, network, existing CPU collection, or shared workspace.
- Preview by default; require exact `DEPLOY` for application.
- Reject demo resource-name collisions and changed targets.
- Do not automatically install Azure CLI extensions.
- Never enable an unproven IIS event alert.
- Implement Bash deployment first; PaaS and lifecycle tooling are separate work.

## Task 1: Discovery and safety contract

**Files:** `scripts/common.sh`, `scripts/discover.sh`, `tests/deployment.test.mjs`.

**Interfaces:** All entry points accept `--subscription-id`, `--resource-group`,
`--vm-name`, `--workspace-name`, and optional `--prefix`, `--app-pool`.
Discovery produces target IDs, computer name, location, associations, and
workspace GUID. Shared functions reject invalid input and failed Azure calls.

- [x] Add mock-Azure tests for missing options, failed discovery, and wrong OS.
- [x] Run `node --test demo/tests/deployment.test.mjs`; expect failure before scripts exist.
- [x] Implement option parsing, explicit subscription arguments, VM power/AMA
      checks, workspace lookup, and association discovery.
- [x] Run the same tests and `bash -n` on each shell file.

## Task 2: Additive preview and deployment

**Files:** `infra/vm02-iis.bicep`, `scripts/deploy-vm02-iis.sh`,
`tests/deployment.test.mjs`.

**Interfaces:** Deployment uses the discovery contract. Default action is
`what-if`; `--apply` requires interactive `DEPLOY`. The alert is disabled until
an explicitly supplied event source/ID is verified in recent VM02 telemetry.
Existing owned resources must retain their recorded targets.

- [x] Add tests proving preview never creates resources, rejected confirmation
      never deploys, collisions fail, and existing enabled alerts are not
      silently disabled.
- [x] Implement `existing` VM/workspace declarations and the three additions.
      Use `Microsoft-Event` from System and Application logs.
- [x] Implement deployment with `az deployment group create --mode Incremental` only after
      successful what-if and confirmation.
- [x] Build Bicep with `az bicep build --file demo/infra/vm02-iis.bicep --outfile demo/infra/vm02-iis.test.json`.
- [x] Test generated ARM contains no writable VM or workspace resources.

## Task 3: Validation and operator documentation

**Files:** `scripts/validate-vm02-iis.sh`, `README.md`,
`tests/deployment.test.mjs`.

**Interfaces:** Validation checks deployed targets, current CPU associations,
and fresh Event ingestion. Optional evidence mode verifies the exact event
source/ID, pool name, and stopped/terminated description used by the alert.
Guest baseline inspection checks running pool and local HTTP 200 without
changing their state.

- [x] Test missing telemetry, wrong association, failed Azure calls, and
      successful evidence validation.
- [x] Document discovery, preview, apply, baseline, and evidence commands;
      distinguish tested tooling from unverified live deployment.
- [x] Run `node --test demo/tests/deployment.test.mjs` and Bash syntax checks.
- [x] Record actual local validation results in README; leave live execution
      as not performed.

Implementation initially remained uncommitted. On 2026-12-07 the user
subsequently authorized committing and pushing only this demo work on
`demo/vm02-iis-addon`, without publishing to `main`.

## Completion

All 14 targeted tests passed, including the compiled ARM assertions, with
`DEMO_ARM_TEMPLATE` pointing to the temporary compiled template.
Bash syntax and documentation file links passed. The compiled test template
was removed after validation.

[Demo Runbooks](demo-runbooks.md) now captures each scenario's fault,
resolution, reset, and evidence procedure. Injection/recovery tooling and
PaaS remain outside this deployment implementation.
