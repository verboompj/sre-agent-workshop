# Demo: Shared SRE Agent Environment

> Demo: `vm02-iis-addon` · Azure Virtual Machines + App Service

Run commands from the repository root. Extend the existing CPU Runaway
environment: keep CPU saturation on VM01 and use VM02 for IIS app-pool
failure. App Service is the planned PaaS addition.

All new assets stay under `demo/` on branch `demo/vm02-iis-addon`.
Existing scenarios, workflows, and `main` remain unchanged.

## Prerequisites

The [CPU Runaway environment](../scenarios/cpu-runaway/docs/01-deploy-infrastructure.md)
must already be deployed, with both Windows/IIS VMs, Bastion, networking,
Log Analytics, Azure Monitor Agent, and CPU collection.

If it is not deployed, follow that deployment guide and verify the healthy
baseline first. Deployment does not inject the CPU fault. The demo scripts
extend the existing environment; they do not create the base and fail if
required resources are missing.

## Cost profile

Reuse the existing two VMs, Bastion, and workspace. The IIS addition creates
monitoring resources and adds event ingestion costs, not another VM.
App Service will incur separate compute and monitoring costs.

## Module index

1. [Deploy the VM02 monitoring add-on](./deploy.md)
2. [Run and recover each incident](./demo-runbooks.md)
3. [Implementation summary](./implementation-plan.md)

## Demo environment

| Resource | Incident | Status |
| --- | --- | --- |
| VM01 | [CPU Runaway](../scenarios/cpu-runaway/README.md) | Existing workshop; isolated demo lifecycle tools pending |
| VM02 | [IIS App Pool Failure](../scenarios/iis-app-pool/README.md) | Monitoring scripts implemented; injection/recovery tools pending |
| App Service | [Copilot Handover](../scenarios/cloud-agent-handover/README.md) | Demo deployment pending |

Use the actual deployment names. Defaults are `rg-srelabcpurunaway`,
`srelabcpurunaway-vm01`, `srelabcpurunaway-vm02`, and `srelabcpurunaway-law`.

## Demo commands

Set `TARGET` as shown in [Deploy](./deploy.md). `$` denotes the shell prompt.

```console
$ ./demo/scripts/discover.sh "${TARGET[@]}"
$ ./demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}"
$ ./demo/scripts/deploy-vm02-iis.sh "${TARGET[@]}" --apply
$ ./demo/scripts/validate-vm02-iis.sh "${TARGET[@]}" --baseline
```

Deployment adds an event DCR, VM02 association, and enabled IIS alert,
using the original scenario's IIS/System stopped/terminated-event query.
It preserves the original CPU collection and requires exact `DEPLOY` to
apply. No deployment script injects a fault or configures SRE Agent routing.

## Incident and remediation flow

The SRE Agent investigates and proposes recovery. VM recovery requires an
authorized operator, a `CHG-` or `INC-` ticket, exact `APPROVE`, and an audit.
App Service uses approved issue creation, learner assignment to
`copilot-swe-agent`, a reviewed PR, and deployment in an agreed demo repository.

Run one incident at a time. Do not run existing scenario setup, approval,
or resource-group cleanup unchanged: they can target other resources or
write outside `demo/`. Preserve shared VMs, network, workspace, and CPU DCR.

## Execution record

Scripts write Markdown evidence under `demo/output/`. Record real injections
and recoveries in [Demo Runbooks](./demo-runbooks.md#per-scenario-execution-records).
Do not include secrets.

| Date | Activity | Result |
| --- | --- | --- |
| 2026-12-07 | Demo tooling | VM02 discovery, deployment, and validation implemented; no changes to existing scenarios |
| 2026-12-07 | Branch publication | Demo work pushed to `demo/vm02-iis-addon`; no merge to main |
| 2026-12-07 | User execution | Discovery status-shape error corrected; deployment attempt exposed Git Bash template-path conversion error |
| 2026-12-07 | Path correction | Local template path converted for Windows CLI; Azure resource IDs preserved |
| 2026-12-07 | Validation | All 17 tests passed, including compiled ARM and native-path checks; shell syntax and documentation links passed |
| 2026-12-07 | Baseline correction | Accept Run Command stdout status, require the success marker with no guest errors, and record guest diagnostics |

Local checks do not prove live readiness. No successful live deployment or
incident recovery has been recorded.
