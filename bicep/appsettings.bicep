// Merges app settings into a site's existing settings instead of replacing them.
//
// A Microsoft.Web/sites/config 'appsettings' resource REPLACES every setting on
// the site, which would drop settings the platform adds itself (for example
// MACHINEKEY_DecryptionKey on Function apps, which encrypts the function keys).
// Callers pass the site's current settings (read with list()) and the settings
// this template manages; the template's values win on conflicts. Settings
// removed from the template are therefore left in place, not deleted.

@description('Name of the existing site (web app or function app).')
param siteName string

@description('The site\'s current app settings, from list(\'<siteId>/config/appsettings\', ...).properties.')
@secure()
param currentAppSettings object

@description('App settings managed by the template.')
@secure()
param appSettings object

resource site 'Microsoft.Web/sites@2023-12-01' existing = {
  name: siteName
}

resource siteAppSettings 'Microsoft.Web/sites/config@2023-12-01' = {
  parent: site
  name: 'appsettings'
  properties: union(currentAppSettings, appSettings)
}
