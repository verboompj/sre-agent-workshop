import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync, rmSync, existsSync, mkdirSync, cpSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const demo = fileURLToPath(new URL('../', import.meta.url));
const bash = process.env.DEMO_TEST_BASH ??
  (process.platform === 'win32' ? 'C:\\Program Files\\Git\\bin\\bash.exe' : 'bash');
const subscription = '11111111-1111-1111-1111-111111111111';
const rgId = `/subscriptions/${subscription}/resourceGroups/lab`;
const vmId = `${rgId}/providers/Microsoft.Compute/virtualMachines/vm02`;
const workspaceId = `${rgId}/providers/Microsoft.OperationalInsights/workspaces/law`;
const dcrId = `${rgId}/providers/Microsoft.Insights/dataCollectionRules/sredemo-vm02-iis-events`;
const alertId = `${rgId}/providers/Microsoft.Insights/scheduledQueryRules/sredemo-vm02-iis-alert`;
const options = ['--subscription-id', subscription, '--resource-group', 'lab',
  '--vm-name', 'vm02', '--workspace-name', 'law'];

function run(script, extra = [], scenario = '', input = '', targetOptions = options) {
  const temp = mkdtempSync(join(tmpdir(), 'sre-demo-test-'));
  try {
    const isolatedDemo = join(temp, 'demo');
    mkdirSync(isolatedDemo);
    for (const directory of ['scripts', 'infra']) {
      if (existsSync(join(demo, directory))) {
        cpSync(join(demo, directory), join(isolatedDemo, directory), { recursive: true });
      }
    }
    const fixtures = {
      account: { id: subscription, name: 'Test subscription' },
      vm: { id: vmId, location: 'eastus2', osProfile: { computerName: 'srecpu02' },
        storageProfile: { osDisk: { osType: 'Windows' } } },
      vm01: { id: `${rgId}/providers/Microsoft.Compute/virtualMachines/vm01`,
        location: 'eastus2', osProfile: { computerName: 'srecpu01' },
        storageProfile: { osDisk: { osType: 'Windows' } } },
      instance: { instanceView: { statuses: [{ code: 'PowerState/running' }] } },
      ama: { provisioningState: 'Succeeded' },
      workspace: { id: workspaceId, location: 'eastus2',
        customerId: '22222222-2222-2222-2222-222222222222' },
      associations: [{ name: 'cpu-perf', properties: { dataCollectionRuleId: 'cpu-dcr' } }],
      resources: [],
      logs: [{ TableName: 'PrimaryResult', Count: 1 }],
      cpu: [{ Samples: '5', AvgCpu: '10.5' }],
      baseline: { value: [
        { code: 'ComponentStatus/StdOut/succeeded', level: 'Info', message: 'SRE_DEMO_BASELINE_OK\r\n' },
        { code: 'ComponentStatus/StdErr/succeeded', level: 'Info', message: '' },
      ] },
    };
    if (scenario === 'linux') fixtures.vm.storageProfile.osDisk.osType = 'Linux';
    if (scenario === 'stopped') fixtures.instance.instanceView.statuses[0].code = 'PowerState/deallocated';
    if (scenario === 'legacy-instance-view') fixtures.instance = fixtures.instance.instanceView;
    if (scenario === 'missing-statuses') fixtures.instance = { instanceView: {} };
    if (scenario === 'unknown-power-state') {
      fixtures.instance.instanceView.statuses = [{ code: 'ProvisioningState/succeeded' }];
    }
    if (['no-telemetry', 'owned-no-telemetry'].includes(scenario)) fixtures.logs[0].Count = 0;
    if (scenario === 'bad-baseline') {
      fixtures.baseline.value[0].message = '';
      fixtures.baseline.value[1].message = 'Target pool is not started.';
    }
    if (scenario === 'baseline-stderr') fixtures.baseline.value[1].message = 'HTTP baseline failed.';
    if (scenario === 'baseline-marker-stderr') {
      fixtures.baseline.value[0].message = '';
      fixtures.baseline.value[1].message = 'SRE_DEMO_BASELINE_OK';
    }
    if (scenario === 'vm01-high-cpu') fixtures.cpu[0].AvgCpu = '85';
    if (scenario === 'vm01-no-cpu') fixtures.cpu[0] = { Samples: '0', AvgCpu: 'None' };
    if (scenario === 'vm01-numeric-cpu') fixtures.cpu[0] = { Samples: 5, AvgCpu: 10 };
    if (scenario === 'vm01-invalid-cpu') fixtures.cpu[0].AvgCpu = 'invalid';
    const tags = { demo: 'sredemo-vm02-iis', targetVm: vmId,
      targetWorkspace: workspaceId, appPool: 'DefaultAppPool' };
    fixtures.alert = { id: alertId, tags, properties: {
      enabled: scenario !== 'disabled',
      scopes: [workspaceId],
      criteria: { allOf: [{ query: `Event
| where Computer =~ 'srecpu02' and _ResourceId =~ '${vmId}'
| where Source has "IIS" or EventLog == "System"
| where RenderedDescription has "stopped" or RenderedDescription has "terminated"
| summarize FailureCount=count()` }] },
    } };
    if (['owned', 'owned-no-telemetry', 'wrong-association', 'enabled', 'collision',
      'vm01-stopped', 'vm01-bad-iis', 'vm01-high-cpu', 'vm01-no-cpu',
      'vm01-numeric-cpu', 'vm01-invalid-cpu', 'disabled'].includes(scenario)) {
      fixtures.resources = [{ id: dcrId }, { id: alertId }];
      fixtures.dcr = { id: dcrId, tags, properties: {
        destinations: { logAnalytics: [{ workspaceResourceId: workspaceId }] },
      } };
      fixtures.associations.push({
        name: 'sredemo-vm02-iis-events',
        properties: { dataCollectionRuleId: scenario === 'wrong-association' ? 'other-dcr' : dcrId,
          description: 'sredemo-vm02-iis: VM02 IIS event collection' },
      });
      if (scenario === 'collision') fixtures.dcr.tags = { demo: 'someone-else' };
    }
    writeFileSync(join(temp, 'fixtures.json'), JSON.stringify(fixtures));
    writeFileSync(join(temp, 'az'), `#!/usr/bin/env bash
set -euo pipefail
printf '%s\\n' "$*" >> "$DEMO_TEST_LOG"
if [[ "$DEMO_TEST_SCENARIO" == azure-failure ]]; then
  echo 'Azure request failed' >&2; exit 9
fi
case "$1 $2 \${3:-}" in
  'account show '*) key=account ;;
  'vm show '*)
    if [[ "$*" == *"--name vm01 "* || "$*" == *"--name custom-first "* ]]; then key=vm01; else key=vm; fi ;;
  'vm get-instance-view '*)
    if [[ "$DEMO_TEST_SCENARIO" == vm01-stopped && "$*" == *"--name vm01 "* ]]; then
      echo '{"instanceView":{"statuses":[{"code":"PowerState/deallocated"}]}}'; exit
    fi
    key=instance ;;
  'vm extension show') key=ama ;;
  'vm run-command invoke')
    if [[ "$DEMO_TEST_SCENARIO" == vm01-bad-iis && "$*" == *"--name vm01 "* ]]; then
      echo '{"value":[{"code":"ComponentStatus/StdErr/succeeded","message":"VM01 HTTP baseline failed."}]}'; exit
    fi
    key=baseline ;;
  'monitor log-analytics workspace') key=workspace ;;
  'rest --method get')
    if [[ "$DEMO_TEST_SCENARIO" == cpu-changed-after-deploy ]] &&
      grep -q 'deployment group create' "$DEMO_TEST_LOG"; then
      jq '.associations[0].properties.dataCollectionRuleId = "unexpected" | {value:.associations}' "$DEMO_TEST_FIXTURES"
    else
      jq '{value:.associations}' "$DEMO_TEST_FIXTURES"
    fi
    exit ;;
  'monitor log-analytics query')
    if [[ "$*" == *"Perf"* ]]; then key=cpu; else key=logs; fi ;;
  'resource list '*) key=resources ;;
  'resource show '*)
    if [[ "$*" == *scheduledQueryRules* ]]; then
      if [[ "$DEMO_TEST_SCENARIO" == deployment-disabled && "$*" == *scheduledQueryRules* ]]; then
        jq '.alert.properties.enabled = false | .alert' "$DEMO_TEST_FIXTURES"; exit
      fi
      key=alert
    else key=dcr; fi ;;
  'deployment group what-if') echo '{}'; exit ;;
  'deployment group create')
    if [[ "$DEMO_TEST_SCENARIO" == deployment-failure ]]; then exit 7; fi
    echo '{"properties":{"provisioningState":"Succeeded"}}'; exit ;;
  *) echo "Unexpected mock command: $*" >&2; exit 8 ;;
esac
jq --arg key "$key" '.[$key]' "$DEMO_TEST_FIXTURES"
`, { mode: 0o755 });
    // Let Bash convert the Windows temp path before prepending it to PATH.
    const result = spawnSync(bash, ['-c',
      'export PATH="$(cd "$1" && pwd):$PATH"; shift; exec bash "$@"',
      'test', temp, join(isolatedDemo, 'scripts', script), ...targetOptions, ...extra], {
      encoding: 'utf8', input,
      env: { ...process.env, MSYS_NO_PATHCONV: '1',
        DEMO_TEST_FIXTURES: join(temp, 'fixtures.json'),
        DEMO_TEST_LOG: join(temp, 'commands.log'), DEMO_TEST_SCENARIO: scenario },
    });
    if (result.error) throw result.error;
    return { ...result, commands: existsSync(join(temp, 'commands.log')) ?
      readFileSync(join(temp, 'commands.log'), 'utf8') : '' };
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

test('discovery resolves the existing VM and preserves CPU association evidence', () => {
  const result = run('discover.sh');
  assert.equal(result.status, 0, result.stderr);
  const discovered = JSON.parse(result.stdout);
  assert.equal(discovered.vmId, vmId);
  assert.equal(discovered.computerName, 'srecpu02');
  assert.equal(discovered.associations[0].name, 'cpu-perf');
  assert.doesNotMatch(result.commands, /deployment group create|run-command invoke/);
  for (const line of result.commands.trim().split('\n')) {
    assert.ok(line.includes(`--subscription ${subscription}`), line);
  }
});

test('discovery accepts legacy top-level instance-view statuses', () => {
  const result = run('discover.sh', [], 'legacy-instance-view');
  assert.equal(result.status, 0, result.stderr);
});

test('missing VM power state is not misreported as stopped', () => {
  for (const scenario of ['missing-statuses', 'unknown-power-state']) {
    const result = run('discover.sh', [], scenario);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Unable to determine VM power state/);
    assert.doesNotMatch(result.stderr, /not running|Cannot iterate over null/);
    assert.doesNotMatch(result.commands, /deployment group|run-command invoke/);
  }
});

test('invalid or missing arguments fail before Azure calls', () => {
  for (const extra of [['--prefix', '../bad'], ['--vm-name'], ['--unknown'],
    ['--subscription-id', 'wrong'], ['--app-pool', "pool' | take 1"]]) {
    const result = run('discover.sh', extra);
    assert.notEqual(result.status, 0);
    assert.equal(result.commands, '');
  }
  const missing = run('discover.sh', [], '', '', []);
  assert.notEqual(missing.status, 0);
  assert.equal(missing.commands, '');
});

test('wrong OS, stopped VM, and Azure discovery failure stop explicitly', () => {
  for (const scenario of ['linux', 'stopped', 'azure-failure']) {
    const result = run('deploy-vm02-iis.sh', [], scenario);
    assert.notEqual(result.status, 0, scenario);
    assert.doesNotMatch(result.commands, /deployment group what-if|deployment group create/);
    assert.ok(result.stderr.trim());
  }
});

test('default deployment is preview only', () => {
  const result = run('deploy-vm02-iis.sh');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.commands, /deployment group what-if/);
  assert.doesNotMatch(result.commands, /deployment group create|run-command invoke/);
  assert.doesNotMatch(result.commands, /alertEnabled=false|eventSource=|eventId=/);
});

test('deployment passes native local template paths without rewriting Azure resource IDs', () => {
  const result = run('deploy-vm02-iis.sh', ['--apply'], '', 'DEPLOY\n');
  assert.equal(result.status, 0, result.stderr);
  const paths = [...result.commands.matchAll(/--template-file (.*?) --mode/g)].map(match => match[1]);
  assert.equal(paths.length, 2);
  for (const path of paths) {
    if (process.platform === 'win32') {
      assert.match(path, /^[A-Za-z]:\\/);
      assert.doesNotMatch(path, /^\/[a-z]\//);
    } else {
      assert.match(path, /^\//);
    }
  }
  assert.match(result.commands, new RegExp(`--url ${vmId}/providers/Microsoft.Insights/`));
});

test('apply requires exact confirmation and uses incremental deployment', () => {
  const rejected = run('deploy-vm02-iis.sh', ['--apply'], '', 'no\n');
  assert.notEqual(rejected.status, 0);
  assert.doesNotMatch(rejected.commands, /deployment group create/);
  const applied = run('deploy-vm02-iis.sh', ['--apply'], '', 'DEPLOY\n');
  assert.equal(applied.status, 0, applied.stderr);
  assert.match(applied.commands, /deployment group create.*--mode Incremental/);
  assert.doesNotMatch(applied.commands, /vm (create|delete)|group delete/);
});

test('collisions and changed association targets are rejected', () => {
  for (const scenario of ['collision', 'wrong-association']) {
    const result = run('deploy-vm02-iis.sh', [], scenario);
    assert.notEqual(result.status, 0, scenario);
    assert.doesNotMatch(result.commands, /deployment group what-if|deployment group create/);
  }
  const owned = run('deploy-vm02-iis.sh', [], 'owned');
  assert.equal(owned.status, 0, owned.stderr);
});

test('rerun of an enabled alert needs no event-ID gate', () => {
  const result = run('deploy-vm02-iis.sh', [], 'enabled');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.commands, /deployment group what-if/);
  assert.doesNotMatch(result.commands, /deployment group create/);
});

test('deployment checks the enabled alert configuration after apply', () => {
  const result = run('deploy-vm02-iis.sh', ['--apply'], '', 'DEPLOY\n');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /IIS alert enabled and VM02 query verified/);
  const disabled = run('deploy-vm02-iis.sh', ['--apply'], 'deployment-disabled', 'DEPLOY\n');
  assert.notEqual(disabled.status, 0);
  assert.match(disabled.stderr, /IIS alert configuration/);
});

test('validation requires owned resources and fresh Event ingestion', () => {
  const missingResources = run('validate-vm02-iis.sh');
  assert.notEqual(missingResources.status, 0);
  const validated = run('validate-vm02-iis.sh', [], 'owned');
  assert.equal(validated.status, 0, validated.stderr);
  assert.match(validated.stdout, /\[PASS\] IIS alert enabled/);
  const missing = run('validate-vm02-iis.sh', [], 'owned-no-telemetry');
  assert.notEqual(missing.status, 0);
  assert.match(missing.stderr, /No matching VM02 events/);
});

test('guest baseline failure is not reported as healthy', () => {
  const result = run('validate-vm02-iis.sh', ['--baseline'], 'bad-baseline');
  assert.notEqual(result.status, 0);
  assert.match(result.commands, /vm run-command invoke/);
  assert.doesNotMatch(result.stdout, /\[PASS\].*IIS|Validation checks passed/);
});

test('validator gives a readable health summary and verifies enabled alert configuration', () => {
  const result = run('validate-vm02-iis.sh', ['--baseline'], 'owned');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /\[PASS\] VM running, Monitor Agent healthy, CPU collection present/);
  assert.match(result.stdout, /\[PASS\] IIS pool Started, HTTP 200/);
  assert.match(result.stdout, /\[PASS\] Demo monitoring ownership and targets/);
  assert.match(result.stdout, /\[PASS\] Fresh VM02 events/);
  assert.match(result.stdout, /\[PASS\] IIS alert enabled/);
  assert.doesNotMatch(result.stdout, /PrimaryResult|Incident ready|All good/);
});

test('validation rejects the old disabled alert and directs redeployment', () => {
  const result = run('validate-vm02-iis.sh', [], 'disabled');
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /IIS alert configuration/);
  assert.doesNotMatch(result.stdout, /Validation checks passed/);
});

test('baseline validation checks VM01 guest health and scoped CPU telemetry as well as VM02', () => {
  const result = run('validate-vm02-iis.sh', ['--baseline'], 'owned');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.commands, /vm show.*--name vm01 /);
  assert.match(result.commands, /vm run-command invoke.*--name vm01 /);
  assert.match(result.commands, /vm run-command invoke.*--name vm02 /);
  assert.match(result.commands, /Computer =~ 'srecpu01'/);
  assert.match(result.commands, /_ResourceId =~ '.*virtualMachines\/vm01'/);
  assert.match(result.stdout, /\[PASS\] VM01 IIS pool Started, HTTP 200/);
  assert.match(result.stdout, /\[PASS\] VM01 fresh CPU telemetry below 85%/);
});

test('VM01 stopped, failed IIS, saturated CPU, or missing CPU samples cannot pass validation', () => {
  for (const scenario of ['vm01-stopped', 'vm01-bad-iis', 'vm01-high-cpu', 'vm01-no-cpu']) {
    const result = run('validate-vm02-iis.sh', ['--baseline'], scenario);
    assert.notEqual(result.status, 0, scenario);
    assert.doesNotMatch(result.stdout, /Validation checks passed/);
    assert.doesNotMatch(result.commands, /deployment group create|vm start|Start-WebAppPool/);
    if (scenario === 'vm01-high-cpu' || scenario === 'vm01-no-cpu') {
      assert.match(result.stderr, /VM01 CPU baseline failed/);
    }
  }
});

test('CPU validation accepts numeric JSON and reports missing, high, and malformed values distinctly', () => {
  const numeric = run('validate-vm02-iis.sh', [], 'vm01-numeric-cpu');
  assert.equal(numeric.status, 0, numeric.stderr);
  assert.match(numeric.stdout, /average 10%.*5 samples/);
  for (const [scenario, diagnostic] of [
    ['vm01-no-cpu', /no CPU samples in the last five minutes/],
    ['vm01-high-cpu', /average 85% is not below 85%/],
    ['vm01-invalid-cpu', /invalid CPU average/],
  ]) {
    const result = run('validate-vm02-iis.sh', [], scenario);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, diagnostic);
    assert.doesNotMatch(result.stdout, /Validation checks passed/);
  }
});

test('custom VM01 override is honored and identical VM targets are rejected', () => {
  const result = run('validate-vm02-iis.sh', ['--baseline', '--vm01-name', 'custom-first'], 'owned');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.commands, /vm run-command invoke.*--name custom-first /);
  const same = run('validate-vm02-iis.sh', ['--vm01-name', 'vm02']);
  assert.notEqual(same.status, 0);
  assert.equal(same.commands, '');
});

test('Azure deployment failure is propagated', () => {
  const result = run('deploy-vm02-iis.sh', ['--apply'], 'deployment-failure', 'DEPLOY\n');
  assert.notEqual(result.status, 0);
});

test('apply refuses an unhealthy IIS baseline before creating monitoring resources', () => {
  const result = run('deploy-vm02-iis.sh', ['--apply'], 'bad-baseline', 'DEPLOY\n');
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Guest baseline inspection failed/);
  assert.match(result.stderr, /Target pool is not started/);
  assert.doesNotMatch(result.commands, /deployment group create/);
});

test('Run Command transport success cannot hide guest stderr or a marker in stderr', () => {
  for (const scenario of ['baseline-stderr', 'baseline-marker-stderr']) {
    const result = run('deploy-vm02-iis.sh', ['--apply'], scenario, 'DEPLOY\n');
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Guest baseline inspection failed/);
    assert.doesNotMatch(result.commands, /deployment group create/);
  }
});

test('apply detects a changed CPU association after deployment', () => {
  const result = run('deploy-vm02-iis.sh', ['--apply'], 'cpu-changed-after-deploy', 'DEPLOY\n');
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /CPU DCR association changed/);
});

if (process.env.DEMO_ARM_TEMPLATE) {
  test('compiled ARM declares only three additive resources and scopes the alert', () => {
    const template = JSON.parse(readFileSync(resolve(process.env.DEMO_ARM_TEMPLATE), 'utf8'));
    assert.deepEqual(template.resources.map(r => r.type).sort(), [
      'Microsoft.Insights/dataCollectionRuleAssociations',
      'Microsoft.Insights/dataCollectionRules',
      'Microsoft.Insights/scheduledQueryRules',
    ]);
    const alert = template.resources.find(r => r.type.endsWith('/scheduledQueryRules'));
    assert.match(alert.properties.criteria.allOf[0].query, /Computer =~/);
    assert.match(alert.properties.criteria.allOf[0].query, /_ResourceId =~/);
    assert.match(alert.properties.criteria.allOf[0].query, /parameters\('computerName'\)/);
    assert.match(alert.properties.criteria.allOf[0].query, /Source has/);
    assert.match(alert.properties.criteria.allOf[0].query, /EventLog ==/);
    assert.match(alert.properties.criteria.allOf[0].query, /stopped/);
    assert.match(alert.properties.criteria.allOf[0].query, /terminated/);
    assert.doesNotMatch(alert.properties.criteria.allOf[0].query, /EventID ==/);
    assert.doesNotMatch(alert.properties.criteria.allOf[0].query, /\$\{/);
    assert.equal(alert.properties.criteria.allOf[0].timeAggregation, 'Total');
    assert.equal(alert.properties.criteria.allOf[0].metricMeasureColumn, 'FailureCount');
    assert.equal(alert.properties.enabled, true);
    const dcr = template.resources.find(r => r.type.endsWith('/dataCollectionRules'));
    assert.deepEqual(dcr.properties.dataSources.windowsEventLogs[0].xPathQueries, ['System!*']);
    const association = template.resources.find(r => r.type.endsWith('/dataCollectionRuleAssociations'));
    assert.match(association.scope, /parameters\('vmName'\)/);
  });
}
