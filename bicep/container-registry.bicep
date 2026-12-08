// Container registry for the stream Function's image (functions/Dockerfile).
// Images are built by .github/workflows/deploy-stream-function.yml with
// `az acr build`, tagged with the commit SHA and `latest`.

@description('The location where the resources will be deployed.')
param location string

@description('The name of the container registry.')
param registryName string = 'martapoetryacr'

@description('Principal ID of the GitHub Actions deploy identity; empty to skip its role assignment.')
param githubDeployPrincipalId string = ''

@description('Name (GUID) of the GitHub deploy role assignment; empty generates one.')
param githubDeployRoleAssignmentName string = ''

// `az acr build` needs more than AcrPush (it schedules an ACR Task run).
var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: registryName
  location: location
  sku: {
    name: 'Basic'
  }
  properties: {
    // Pulls use the Function app's managed identity (AcrPull), not admin creds.
    adminUserEnabled: false
    publicNetworkAccess: 'Enabled'
  }
}

resource githubDeployRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(githubDeployPrincipalId)) {
  name: empty(githubDeployRoleAssignmentName) ? guid(registry.id, githubDeployPrincipalId, contributorRoleId) : githubDeployRoleAssignmentName
  scope: registry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', contributorRoleId)
    principalId: githubDeployPrincipalId
    principalType: 'ServicePrincipal'
  }
}

output registryName string = registry.name
output registryId string = registry.id
output loginServer string = registry.properties.loginServer
