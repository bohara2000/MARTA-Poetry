// Azure AI Services (Azure OpenAI) account, its default Foundry project, and
// the model deployments the backend uses:
//   gpt-5.4-mini  poem generation (Key Vault: AzureOpenAiDeploymentName)
//   gpt-4o        poem titles (AZURE_OPENAI_DEPLOYMENT_NAME_TITLES); retires 2027-04-14
// The retired o4-mini / o4-mini-2 deployments still exist in the account but
// are disabled and deliberately left out of this template.

@description('The location where the resources will be deployed. OpenAI is available in specific regions.')
param location string = 'eastus'

@description('The name of the AI Services account.')
param openAiName string = 'marta-openai'

@description('Custom subdomain for the account endpoint (https://<name>.openai.azure.com).')
param customSubDomainName string = 'transitpoems'

@description('Name of the default Foundry project.')
param projectName string = 'transit-poems'

@description('Object ID of the user granted Foundry User on the account; empty to skip.')
param foundryUserObjectId string = ''

@description('Name (GUID) of the Foundry User role assignment; empty generates one.')
param foundryUserRoleAssignmentName string = ''

@description('Model deployments.')
param deployments array = [
  {
    name: 'gpt-5.4-mini'
    model: 'gpt-5.4-mini'
    version: '2026-03-17'
    sku: 'GlobalStandard'
    capacity: 50
  }
  {
    name: 'gpt-4o'
    model: 'gpt-4o'
    version: '2024-11-20'
    sku: 'GlobalStandard'
    capacity: 50
  }
]

var foundryUserRoleId = '53ca6127-db72-4b80-b1b0-d745d6d5456d'

resource openAi 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: openAiName
  location: location
  kind: 'AIServices'
  identity: {
    type: 'SystemAssigned'
  }
  sku: {
    name: 'S0'
  }
  properties: {
    customSubDomainName: customSubDomainName
    publicNetworkAccess: 'Enabled'
    allowProjectManagement: true
    defaultProject: projectName
    // Microsoft-managed keys. Leaving this out makes ARM default to
    // customer-managed keys (Microsoft.KeyVault).
    encryption: {
      keySource: 'Microsoft.CognitiveServices'
    }
  }
}

resource project 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  parent: openAi
  name: projectName
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: projectName
    description: 'Default Project Created '
  }
}

// One at a time: the account rejects concurrent deployment changes.
@batchSize(1)
resource modelDeployments 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = [for d in deployments: {
  parent: openAi
  name: d.name
  sku: {
    name: d.sku
    capacity: d.capacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: d.model
      version: d.version
    }
    versionUpgradeOption: 'OnceNewDefaultVersionAvailable'
  }
}]

resource foundryUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(foundryUserObjectId)) {
  name: empty(foundryUserRoleAssignmentName) ? guid(openAi.id, foundryUserObjectId, foundryUserRoleId) : foundryUserRoleAssignmentName
  scope: openAi
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', foundryUserRoleId)
    principalId: foundryUserObjectId
    principalType: 'User'
  }
}

output openAiName string = openAi.name
output endpoint string = openAi.properties.endpoint
