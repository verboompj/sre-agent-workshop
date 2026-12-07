targetScope = 'resourceGroup'

param vmName string
param workspaceName string
param location string
param computerName string

@minLength(1)
@maxLength(40)
param prefix string = 'sredemo-vm02-iis'

param appPoolName string = 'DefaultAppPool'
param alertEnabled bool = false
param eventSource string = ''

@minValue(0)
@maxValue(65535)
param eventId int = 0

resource vm 'Microsoft.Compute/virtualMachines@2023-09-01' existing = {
  name: vmName
}

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

var tags = {
  demo: prefix
  environment: 'demo'
  targetVm: vm.id
  targetWorkspace: workspace.id
  appPool: appPoolName
}

resource events 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: '${prefix}-events'
  location: location
  tags: tags
  kind: 'Windows'
  properties: {
    dataSources: {
      windowsEventLogs: [
        {
          name: 'iisEvents'
          streams: [
            'Microsoft-Event'
          ]
          xPathQueries: [
            'System!*'
            'Application!*'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          name: 'existingWorkspace'
          workspaceResourceId: workspace.id
        }
      ]
    }
    dataFlows: [
      {
        streams: [
          'Microsoft-Event'
        ]
        destinations: [
          'existingWorkspace'
        ]
      }
    ]
  }
}

resource association 'Microsoft.Insights/dataCollectionRuleAssociations@2022-06-01' = {
  name: '${prefix}-events'
  scope: vm
  properties: {
    description: '${prefix}: VM02 IIS event collection'
    dataCollectionRuleId: events.id
  }
}

resource alert 'Microsoft.Insights/scheduledQueryRules@2023-12-01' = {
  name: '${prefix}-alert'
  location: location
  tags: tags
  properties: {
    displayName: 'Demo VM02 IIS pool failure'
    description: 'Disabled until a matching VM02 pool-stop event is proven. No remediation actions.'
    enabled: alertEnabled
    skipQueryValidation: !alertEnabled
    severity: 2
    evaluationFrequency: 'PT5M'
    windowSize: 'PT5M'
    scopes: [
      workspace.id
    ]
    criteria: {
      allOf: [
        {
          query: format('''
            Event
            | where Computer =~ '{0}' and _ResourceId =~ '{1}'
            | where Source =~ '{2}' and EventID == {3}
            | where RenderedDescription contains '{4}'
            | where RenderedDescription has "stopped" or RenderedDescription has "terminated"
            | summarize FailureCount=count()
          ''', computerName, vm.id, eventSource, eventId, appPoolName)
          metricMeasureColumn: 'FailureCount'
          timeAggregation: 'Total'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: true
  }
}

output vmId string = vm.id
output workspaceId string = workspace.id
output eventDcrId string = events.id
output associationId string = association.id
output alertId string = alert.id
output alertEnabled bool = alertEnabled
