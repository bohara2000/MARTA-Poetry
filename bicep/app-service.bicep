// Backend: Linux App Service plan (B1) and the FastAPI web app.
// Code is deployed by .github/workflows/deploy-backend.yml (zip deploy;
// App Service builds the dependencies with Oryx).

@description('The location where the resources will be deployed.')
param location string

@description('The name of the App Service Plan.')
param appServicePlanName string = 'marta-poetry-plan-linux'

@description('The name of the App Service.')
param appServiceName string = 'marta-poetry-app'

@description('Key Vault holding the secrets referenced by app settings.')
param keyVaultName string

@description('Storage account for audio and the radio stream.')
param storageAccountName string

@description('Cosmos DB account endpoint.')
param cosmosDbEndpoint string

@description('Cosmos DB database name.')
param cosmosDbDatabaseName string

@description('Origins allowed to call the API (comma-separated).')
param corsOrigins string

@description('Principal ID of the GitHub Actions deploy identity; empty to skip its role assignment.')
param githubDeployPrincipalId string = ''

@description('Name (GUID) of the GitHub deploy role assignment; empty generates one.')
param githubDeployRoleAssignmentName string = ''

var kvRef = '@Microsoft.KeyVault(SecretUri=https://${keyVaultName}${environment().suffixes.keyvaultDns}/secrets'
var websiteContributorRoleId = 'de139f84-1756-47ae-9be6-808fbbe84772'

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  kind: 'linux'
  properties: {
    reserved: true
  }
  sku: {
    tier: 'Basic'
    name: 'B1'
  }
}

resource appService 'Microsoft.Web/sites@2023-12-01' = {
  name: appServiceName
  location: location
  kind: 'app,linux'
  identity: {
    // Used to resolve the Key Vault references below.
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: false
    clientAffinityEnabled: true
    siteConfig: {
      linuxFxVersion: 'PYTHON|3.11'
      appCommandLine: 'gunicorn --bind=0.0.0.0:8000 -w 2 -k uvicorn.workers.UvicornWorker --timeout 120 app:app'
      alwaysOn: true
      http20Enabled: true
      ftpsState: 'FtpsOnly'
      minTlsVersion: '1.2'
    }
  }
}

resource appServiceLogs 'Microsoft.Web/sites/config@2023-12-01' = {
  parent: appService
  name: 'logs'
  properties: {
    applicationLogs: {
      fileSystem: {
        level: 'Information'
      }
    }
    httpLogs: {
      fileSystem: {
        enabled: true
        retentionInDays: 3
        retentionInMb: 100
      }
    }
  }
}

module appServiceSettings './appsettings.bicep' = {
  name: '${appServiceName}-appsettings'
  params: {
    siteName: appService.name
    currentAppSettings: list('${appService.id}/config/appsettings', '2023-12-01').properties
    appSettings: {
      // Build / runtime
      SCM_DO_BUILD_DURING_DEPLOYMENT: 'true'
      ENABLE_ORYX_BUILD: 'true'
      WEBSITES_PORT: '8000'
      WEBSITES_CONTAINER_START_TIME_LIMIT: '600'
      WEBSITE_HTTPLOGGING_RETENTION_DAYS: '3'
      CORS_ORIGINS: corsOrigins
      POETRY_MODE: 'development'
      DEFAULT_STORY_INFLUENCE: '0.7'

      // Cosmos DB (poems, graph, routes, personalities)
      COSMOS_ENDPOINT: cosmosDbEndpoint
      COSMOS_KEY: '${kvRef}/CosmosDbKey/)'
      COSMOS_DATABASE: cosmosDbDatabaseName
      COSMOS_CONTAINER: 'poems'
      COSMOS_CONTAINER_POEMS: 'poems'
      COSMOS_CONTAINER_ROUTES: 'routes'
      COSMOS_CONTAINER_PERSONALITIES: 'personalities'
      COSMOS_CONTAINER_GRAPH: 'graph'

      // Blob storage (audio + radio stream)
      STORAGE_CONNECTION_STRING: 'DefaultEndpointsProtocol=https;AccountName=${storage.name};AccountKey=${storage.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
      STORAGE_ACCOUNT_NAME: '${kvRef}/StorageAccountName/)'
      STORAGE_ACCOUNT_KEY: '${kvRef}/StorageAccountKey/)'
      AUDIO_CONTAINER_NAME: 'audio'

      // Azure OpenAI (poems + titles) and OpenAI (TTS). Secret values are
      // set in Key Vault by hand: see README in this folder.
      AZURE_OPENAI_ENDPOINT: '${kvRef}/AzureOpenAiEndpoint/)'
      AZURE_OPENAI_API_KEY: '${kvRef}/AzureOpenAiApiKey/)'
      AZURE_OPENAI_DEPLOYMENT_NAME: '${kvRef}/AzureOpenAiDeploymentName/)'
      AZURE_OPENAI_API_VERSION: '${kvRef}/AzureOpenAiApiVersion/)'
      AZURE_OPENAI_DEPLOYMENT_NAME_TITLES: 'gpt-4o'
      AZURE_OPENAI_API_VERSION_TITLES: '2024-12-01-preview'
      OPENAI_API_KEY: '${kvRef}/OpenAiApiKey/)'

      // Live context
      DEFAULT_LATITUDE: '33.7490'
      DEFAULT_LONGITUDE: '-84.3880'
      NWS_ENABLED: 'true'
      NWS_WEATHER_TTL_SECONDS: '300'
      GTFS_RT_ENABLED: 'true'
      GTFS_RT_VEHICLE_POSITIONS_URL: 'https://gtfs-rt.itsmarta.com/TMGTFSRealTimeWebService/vehicle/vehiclepositions.pb'
      RAIL_RT_ENABLED: 'true'
      RAIL_RT_URL: 'https://developerservices.itsmarta.com:18096/itsmarta/railrealtimearrivals/developerservices/traindata'
      MAPBOX_ENABLED: 'true'
      MAPBOX_ACCESS_TOKEN: '${kvRef}/MapboxAccessToken/)'
      MAPBOX_GEOCODE_BASE_URL: 'https://api.mapbox.com/geocoding/v5/mapbox.places'
      MAPBOX_GEOCODE_LIMIT: '5'
      MAPBOX_TRAFFIC_ENABLED: 'true'
      MAPBOX_DIRECTIONS_BASE_URL: 'https://api.mapbox.com/directions/v5/mapbox'
      MAPBOX_TRAFFIC_TTL_SECONDS: '120'
      SOLAR_EVENTS_ENABLED: 'true'
      SOLAR_EVENTS_TTL_SECONDS: '3600'
      HISTORY_CONTEXT_ENABLED: 'true'
      HISTORY_CONTEXT_MAX_ITEMS: '3'
      HISTORY_CONTEXT_LOCATION_HINT: 'Atlanta, GA'
      WIKIPEDIA_SUMMARY_BASE_URL: 'https://en.wikipedia.org/api/rest_v1/page/summary'
      WIKIDATA_SEARCH_URL: 'https://www.wikidata.org/w/api.php'
    }
  }
}

// Lets the GitHub Actions identity zip-deploy this app.
resource githubDeployRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(githubDeployPrincipalId)) {
  name: empty(githubDeployRoleAssignmentName) ? guid(appService.id, githubDeployPrincipalId, websiteContributorRoleId) : githubDeployRoleAssignmentName
  scope: appService
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', websiteContributorRoleId)
    principalId: githubDeployPrincipalId
    principalType: 'ServicePrincipal'
  }
}

output appServiceName string = appService.name
output appServiceId string = appService.id
output appServiceUrl string = 'https://${appService.properties.defaultHostName}'
output principalId string = appService.identity.principalId
