# VM02 IIS Add-on: Implementation Summary

> Scope: additive VM02 monitoring · `demo/vm02-iis-addon`

## Design

Use existing VM02 and Log Analytics resources. Add a demo-owned event DCR,
VM02 association, and enabled IIS alert. Keep all assets and evidence under
`demo/`; preserve existing scenarios, infrastructure, workflows, and `main`.

## Implemented

- [x] Explicit subscription and target discovery, VM power/AMA checks.
- [x] Ownership/collision checks and preservation of CPU collection.
- [x] Incremental what-if/apply with exact `DEPLOY` confirmation.
- [x] Guest baseline inspection without pool/site changes.
- [x] Fresh event validation and enabled original-scenario IIS event query.
- [x] Markdown execution records and per-scenario runbooks.
- [x] Nested/legacy instance-view response handling.

## Validation

Use the Node.js test runner with Bash and `jq`:

```console
$ node --test demo/tests/deployment.test.mjs
```

Bicep compilation is checked separately. Set `DEMO_ARM_TEMPLATE` to the
compiled JSON to include additive-resource assertions in the same test run.

## Remaining work

Demo-local injection, approval-gated recovery, cleanup, PowerShell
counterparts, App Service deployment, and live alert/SRE Agent verification.

**Operator guides:** [Deploy](./deploy.md) · [Demo Runbooks](./demo-runbooks.md).
