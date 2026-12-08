// Application Insights for the stream Function app (workspace-based).

@description('The location where the resources will be deployed.')
param location string

@description('The name of the Application Insights component.')
param appInsightsName string = 'marta-poetry-stream'

@description('Resource ID of the Log Analytics workspace that stores the telemetry.')
param logAnalyticsWorkspaceId string

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalyticsWorkspaceId
    IngestionMode: 'LogAnalytics'
    RetentionInDays: 90
  }
}

// The "Failure Anomalies" smart detector alert rule is created automatically
// by Azure alongside the component and is not managed here.

output appInsightsName string = appInsights.name
output connectionString string = appInsights.properties.ConnectionString
