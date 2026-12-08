// Storage account for poem audio, radio streams, and the Function host's state.

@description('The location where the resources will be deployed.')
param location string

@description('The prefix for the Storage Account name.')
param storageAccountPrefix string = 'martastorage'

@description('Blob container for per-poem TTS audio (served by the backend).')
param audioBlobContainerName string = 'audio'

@description('Blob container for the radio stream (current.mp3, current.json, archive/).')
param streamsBlobContainerName string = 'streams'

var uniqueStorageAccountName = take(toLower('${storageAccountPrefix}${uniqueString(resourceGroup().id)}'), 24)

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: uniqueStorageAccountName
  location: location
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 7
    }
  }
}

resource audioContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: audioBlobContainerName
  properties: {
    publicAccess: 'None'
  }
}

resource streamsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: streamsBlobContainerName
  properties: {
    publicAccess: 'None'
  }
}

// The azure-webjobs-hosts / azure-webjobs-secrets containers are created by
// the Functions host itself and are not managed here.

@description('Output the storage account name.')
output storageAccountName string = storage.name

@description('Output the storage account primary endpoint.')
output blobEndpoint string = storage.properties.primaryEndpoints.blob

@description('Output the audio container name.')
output audioContainerName string = audioContainer.name

@description('Output the streams container name.')
output streamsContainerName string = streamsContainer.name

@description('Output the storage account resource ID for Key Vault to reference.')
output storageAccountResourceId string = storage.id
