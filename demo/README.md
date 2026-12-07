# Shared SRE Agent Demo Environment

## Status and scope

Created: 2026-12-07.

**VM02 Bash deployment tooling is implemented. No live Azure discovery,
deployment, fault injection, or recovery has been executed as part of this
work.** Resource names below are
repository defaults, not a verified inventory of the live environment.

See [Demo Runbooks](demo-runbooks.md) for per-scenario fault injection,
investigation, resolution, reset, and evidence recording.
See [Deployment Guide](deploy.md) for step-by-step Bash commands.

This is an isolated demo extension, not a replacement for the workshop:

- Keep the CPU Runaway incident on VM01.
- Use the existing VM02 for IIS App Pool Failure.
- Add a separate Azure App Service application for the PaaS incident.
- Leave existing scenarios, the generated catalog, and workflows unchanged.
- Keep new demo assets, operational guidance, and execution records under
  `demo/`.
- Commit and push only demo work to `demo/vm02-iis-addon`, as authorized on
  2026-12-07. Do not open a pull request or publish changes to `main`.

This directory is deliberately outside the scenario catalog. It is not a new
scenario capsule and does not change the contribution contract.

## Proposed environment

| Resource | Purpose | Ownership |
| --- | --- | --- |
| Existing VM01 | CPU runaway competing with IIS | Shared existing infrastructure |
| Existing VM02 | Stopped IIS application pool producing HTTP 503 | Shared existing infrastructure |
| Existing Bastion and network | Private operator access to both VMs | Shared existing infrastructure |
| Existing Log Analytics workspace and CPU DCR | VM telemetry and CPU alert | Shared existing infrastructure |
| New VM02 event DCR, association, and IIS alert | IIS failure detection | Demo-owned additions |
| New App Service plan and application | Application HTTP 500 and code-fix handover | Demo-owned infrastructure |
| New PaaS monitoring and alert | Application exceptions and failed requests | Demo-owned infrastructure |

No third VM is needed. Retain VM02 rather than replacing its OS or resource.
The App Service addition incurs separate cost; the VM incident adds telemetry
and alerting costs without adding VM compute.

Default names to verify before live work:

| Item | Expected default |
| --- | --- |
| VM resource group | `rg-srelabcpurunaway` |
| VM01 ARM resource name | `srelabcpurunaway-vm01` |
| VM02 ARM resource name | `srelabcpurunaway-vm02` |
| Bastion | `srelabcpurunaway-bas` |
| Log Analytics workspace | `srelabcpurunaway-law` |

Use the actual deployment outputs and observed Windows computer names.
ARM resource names and the `Computer` field in Log Analytics are different.
Do not assume custom deployments use these defaults.

## Existing assets to reuse as reference

- [CPU Runaway guide](../scenarios/cpu-runaway/README.md)
- [CPU deployment and baseline](../scenarios/cpu-runaway/docs/01-deploy-infrastructure.md)
- [CPU monitoring configuration](../scenarios/cpu-runaway/infra/bicep/modules/monitoring.bicep)
- [IIS App Pool Failure guide](../scenarios/iis-app-pool/README.md)
- [IIS injector](../scenarios/iis-app-pool/scripts/inject.ps1)
- [IIS alert configuration](../scenarios/iis-app-pool/infra/bicep/modules/alert.bicep)
- [IIS approval gate](../scenarios/iis-app-pool/tools/Invoke-ApprovedRemediation.ps1)
- [App Service handover guide](../scenarios/cloud-agent-handover/README.md)
- [App Service setup behavior](../scenarios/cloud-agent-handover/docs/01-deploy-infrastructure.md)

Reuse their incident behavior and recovery models. Do not run their default
setup or cleanup scripts as shared-environment orchestration.

## Isolation requirements before implementation

### VM monitoring

The CPU environment currently declares a performance-counter DCR, not IIS
Windows event collection. Azure Monitor Agent being installed is not enough
to establish the IIS signal.

Add a separate demo-owned event DCR associated only with VM02, sending events
to the existing workspace. Do not overwrite or replace the CPU DCR or either
existing CPU DCR association.

The existing IIS alert searches broadly for stopped or terminated events.
The demo alert must target the verified VM02 Windows computer name and use
evidence attributable to the intended IIS pool. Verify that a controlled pool
stop actually produces the selected event before enabling the alert; do not
claim that an unrelated System event proves an IIS failure.

If a pool stop does not produce reliable telemetry, explicitly design an
availability or pool-state signal instead. Healthy HTTP 200 and injected HTTP
503 must still be verified independently.

### Scripts and audit output

Future demo lifecycle and approval tools must live under `demo/` and take
explicit resource targets. Demo evidence and audit output must also stay here.

The existing IIS approval wrapper writes to its own scenario's `output/`
directory and has no output-directory parameter. Running it unchanged would
violate this demo's isolation requirement. A demo-local approval tool is
therefore required before live execution.

Preserve the VM approval contract: authorized operator, `CHG-<number>` or
`INC-<number>` ticket, exact `APPROVE`, constrained action, and audited outcome.
The SRE Agent investigates and proposes recovery; it never executes it directly.

### App Service and GitHub

Use the existing handover application as the reference for a separate
demo-owned deployment. Its unfinished feature produces HTTP 500 while the
rest of the app remains healthy.

Do not run the existing App Service setup unchanged: it writes GitHub
repository variables and can remove legacy identity resources on reruns.
Demo deployment must avoid existing scenario resources and repository settings.

The recovery route remains approval before one unassigned issue, learner
assignment to `copilot-swe-agent`, a Copilot fix, and human review.

For this demo, any later GitHub issue or pull request needs explicit permission.
Use a separate demo repository for the code-fix handover if authorized; do not
merge demo changes into this workshop's `main` branch. Until that destination
is agreed, the live Copilot handover is not ready to run.

## Runbook

The full demo stages below describe future execution. VM02 monitoring
deployment commands are implemented in the next section. Fault injection,
approval-gated recovery, cleanup, PowerShell counterparts, and the PaaS
deployment are separate work; do not treat this as a complete live demo yet.

### Bash VM02 deployment

Run from the repository root using Bash (WSL, Git Bash, or Codespaces).
Required tools: Azure CLI with Bicep, `jq`, and an authenticated Azure account.
DCR associations are read through the core `az rest` command, using the
documented ARM response shape, without installing the monitor-control-service
extension. Log Analytics query commands must already be available. Scripts
disable automatic extension installation; install a missing CLI extension
explicitly only when the command reports that it is needed.

These scripts require the existing `cpu-perf` association from the CPU
workshop and the existing `AzureMonitorWindowsAgent` extension. They fail
rather than silently target a different environment.

Set your actual subscription ID before running:

```bash
SUBSCRIPTION_ID='replace-with-your-subscription-uuid'
TARGET=(
  --subscription-id "$SUBSCRIPTION_ID"
  --resource-group rg-srelabcpurunaway
  --vm-name srelabcpurunaway-vm02
  --workspace-name srelabcpurunaway-law
)

# Read-only Azure discovery; creates a local Markdown evidence record.
bash demo/scripts/discover.sh "${TARGET[@]}"

# Preview only: no resource creation and no guest Run Command.
bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}"

# Preview again, then type DEPLOY to apply additive monitoring.
bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" --apply

# After ingestion: check deployed targets, fresh events, and guest health.
bash demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" --baseline
```

The application step uses VM Run Command only to inspect the selected pool's
state and local HTTP response. It does not install IIS, start/stop a pool,
change the site, or inject a fault. A stopped pool or non-200 local response
blocks application. This baseline check does not replace verification that
the served site actually uses the selected pool.

Deployment creates exactly three resources: the demo DCR, its VM02 association,
and the disabled alert. It uses incremental mode, checks existing ownership,
and verifies the original VM02 CPU association is unchanged afterward.
It does not alter VM01, redeploy the shared infrastructure, register providers,
modify GitHub, or automatically configure SRE Agent incident routing.

The initial DCR collects System and Application events from VM02, including
informational events. This can increase ingestion costs. The alert remains
disabled until the actual failure signature is proven; query validation is
skipped only for the disabled bootstrap alert so a not-yet-created Event
table does not prevent collection setup.

After a separately approved controlled fault and recovery, supply the actual
observed event source and ID. Do not guess values:

```bash
# Replace these with the actual source and ID observed for this pool.
EVENT_SOURCE='replace-with-observed-source'
EVENT_ID='replace-with-observed-id'
bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" \
  --enable-alert --event-source "$EVENT_SOURCE" --event-id "$EVENT_ID" --apply
```

Enabling requires a matching event in the last 30 minutes: target VM resource
ID, computer name, source, event ID, pool name in the description, and
stopped/terminated text. The alert evaluates that signature over five minutes.
If the chosen pool stop emits no such event, this event-based alert cannot be
enabled; use the fallback design described in [Demo Runbooks](demo-runbooks.md).

Rerunning deployment with an already enabled alert requires its evidence
options; the script refuses to silently disable it. Before each mutation,
review what-if and use exact `DEPLOY`. Validation reports telemetry and enabled
state separately; actual alert delivery and SRE Agent investigation still
need live verification.

Discovery, previews, deployments, and validation create Markdown execution
records under `demo/output/`, with target metadata and exit status. No output
is written into existing scenario folders. Link relevant records into the
[per-scenario execution table](demo-runbooks.md#per-scenario-execution-records).

### 1. Discover and record the existing environment

Run from the repository root in PowerShell 7, only when live discovery is
authorized. Authenticate separately if needed; do not print credentials.

```powershell
az account show --query "{subscription:name,id:id}" --output json
if ($LASTEXITCODE) { throw "Unable to read the active Azure subscription." }

$ResourceGroup = 'rg-srelabcpurunaway'
az vm list --resource-group $ResourceGroup `
  --query "[].{name:name,computerName:osProfile.computerName,size:hardwareProfile.vmSize}" `
  --output table
if ($LASTEXITCODE) { throw "Unable to inspect the existing VMs." }

az resource list --resource-group $ResourceGroup `
  --query "[].{name:name,type:type}" --output table
if ($LASTEXITCODE) { throw "Unable to inspect the existing resources." }
```

Confirm the intended subscription and resource group before proceeding.
Record actual names, deployment region, VM power states, workspace, DCR
associations, existing alerts, and SRE Agent investigation scope.

### 2. Establish a healthy baseline

- VM01 and VM02 must both serve HTTP 200 through the private access path.
- CPU telemetry must be present, with VM01 settled below the 85% threshold.
- Verify VM02's actual pool name and its association with the served site.
- Missing telemetry is a failed prerequisite, not proof of health.
- Do not expose public HTTP or RDP to work around access failures.

### 3. Prepare the demo additions

- Implement and validate demo-local setup, injection, validation, approval,
  reset, and cleanup tools, with Bash and PowerShell counterparts.
- Provision only the VM02 event collection and alert additions in the shared
  VM environment.
- Provision the separately named App Service demo and its monitoring.
- Give the SRE Agent investigation access only to the intended demo resources.
- Verify telemetry, alert delivery, and all three healthy baselines.
- Record every new resource and its ownership before injecting faults.

### 4. Run VM01 CPU runaway

1. Start only the scenario-marked CPU workers on VM01.
2. Confirm sustained CPU above 85% and the CPU alert.
3. Have the SRE Agent investigate and identify the attributed workers.
4. An authorized operator supplies a ticket and explicit approval.
5. Stop only the attributed lab workers and write the audit result under `demo/`.
6. Verify HTTP 200, CPU recovery, and alert resolution.

Do not proceed to another fault until recovery is verified.

### 5. Run VM02 IIS app-pool failure

1. Confirm VM02 is healthy and its target pool is running.
2. Stop only that pool on VM02.
3. Verify HTTP 503 and the selected VM02-specific telemetry and alert.
4. Have the SRE Agent distinguish a stopped pool from CPU saturation.
5. An authorized operator supplies a ticket and explicit approval.
6. Restart only the approved pool and write the audit result under `demo/`.
7. Verify the pool is started, HTTP 200 is restored, and the alert resolves.
8. Confirm VM01 remained healthy throughout.

### 6. Run App Service HTTP 500

1. Verify the app's healthy baseline.
2. Trigger the unfinished feature's failed request burst.
3. Confirm route-specific HTTP 500 telemetry and the alert.
4. Have the SRE Agent investigate the application exception.
5. With separate authorization and an agreed demo repository, demonstrate the
   approved issue and Copilot handover.
6. Review the fix and tests, then deploy only the approved demo code.
7. Verify HTTP 200 and the exact endpoint response:

```json
{"status":"completed","message":"The unfinished feature is now implemented."}
```

After a code fix, repeat demonstrations require an intentional redeployment
of the known unfinished demo version. A process restart does not reset this
incident. Never reset the workshop branch to recreate the fault.

### 7. Reset or clean up

- Reset means restoring the healthy shared VM baseline without deleting VMs.
- Stop only demo-attributed CPU workers and restore the approved IIS pool.
- Remove only recorded demo-owned alerts, DCR associations, and event DCR.
- Remove PaaS resources only after checking their demo ownership.
- Preserve the existing CPU DCR, workspace, Bastion, network, VMs, and alerts.
- Never run a scenario's resource-group cleanup against the shared VM group.
- Verify both VMs are healthy after reset and record cleanup outcomes.

## Execution record

Append one entry here after each authorized activity. Record timestamps,
targets, commands or demo script versions, measured results, approval ticket
where applicable, and evidence paths. Do not include passwords, tokens,
connection strings, or other secrets.

| Date | Activity | Result |
| --- | --- | --- |
| 2026-12-07 | Agreed layout | Extend: VM01 CPU, VM02 IIS, separate App Service |
| 2026-12-07 | Repository inspection | Existing scenario assets inspected; pre-existing worktree changes left untouched |
| 2026-12-07 | Scope confirmation | User selected Markdown/runbook only |
| 2026-12-07 | Runbook creation | Documentation added under `demo/`; no existing files changed by this task |
| 2026-12-07 | Implementation authorized | VM02 additive Bash tooling and per-scenario runbooks; no live Azure execution |
| 2026-12-07 | Local branch | `demo/vm02-iis-addon`; no commit or push |
| 2026-12-07 | Tooling implementation | Discovery, incremental preview/apply, ownership checks, event validation, and guest baseline inspection under `demo/` |
| 2026-12-07 | Local validation | 14 mock-Azure/compiled-ARM tests passed; Bash syntax and documentation file links passed; Bicep compiled without template warnings |
| 2026-12-07 | CLI dependency check | Local monitor-control-service extension absent; association discovery uses core ARM REST instead, with no extension installed |
| 2026-12-07 | Publication authorized | User requested commit and push of demo work to `demo/vm02-iis-addon` only; main and unrelated changes excluded |
| 2026-12-07 | Deployment page | Added `deploy.md` with script execution callouts, prerequisites, preview/apply, validation, and evidence-gated alert enablement |
| 2026-12-07 | Discovery correction | Reproduced nested Azure CLI `instanceView.statuses` response; support both nested and legacy status arrays and distinguish missing power state from stopped VM |
| 2026-12-07 | Correction validation | All 15 Bash deployment tests passed, including the reproduced discovery error; shell syntax and deployment documentation links passed |
| 2026-12-07 | Deployment layout | Matched the prerequisite guide layout: short prose and direct executable commands in fenced Bash blocks |

**Next authorization needed:** live discovery/preview, followed by reviewed
deployment. Isolated injection/recovery/cleanup tools and PaaS remain separate
implementation work. No operational readiness or Azure recovery is claimed.
