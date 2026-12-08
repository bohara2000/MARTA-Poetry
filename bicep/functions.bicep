// Stream + poem jobs: Linux App Service plan (B2) and a custom-container
// Function app (functions/Dockerfile) with two timer triggers:
//   generate_daily_poems  07:00 / 15:00 / 23:00 UTC
//   regenerate_stream     00:00 / 08:00 / 16:00 UTC
// B2 because the soundscape render peaks near 1 GB on top of the host;
// on B1 runs were killed for running out of memory.

@description('The location where the resources will be deployed.')
param location string

@description('The name of the function app.')
param functionAppName string = 'marta-poetry-stream'

@description('The name of the App Service Plan for the function app.')
param appServicePlanName string = 'marta-poetry-stream-plan'

@description('Container registry holding the function image.')
param registryName string

@description('Image to run, as repository:tag. The deploy workflow sets a commit-SHA tag; `latest` follows the newest build.')
param functionImage string = 'marta-poetry-functions:latest'

@description('Key Vault holding the secrets referenced by app settings.')
param keyVaultName string

@description('Storage account used by the Functions host and for the radio stream.')
param storageAccountName string

@description('Application Insights connection string.')
param appInsightsConnectionString string

@description('Cosmos DB account endpoint.')
param cosmosDbEndpoint string

@description('Cosmos DB database name.')
param cosmosDbDatabaseName string

@description('Base URL of the backend API, called by generate_daily_poems.')
param backendBaseUrl string

@description('Name (GUID) of the AcrPull role assignment; empty generates one.')
param acrPullRoleAssignmentName string = ''

@description('Principal ID of the GitHub Actions deploy identity; empty to skip its role assignment.')
param githubDeployPrincipalId string = ''

@description('Name (GUID) of the GitHub deploy role assignment; empty generates one.')
param githubDeployRoleAssignmentName string = ''

var kvRef = '@Microsoft.KeyVault(SecretUri=https://${keyVaultName}${environment().suffixes.keyvaultDns}/secrets'
var acrPullRoleId = '7f951dda-4ed3-4680-a7ca-43fe172d538d'
var websiteContributorRoleId = 'de139f84-1756-47ae-9be6-808fbbe84772'

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: registryName
}

var storageConnectionString = 'DefaultEndpointsProtocol=https;AccountName=${storage.name};AccountKey=${storage.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  kind: 'linux'
  properties: {
    reserved: true
  }
  sku: {
    tier: 'Basic'
    name: 'B2'
  }
}

resource functionApp 'Microsoft.Web/sites@2023-12-01' = {
  name: functionAppName
  location: location
  kind: 'functionapp,linux,container'
  identity: {
    // Pulls the image (AcrPull) and resolves the Key Vault references below.
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: false
    clientAffinityEnabled: false
    siteConfig: {
      linuxFxVersion: 'DOCKER|${registry.properties.loginServer}/${functionImage}'
      acrUseManagedIdentityCreds: true
      alwaysOn: true
      http20Enabled: false
      ftpsState: 'FtpsOnly'
      minTlsVersion: '1.2'
    }
  }
}

resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: empty(acrPullRoleAssignmentName) ? guid(registry.id, functionApp.id, acrPullRoleId) : acrPullRoleAssignmentName
  scope: registry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPullRoleId)
    principalId: functionApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

module functionAppSettings './appsettings.bicep' = {
  name: '${functionAppName}-appsettings'
  params: {
    siteName: functionApp.name
    currentAppSettings: list('${functionApp.id}/config/appsettings', '2023-12-01').properties
    appSettings: {
      // Functions host
      FUNCTIONS_EXTENSION_VERSION: '~4'
      AzureWebJobsStorage: storageConnectionString
      APPLICATIONINSIGHTS_CONNECTION_STRING: appInsightsConnectionString
      WEBSITES_ENABLE_APP_SERVICE_STORAGE: 'false'
      DOCKER_REGISTRY_SERVER_URL: 'https://${registry.properties.loginServer}'

      // Stream generation
      STORAGE_CONNECTION_STRING: storageConnectionString
      STORAGE_ACCOUNT_NAME: '${kvRef}/StorageAccountName/)'
      STORAGE_ACCOUNT_KEY: '${kvRef}/StorageAccountKey/)'
      COSMOS_ENDPOINT: cosmosDbEndpoint
      COSMOS_KEY: '${kvRef}/CosmosDbKey/)'
      COSMOS_DATABASE: cosmosDbDatabaseName
      COSMOS_CONTAINER_POEMS: 'poems'
      OPENAI_API_KEY: '${kvRef}/OpenAiApiKey/)'
      STREAM_DURATION_MIN: '10'

      // Poem generation (calls the backend API)
      BACKEND_BASE_URL: backendBaseUrl
      POEM_STORY_INFLUENCE: '0.7'
    }
  }
}

// Lets the GitHub Actions identity switch the image and read the host key.
resource githubDeployRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(githubDeployPrincipalId)) {
  name: empty(githubDeployRoleAssignmentName) ? guid(functionApp.id, githubDeployPrincipalId, websiteContributorRoleId) : githubDeployRoleAssignmentName
  scope: functionApp
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', websiteContributorRoleId)
    principalId: githubDeployPrincipalId
    principalType: 'ServicePrincipal'
  }
}

output functionAppName string = functionApp.name
output principalId string = functionApp.identity.principalId
