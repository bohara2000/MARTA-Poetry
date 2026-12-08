// Frontend: Static Web App (Free). Built and uploaded by
// .github/workflows/deploy-frontend.yml with the deployment token, so no
// build settings live here. Routing and Microsoft (AAD) sign-in are
// configured in frontend/staticwebapp.config.json.

@description('Static Web Apps are only offered in some regions (not eastus).')
param location string = 'eastus2'

param appName string = 'marta-poetry-frontend'

@description('GitHub repository the app is linked to.')
param repositoryUrl string = 'https://github.com/bohara2000/MARTA-Poetry'

param repositoryBranch string = 'main'

@description('GitHub token; only needed when first linking the repository.')
@secure()
param repositoryToken string = ''

resource staticWebApp 'Microsoft.Web/staticSites@2023-12-01' = {
  name: appName
  location: location
  sku: {
    name: 'Free'
    tier: 'Free'
  }
  properties: {
    repositoryUrl: repositoryUrl
    branch: repositoryBranch
    repositoryToken: empty(repositoryToken) ? null : repositoryToken
    provider: 'GitHub'
    stagingEnvironmentPolicy: 'Enabled'
    allowConfigFileUpdates: true
  }
}

output staticWebAppUrl string = staticWebApp.properties.defaultHostname
output staticWebAppId string = staticWebApp.id
