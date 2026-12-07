# Deploy the VM02 IIS Demo Add-on

Extend the existing CPU Runaway deployment with monitoring for VM02.
Do not redeploy the existing scenarios or their full infrastructure.

**Scope:** creates a demo event DCR, VM02 DCR association, and initially
disabled IIS alert. Existing VMs, networking, workspace, and CPU collection
are preserved. App Service deployment is not implemented yet.

See [Demo Runbooks](demo-runbooks.md) for per-scenario fault injection and
resolution. These deployment scripts never inject or resolve a fault.

## Prerequisites

- Bash: Git Bash, WSL, Linux, or Codespaces.
- Azure CLI, Bicep, and `jq`.
- An authenticated Azure account with access to the existing deployment and
  permission to create monitoring resources and the VM02 association.
- For apply or `--baseline`, permission to invoke VM Run Command.
- VM02 running Windows with healthy `AzureMonitorWindowsAgent`, IIS, and the
  original `cpu-perf` DCR association.
- The selected pool is Started and local IIS returns HTTP 200.
- Log Analytics query tooling available for validation. Automatic Azure CLI
  extension installation is disabled; handle any missing-extension error
  explicitly rather than continuing.

Run all commands from the repository root in the **same Bash session**.
Resource names below are defaults, not a verified inventory. Change them to
match your current deployment. No VM administrator password is required.

## 1. Set the existing deployment targets

> [!IMPORTANT]
> Replace the subscription UUID and confirm the resource group, VM02, and
> workspace. Do not target VM01 or another scenario's resource group.

```bash
SUBSCRIPTION_ID='replace-with-your-subscription-uuid'
TARGET=(
  --subscription-id "$SUBSCRIPTION_ID"
  --resource-group rg-srelabcpurunaway
  --vm-name srelabcpurunaway-vm02
  --workspace-name srelabcpurunaway-law
)
```

If required, authenticate separately with `az login`. Every script passes
the specified subscription explicitly; it does not change the default
subscription or write GitHub repository settings.

## 2. Discover the current deployment

> [!TIP]
> **Script to execute:** `bash demo/scripts/discover.sh "${TARGET[@]}"`
>
> Read-only Azure discovery. Records the actual VM resource ID, Windows
> computer name, workspace, and existing DCR associations.

```bash
bash demo/scripts/discover.sh "${TARGET[@]}"
```

Expected: JSON describing the intended VM02 and workspace, with the existing
`cpu-perf` association. A Markdown execution record is created locally under
`demo/output/`; discovery does not modify Azure resources.

Stop if discovery fails or any target is unexpected.

## 3. Preview the additions

> [!TIP]
> **Script to execute:** `bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}"`
>
> Default mode is **what-if only**. It does not create resources or invoke
> guest Run Command.

```bash
bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}"
```

Review what-if for these three demo-owned resources:

| Resource | Default name |
| --- | --- |
| Windows event DCR | `sredemo-vm02-iis-events` |
| VM02 DCR association | `sredemo-vm02-iis-events` |
| Scheduled query alert | `sredemo-vm02-iis-alert` |

Stop if the preview shows unexpected changes to shared resources. Name
collisions, mismatched ownership, or changed targets are rejected.

## 4. Apply the monitoring additions

> [!WARNING]
> **Script to execute:** `bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" --apply`
>
> This changes Azure monitoring resources and can increase ingestion costs.
> Review the new preview, then enter exact **`DEPLOY`** when prompted.
> This is not approval to inject or remediate an incident.

```bash
bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" --apply
```

After confirmation, the script inspects the pool and local HTTP response
through VM Run Command. A failed baseline blocks resource deployment; the
script does not install IIS or start/stop the pool.

It then applies the template in **Incremental** mode and checks that VM02's
original CPU association remains unchanged.

Expected: monitoring deployed, CPU association preserved, no fault injected.
The alert is disabled until its actual failure signature is proven.

The DCR collects System and Application events, including informational
events, from VM02 only. Monitor ingestion costs during the demo.

## 5. Validate collection and guest baseline

> [!TIP]
> **Script to execute:** `bash demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" --baseline`
>
> Wait for event ingestion first. Missing recent telemetry is a validation
> failure, not a healthy result.

```bash
bash demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" --baseline
```

Expected:

- Selected pool Started and local HTTP 200.
- Demo resources owned by this deployment and associated with VM02.
- Original CPU association present.
- Matching VM02 Event rows within the last 30 minutes.
- Explicit report that the alert remains disabled.

Without `--baseline`, validation does not invoke guest Run Command:

```bash
bash demo/scripts/validate-vm02-iis.sh "${TARGET[@]}"
```

Separately verify that the served site uses the selected pool, that private
operator access works, and that VM01 remains healthy. The local HTTP baseline
does not prove those conditions.

## 6. Enable the alert only after proven fault evidence

This is **not part of initial deployment**. Follow the
[VM02 runbook](demo-runbooks.md#scenario-2-vm02-iis-app-pool-failure) for a
separately authorized controlled fault and recovery. Demo-local injection
and approval-gated recovery tools are not implemented yet.

Observe the actual event source and ID, and verify that the event describes
the selected pool's stopped/terminated transition. Do not guess an event ID.
Restore the healthy baseline before applying the enabled alert.

> [!WARNING]
> **Script to execute after evidence is verified:** the command below with
> `--enable-alert`, the actual event source/ID, and `--apply`.
>
> The script requires matching VM02 fault telemetry from the last 30 minutes.
> If a normal pool stop emits no suitable event, leave the alert disabled.
> A reliable availability or pool-state signal then needs a separate change.

```bash
EVENT_SOURCE='replace-with-observed-source'
EVENT_ID='replace-with-observed-id'

bash demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" \
  --enable-alert \
  --event-source "$EVENT_SOURCE" \
  --event-id "$EVENT_ID" \
  --apply
```

Type `DEPLOY` after reviewing what-if. The query matches VM resource ID,
computer name, source, event ID, pool name, and stopped/terminated text.
The enabled alert evaluates a five-minute window.

Validate the fault evidence separately:

```bash
bash demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" \
  --event-source "$EVENT_SOURCE" \
  --event-id "$EVENT_ID"
```

An already enabled alert cannot be silently disabled by rerunning the default
deployment command. Supply its evidence options again; the same 30-minute
evidence requirement applies.

Actual alert delivery and SRE Agent incident routing still require live
verification; these scripts do not configure that routing.

## Custom names

For a different demo prefix or verified pool, add these arguments to `TARGET`
before discovery and reuse them for every subsequent command:

```bash
TARGET+=(--prefix mydemo-vm02-iis --app-pool DefaultAppPool)
```

Changing targets under an existing owned resource name is rejected. Do not
use a new prefix merely to bypass a collision.

## Records and cleanup

Every script writes a local Markdown record under `demo/output/`, with target
metadata and exit status. Preview and deployment records also capture command
results. Link real evidence in the
[execution table](demo-runbooks.md#per-scenario-execution-records).

> [!CAUTION]
> Demo cleanup scripting is not implemented yet. Do not run any existing
> scenario's resource-group cleanup against this shared environment.
> Remove only explicitly recorded demo-owned additions after review.

No live deployment has been performed as part of building these scripts.
Local validation is recorded in [README.md](README.md).
