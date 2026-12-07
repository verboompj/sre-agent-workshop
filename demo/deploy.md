# Module 01: Deploy the VM02 IIS Add-on

Run commands from the repository root in the same shell session.
`$` denotes the prompt; do not type it. Use the actual deployment names.

## Prerequisites

Azure CLI with Bicep, `jq`, and an authenticated account are required.
VM02 must be running Windows with IIS, a healthy Azure Monitor Agent,
and its existing `cpu-perf` association. The selected pool must be Started
and local HTTP must return 200.

You need monitoring deployment permissions and, for apply or `--baseline`,
VM Run Command permission. Install missing Log Analytics query tooling only
when the CLI reports it; automatic extension installation is disabled.

## 1. Select the existing environment

```console
$ SUBSCRIPTION_ID='replace-with-your-subscription-uuid'
$ TARGET=(
  --subscription-id "$SUBSCRIPTION_ID"
  --resource-group rg-srelabcpurunaway
  --vm-name srelabcpurunaway-vm02
  --workspace-name srelabcpurunaway-law
)
$ ./demo/scripts/discover.sh "${TARGET[@]}"
```

Confirm the returned VM02, Windows computer name, workspace, and CPU
association. Discovery supports nested and legacy CLI status responses.
It never starts a VM.

## 2. Review and deploy

Review what-if, then apply and enter exact `DEPLOY`:

```console
$ ./demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}"
$ ./demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" --apply
```

This creates `sredemo-vm02-iis-events` (DCR and VM02 association) and
`sredemo-vm02-iis-alert`. Incremental deployment preserves existing VMs,
networking, workspace, and CPU collection. Ownership collisions are rejected.
Git Bash local template paths are converted for Windows CLI; Azure resource
IDs are not converted.

Apply inspects the selected pool and local HTTP without changing guest state.
Verify separately that the served site uses that pool. System events from
VM02 add ingestion costs. The IIS alert is enabled during deployment, using
the original scenario's IIS/System stopped/terminated query scoped to VM02.
Guest failures print the Run Command output and save it in the execution record.

## 3. Validate

Wait for ingestion, then check event collection and the healthy guest baseline:

```console
$ ./demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" --baseline
```

Expected: both VMs running with healthy agents and CPU associations, both
IIS baselines healthy, VM01's five-minute CPU average below 85%, owned demo
resources, and fresh VM02 events. Missing telemetry is a failure.
Omit `--baseline` to skip both guest Run Commands.

VM01 is inferred by replacing trailing `vm02` with `vm01`. For custom names,
add `--vm01-name <actual-name>` to validation. VM01 checks `DefaultAppPool`;
VM02 checks the pool selected with `--app-pool`.

```text
[PASS] VM01 running, Monitor Agent healthy, CPU collection present
[PASS] VM01 IIS pool Started, HTTP 200
[PASS] VM01 fresh CPU telemetry below 85% (average 10.5%, 5 samples)
[PASS] VM running, Monitor Agent healthy, CPU collection present
[PASS] IIS pool Started, HTTP 200
[PASS] Demo monitoring ownership and targets
[PASS] Fresh VM02 events
[PASS] IIS alert enabled and VM02 query verified
[INFO] Confirm alert delivery during the controlled IIS incident
```

## 4. Configure incident response

Follow the original [IIS incident-response guide](../scenarios/iis-app-pool/docs/02-configure-incident-response.md)
using the demo resource group and alert `sredemo-vm02-iis-alert`. Connect
Azure Monitor to the SRE Agent and use a **Review** response plan.

No event-ID or separate enablement step is required. Rerun `--apply` to
upgrade an earlier disabled demo alert. Deployment verifies its enabled
state and VM02 query; actual firing must be observed during the controlled
incident in [Demo Runbooks](./demo-runbooks.md#vm02-iis-app-pool-failure).

## Records and cleanup

Execution records stay under `demo/output/`. Cleanup tooling is pending.
Do not run scenario resource-group cleanup against this shared deployment;
remove only recorded demo-owned additions after review.

**Next:** [Run and recover the incidents](./demo-runbooks.md).
