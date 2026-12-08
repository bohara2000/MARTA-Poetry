// MARTA Poetry infrastructure (resource group MartaPoetryRG).
//
//   Frontend   Static Web App marta-poetry-frontend (Free, eastus2)
//   Backend    App Service marta-poetry-app on marta-poetry-plan-linux (B1)
//   Jobs       Function app marta-poetry-stream (custom container) on
//              marta-poetry-stream-plan (B2), image from martapoetryacr
//   Data       Cosmos DB martadb, Storage (audio + streams), Key Vault
//   AI         Azure AI Services marta-openai (gpt-5.4-mini, gpt-4o)
//   Telemetry  Application Insights marta-poetry-stream
//
// Deploy (see README.md in this folder):
//   export MARTA_ADMIN_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv)
//   az deployment group what-if -g MartaPoetryRG -p bicep/main.bicepparam

targetScope = 'resourceGroup'

@description('Location for everything except the Static Web App.')
param location string = 'eastus'

@description('Location for the Static Web App (not offered in eastus).')
param staticWebAppLocation string = 'eastus2'

@description('Object ID of the user who administers Key Vault secrets and uses the Foundry project.')
param adminObjectId string

@description('Principal (service principal object) ID of the GitHub Actions deploy identity, marta-poetry-github-deploy. Empty skips its role assignments.')
param githubDeployPrincipalId string = ''

@description('Resource ID of the Log Analytics workspace behind Application Insights.')
param logAnalyticsWorkspaceId string

@description('Function image as repository:tag in the registry.')
param functionImage string = 'marta-poetry-functions:latest'

@description('''Names (GUIDs) of existing role assignments, so redeploying matches them instead of
failing with RoleAssignmentExists. Keys: acrPull, githubWebApp, githubFunction, githubRegistry,
foundryUser. Missing keys get a generated GUID (fine for a new environment).''')
param roleAssignmentNames object = {}

@description('GitHub token; only needed when first linking the Static Web App to the repository.')
@secure()
param githubToken string = ''

var keyVaultName = take(toLower('martakeyvault-${uniqueString(resourceGroup().id)}'), 24)
var backendUrl = 'https://marta-poetry-app.azurewebsites.net'
var frontendUrl = 'https://${staticWebApp.outputs.staticWebAppUrl}'

module storage './storage.bicep' = {
  name: 'deployStorage'
  params: {
    location: location
  }
}

module cosmosDB './cosmosdb.bicep' = {
  name: 'deployCosmosDB'
  params: {
    location: location
  }
}

module openAi './openai-service.bicep' = {
  name: 'deployOpenAI'
  params: {
    location: location
    foundryUserObjectId: adminObjectId
    foundryUserRoleAssignmentName: roleAssignmentNames.?foundryUser ?? ''
  }
}

module registry './container-registry.bicep' = {
  name: 'deployContainerRegistry'
  params: {
    location: location
    githubDeployPrincipalId: githubDeployPrincipalId
    githubDeployRoleAssignmentName: roleAssignmentNames.?githubRegistry ?? ''
  }
}

module monitoring './monitoring.bicep' = {
  name: 'deployMonitoring'
  params: {
    location: location
    logAnalyticsWorkspaceId: logAnalyticsWorkspaceId
  }
}

module staticWebApp './static-web-app.bicep' = {
  name: 'deployStaticWebApp'
  params: {
    location: staticWebAppLocation
    repositoryToken: githubToken
  }
}

module appService './app-service.bicep' = {
  name: 'deployAppService'
  params: {
    location: location
    keyVaultName: keyVaultName
    storageAccountName: storage.outputs.storageAccountName
    cosmosDbEndpoint: cosmosDB.outputs.cosmosDbEndpoint
    cosmosDbDatabaseName: cosmosDB.outputs.databaseName
    corsOrigins: 'http://localhost:5173,${frontendUrl}'
    githubDeployPrincipalId: githubDeployPrincipalId
    githubDeployRoleAssignmentName: roleAssignmentNames.?githubWebApp ?? ''
  }
}

module functions './functions.bicep' = {
  name: 'deployFunctions'
  params: {
    location: location
    registryName: registry.outputs.registryName
    functionImage: functionImage
    keyVaultName: keyVaultName
    storageAccountName: storage.outputs.storageAccountName
    appInsightsConnectionString: monitoring.outputs.connectionString
    cosmosDbEndpoint: cosmosDB.outputs.cosmosDbEndpoint
    cosmosDbDatabaseName: cosmosDB.outputs.databaseName
    backendBaseUrl: backendUrl
    acrPullRoleAssignmentName: roleAssignmentNames.?acrPull ?? ''
    githubDeployPrincipalId: githubDeployPrincipalId
    githubDeployRoleAssignmentName: roleAssignmentNames.?githubFunction ?? ''
  }
}

module keyVault './keyvault.bicep' = {
  name: 'deployKeyVault'
  params: {
    location: location
    keyVaultName: keyVaultName
    adminObjectId: adminObjectId
    secretListReaderPrincipalIds: [appService.outputs.principalId]
    secretGetReaderPrincipalIds: [functions.outputs.principalId]
    cosmosDbAccountName: cosmosDB.outputs.cosmosDbAccountName
    cosmosDbEndpoint: cosmosDB.outputs.cosmosDbEndpoint
    storageAccountName: storage.outputs.storageAccountName
  }
}

output storageAccountName string = storage.outputs.storageAccountName
output keyVaultName string = keyVault.outputs.keyVaultName
output appServiceUrl string = appService.outputs.appServiceUrl
output staticWebAppUrl string = frontendUrl
output radioUrl string = '${frontendUrl}/radio'
