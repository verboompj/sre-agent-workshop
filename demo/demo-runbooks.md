# Demo Runbooks

Per-scenario fault injection and resolution guidance for the shared demo.
Deployment and resource ownership are documented in [README.md](README.md).

**Current status:** VM02 monitoring deployment tooling exists. Demo-local
fault injection and approval-gated recovery tools have not been implemented.
No fault has been injected or resolved as part of this work. The procedures
below are operator runbook designs, not a claim of live readiness.

Do not invoke existing scenario wrappers unchanged: some write output outside
`demo/`, use other resource defaults, or delete an entire resource group.
Do not bypass the approval gate with a direct recovery command.

## Common operating rules

- Verify subscription, actual resource IDs, and target ownership.
- Run one incident at a time. Verify recovery before starting another.
- Store all new logs, audit records, and supporting evidence under `demo/`.
- Missing telemetry is a failed prerequisite, not a healthy result.
- SRE Agent investigates and proposes; it does not directly remediate.
- VM recovery requires an authorized operator, `CHG-<number>` or
  `INC-<number>`, exact `APPROVE`, and an audited outcome.
- Deployment confirmation `DEPLOY` is not incident recovery approval.
- Preserve shared VM, network, Bastion, workspace, and CPU DCR resources.

## Scenario 1: VM01 CPU Runaway

**Target:** existing VM01, expected default `srelabcpurunaway-vm01`.

**Reference:** [CPU Runaway](../scenarios/cpu-runaway/README.md).

**Readiness:** original workshop exists; isolated demo lifecycle tools are
still required before using this page as an executable demo.

### Preconditions

1. Confirm actual VM01 resource and Windows computer names.
2. Confirm IIS returns HTTP 200 through the private operator access path.
3. Confirm fresh CPU Perf samples, settled below 85%.
4. Ensure no previous lab CPU workers remain.

### Fault injection

Use a demo-local injector implementing the original scenario's bounded
attribution model: one controlled PowerShell worker per logical processor,
at least two, with a scenario-specific script path and marker.

Record the worker marker, script path, process IDs, target, and injection time.
The injector must never kill arbitrary PowerShell processes.

### Observe and investigate

- Verify sustained CPU above 85% and the CPU alert.
- Correlate alert timestamps with Perf samples from VM01.
- Identify the attributed worker processes and their effect on IIS.
- Record the agent's root-cause evidence and proposed action.

### Resolution

1. Authorized operator reviews the attributed workers.
2. Supply a valid change/incident ticket and exact `APPROVE`.
3. Demo-local approval tool stops only positively attributed CPU workers.
4. Write attempted and terminal outcomes under `demo/`.
5. Confirm HTTP 200, fresh CPU samples below 85%, and alert resolution.

### Reset and acceptance

No attributed worker remains; VM01 and VM02 both serve healthy responses.
Do not delete the VMs, workspace, or CPU DCR to reset the incident.

## Scenario 2: VM02 IIS App Pool Failure

**Target:** existing VM02, expected default `srelabcpurunaway-vm02`.

**Pool:** `DefaultAppPool`, unless a different pool is explicitly verified.

**Reference:** [IIS App Pool Failure](../scenarios/iis-app-pool/README.md).

**Readiness:** [monitoring deployment](README.md#bash-vm02-deployment) is
implemented; fault injection and approval-gated recovery are not yet
implemented under `demo/`.

### Preconditions

1. Confirm VM02's pool is Started and the served site uses that pool.
2. Confirm HTTP 200; inspect both VMs' healthy baselines.
3. Deploy the demo event DCR and VM02 association.
4. Verify fresh VM02 events in Log Analytics.
5. Leave the new alert disabled until a controlled, attributed pool-stop
   signature has been observed. A normal administrative pool stop might not
   emit a suitable stopped/terminated event.

### Fault injection

The demo-local injector must stop only the explicitly selected pool on VM02.
Do not stop W3SVC, reboot the VM, or alter VM01.

Record target, pool, previous state, injection time, and the observed HTTP
result. The expected workload result is HTTP 503.

### Observe and investigate

- Verify HTTP 503 from the site using the stopped pool.
- Inspect System and Application events for the target computer/resource.
- Record the event's actual `Source`, `EventID`, `RenderedDescription`, and
  timestamp. Confirm it refers to this pool and the injected transition.
- Do not invent an event ID or use an unrelated service-stop event.
- After restoring the healthy baseline, use that verified signature with the
  deployment script's `--enable-alert` option within the evidence window.
- For a later approved repeat, verify an actual alert and SRE Agent incident.

If no suitable event is emitted, leave the alert disabled. Add a reliable
availability or pool-state signal in a separately reviewed change; do not
claim that event collection alone detects the incident.

### Resolution

1. Agent proposes restart of the specifically identified pool.
2. Authorized operator supplies a valid ticket and exact `APPROVE`.
3. Demo-local approval tool starts only that pool.
4. Write attempted and terminal outcomes under `demo/`.
5. Verify pool Started and HTTP 200.
6. Verify alert resolution after its evaluation window and VM01 remains healthy.

### Reset and acceptance

The pool is Started, the site returns HTTP 200, and both VMs remain intact.
An enabled event alert can remain active until its historical failure event
ages out of the five-minute query window; restarting the pool is not by
itself proof of alert resolution.

## Scenario 3: App Service HTTP 500 / Copilot Handover

**Target:** separately named, demo-owned App Service application.

**Reference:** [Cloud Agent Handover](../scenarios/cloud-agent-handover/README.md).

**Readiness:** design only. Demo deployment, application publishing, fault
tools, and the separate GitHub handover destination are not yet implemented
or authorized.

### Preconditions

1. Verify demo resource ownership and healthy app endpoints.
2. Deploy the known unfinished version of `POST /api/feature`.
3. Verify Application Insights and the route-specific alert.
4. Agree a separate demo repository before creating any issue or PR.
5. Do not modify this workshop's workflows, variables, or `main` branch.

### Fault injection

Select the demo application's unfinished-feature button, or use a future
demo-local injector to send the same six-request burst to `/api/feature`.
Record the app URL, deployed version, request timestamps, and HTTP 500s.

### Observe and investigate

Confirm the route-specific failures and `NotImplementedException`.
The rest of the app should remain healthy. The SRE Agent identifies the code
defect and proposes the handover rather than restarting infrastructure.

### Resolution

1. SRE Agent requests approval before creating one unassigned issue.
2. Learner reviews the issue and assigns `copilot-swe-agent`.
3. Copilot implements the endpoint and tests in the agreed demo repository.
4. Human reviews and approves the PR; never merge demo changes into this
   workshop's `main`.
5. Operator deploys the reviewed demo code.
6. Verify HTTP 200 and this exact JSON contract:

```json
{"status":"completed","message":"The unfinished feature is now implemented."}
```

7. Confirm route-specific failures stop and the alert resolves.

### Reset and acceptance

For a repeat demonstration, intentionally redeploy the known unfinished demo
version after approval. Restarting the app does not undo a code fix.
Do not reset the workshop branch or overwrite unrelated deployments.

## Per-scenario execution records

Append a record for each real injection and resolution. None have occurred yet.

| UTC time | Scenario and target | Phase | Ticket / approval | Measured result | Evidence path |
| --- | --- | --- | --- | --- | --- |

Each record must capture the deployed version or script version, before/after
health, exact fault target, agent findings, approval, action outcome, and reset
verification. Store supporting Markdown records under `demo/output/` and link
them here. Never include secrets or imply recovery from an unexecuted command.
