# Module 90: Demo Runbooks

> Demo: CPU Runaway · IIS App Pool Failure · App Service Handover

Run one incident at a time and verify recovery before the next.
[Deployment](./deploy.md) covers VM02 monitoring. Run the commands below from
the repository root, with `SUBSCRIPTION_ID` set as in that guide. Replace the
resource names if your deployment differs. These existing injectors target
the demo resources explicitly; demo-local approval-gated recovery and cleanup
tools are not implemented yet.

## VM01 CPU Runaway

Reference: [CPU Runaway](../scenarios/cpu-runaway/README.md).
Default target: `srelabcpurunaway-vm01`.

### Fault injection

Verify IIS HTTP 200 and fresh CPU samples below 85%. Start one marked CPU
worker per logical processor, at least two, using the existing CPU injector.
Record the script path, marker, PIDs, target, and time.

> [!WARNING]
> **Inject CPU pressure on VM01 only**
>
> ```bash
> AZURE_SUBSCRIPTION_ID="${SUBSCRIPTION_ID:?Set SUBSCRIPTION_ID first}" \
>   ./scenarios/cpu-runaway/scripts/inject.sh \
>   --resource-group rg-srelabcpurunaway \
>   --vm-name srelabcpurunaway-vm01
> ```

### Investigation and resolution

Confirm sustained CPU above 85% and the alert. The SRE Agent attributes the
workers and proposes stopping them. An operator supplies a `CHG-`/`INC-`
ticket and exact `APPROVE`; the demo gate stops only attributed workers and
audits the result.

Verify workers stopped, CPU below 85%, IIS HTTP 200, and alert resolution.
Do not kill arbitrary PowerShell processes or delete shared resources.

## VM02 IIS App Pool Failure

Reference: [IIS App Pool Failure](../scenarios/iis-app-pool/README.md).
Default target: `srelabcpurunaway-vm02`, pool `DefaultAppPool`.

### Fault injection

Verify the served site uses the selected pool, pool Started, and HTTP 200.
Confirm event ingestion, then stop only that pool using the existing IIS injector.
Record the previous state, target, time, and HTTP 503. Do not stop W3SVC,
reboot VM02, or alter VM01.

> [!WARNING]
> **Stop DefaultAppPool on VM02 only**
>
> ```bash
> AZURE_SUBSCRIPTION_ID="${SUBSCRIPTION_ID:?Set SUBSCRIPTION_ID first}" \
>   ./scenarios/iis-app-pool/scripts/inject.sh \
>   --resource-group rg-srelabcpurunaway \
>   --vm-name srelabcpurunaway-vm02 \
>   --app-pool-name DefaultAppPool
> ```

### Investigation and resolution

The enabled IIS alert uses the original IIS/System stopped/terminated-event
query, scoped to VM02. The SRE Agent correlates that event with the stopped
pool and HTTP 503. Record its source, ID, description, and timestamp.
If the expected event or alert is absent, stop and investigate; do not claim
the incident was detected or substitute an unrelated System event.

An operator supplies a `CHG-`/`INC-` ticket and exact `APPROVE`. The demo gate
starts only the approved pool and audits attempted and terminal outcomes.
Verify pool Started, HTTP 200, alert resolution, and VM01 healthy.

Test actual alert delivery during the controlled incident. Historical failure
events may keep the alert active until the five-minute window expires.

The [existing IIS alert](../scenarios/iis-app-pool/infra/bicep/modules/alert.bicep)
uses Windows events collected by a DCR: stopped/terminated descriptions from
IIS sources or the System log. The demo keeps this event-based model, scoped
to VM02. No periodic guest monitor or synthetic event is installed.

## App Service HTTP 500 / Copilot Handover

Reference: [Cloud Agent Handover](../scenarios/cloud-agent-handover/README.md).
Demo deployment and the separate GitHub destination are pending.

### Fault injection

Deploy the known unfinished app to demo-owned resources. Verify healthy
endpoints and monitoring, then trigger the unfinished-feature button's six
requests. Record the app version, time, and HTTP 500s from `/api/feature`.

> [!WARNING]
> **Trigger six unfinished-feature requests**
>
> Only after deploying the demo app, set `APP_RESOURCE_GROUP` and `APP_NAME`
> to its actual resource group and App Service name. This is the CLI
> alternative to clicking the button once; do not run both.
>
> ```bash
> AZURE_SUBSCRIPTION_ID="${SUBSCRIPTION_ID:?Set SUBSCRIPTION_ID first}" \
>   ./scenarios/cloud-agent-handover/scripts/inject.sh \
>   --resource-group "${APP_RESOURCE_GROUP:?Set the demo app resource group}" \
>   --app-name "${APP_NAME:?Set the demo App Service name}" \
>   --attempts 6
> ```
>
> Expect HTTP 500 on all six attempts. Any other result requires investigation.

### Investigation and resolution

The SRE Agent identifies `NotImplementedException`, asks for approval, and
creates one unassigned issue. The learner assigns `copilot-swe-agent`.
A human reviews and merges the fix in an agreed demo repository; the operator
deploys reviewed code. Do not change this workshop's `main` or GitHub settings.

Verify HTTP 200 and the exact response:

```json
{"status":"completed","message":"The unfinished feature is now implemented."}
```

Confirm alert resolution. Reset by deliberately redeploying the unfinished
demo version after approval, not by resetting the workshop branch.

## Per-scenario execution records

Store evidence and audits under `demo/output/`; link them below.
Record targets, before/after health, script/app version, agent findings,
approval, action result, and reset. Never include secrets.

| UTC time | Scenario / target | Injection result | Approval / resolution | Evidence |
| --- | --- | --- | --- | --- |

Do not use existing approval wrappers unchanged if they write outside `demo/`.
Cleanup must preserve shared VMs, Bastion, network, workspace, and CPU DCR.
