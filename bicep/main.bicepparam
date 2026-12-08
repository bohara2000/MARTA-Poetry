// Parameters for the existing MartaPoetryRG environment.
// adminObjectId is read from the environment so no personal object ID is
// committed here:  export MARTA_ADMIN_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv)
using './main.bicep'

param adminObjectId = readEnvironmentVariable('MARTA_ADMIN_OBJECT_ID')

param location = 'eastus'
param staticWebAppLocation = 'eastus2'

// Service principal of the app registration marta-poetry-github-deploy
// (federated credential: repo:bohara2000/MARTA-Poetry:ref:refs/heads/main).
param githubDeployPrincipalId = '4b8334b5-916d-4ec1-bc8f-08351e4e6518'

param logAnalyticsWorkspaceId = '/subscriptions/5cb23030-9dce-4497-a22a-721e7c0d76a6/resourceGroups/DefaultResourceGroup-EUS/providers/Microsoft.OperationalInsights/workspaces/DefaultWorkspace-5cb23030-9dce-4497-a22a-721e7c0d76a6-EUS'

// Existing role assignment names, so a redeploy updates them in place.
param roleAssignmentNames = {
  acrPull: '173eded8-18ee-4407-b3e2-e6cf9b4c3810'
  githubWebApp: 'dba76b3f-5be8-4ece-84f9-b6c86d8a373d'
  githubFunction: '66508d37-300e-49bd-850f-f2437872b734'
  githubRegistry: 'dfd52906-dbaf-4e2a-9da1-17a9176dcc5c'
  foundryUser: 'c0d14c5a-87f8-440a-877a-e27c8490eaa5'
}
