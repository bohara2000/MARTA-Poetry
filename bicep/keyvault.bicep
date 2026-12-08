// Key Vault for the app's secrets. Uses access policies (not Azure RBAC).
//
// Secrets derived from other resources in this template are written here.
// Secrets that come from outside Azure, or from accounts this template only
// references, are set by hand and are NOT managed by this file:
//   AzureOpenAiApiKey, AzureOpenAiEndpoint, AzureOpenAiApiVersion,
//   AzureOpenAiDeploymentName (currently gpt-5.4-mini), OpenAiApiKey,
//   MapboxAccessToken, RailRtApiKey
//
// NOTE: the vault's accessPolicies list is replaced on every deployment, so
// every identity that needs access must be listed here.

@description('The location where the resources will be deployed.')
param location string

@description('The name of the Key Vault.')
param keyVaultName string

@description('Object ID of the user or group that administers the vault\'s secrets.')
param adminObjectId string

@description('Principal IDs that may read secrets (get + list): the web app.')
param secretListReaderPrincipalIds array = []

@description('Principal IDs that may read secrets (get only): the Function app.')
param secretGetReaderPrincipalIds array = []

@description('Cosmos DB account name.')
param cosmosDbAccountName string

@description('Cosmos DB endpoint.')
param cosmosDbEndpoint string

@description('Storage Account name.')
param storageAccountName string

resource cosmosDbAccount 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' existing = {
  name: cosmosDbAccountName
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

var adminPolicy = {
  tenantId: subscription().tenantId
  objectId: adminObjectId
  permissions: {
    keys: ['get', 'list']
    secrets: ['get', 'list', 'set', 'delete']
    certificates: ['get', 'list']
  }
}

var listReaderPolicies = [for id in secretListReaderPrincipalIds: {
  tenantId: subscription().tenantId
  objectId: id
  permissions: {
    secrets: ['list', 'get']
  }
}]

var getReaderPolicies = [for id in secretGetReaderPrincipalIds: {
  tenantId: subscription().tenantId
  objectId: id
  permissions: {
    secrets: ['get']
  }
}]

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  properties: {
    enabledForDeployment: true
    enabledForTemplateDeployment: true
    enabledForDiskEncryption: false
    enableRbacAuthorization: false
    enableSoftDelete: true
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    accessPolicies: concat([adminPolicy], listReaderPolicies, getReaderPolicies)
  }
}

resource cosmosDbConnectionStringSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'CosmosDbConnectionString'
  properties: {
    value: 'AccountEndpoint=${cosmosDbEndpoint};AccountKey=${cosmosDbAccount.listKeys().primaryMasterKey};'
  }
}

resource cosmosDbEndpointSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'CosmosDbEndpoint'
  properties: {
    value: cosmosDbEndpoint
  }
}

resource cosmosDbKeySecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'CosmosDbKey'
  properties: {
    value: cosmosDbAccount.listKeys().primaryMasterKey
  }
}

resource storageAccountConnectionStringSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'StorageAccountConnectionString'
  properties: {
    value: 'DefaultEndpointsProtocol=https;AccountName=${storageAccountName};AccountKey=${storageAccount.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
  }
}

resource storageAccountNameSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'StorageAccountName'
  properties: {
    value: storageAccountName
  }
}

resource storageAccountKeySecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'StorageAccountKey'
  properties: {
    value: storageAccount.listKeys().keys[0].value
  }
}

@description('Output the Key Vault name.')
output keyVaultName string = keyVault.name

@description('Output the Key Vault URI.')
output keyVaultUri string = keyVault.properties.vaultUri
