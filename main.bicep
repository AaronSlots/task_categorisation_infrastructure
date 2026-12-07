targetScope = 'resourceGroup'

@description('Environment to deploy. Use a separate resource group for each environment.')
@allowed([
  'test'
  'prod'
])
param environment string

@description('Location for the Function App, SQL server, and supporting resources.')
param location string = resourceGroup().location

@description('Location supported by Azure Static Web Apps. Defaults to the other resources\' location.')
param staticWebAppLocation string = location

@description('Three-digit resource name suffix, for example 001.')
@minLength(3)
@maxLength(3)
param suffix string

@description('Object ID of the Microsoft Entra SQL administrator.')
param sqlAdminObjectId string

@description('Login or display name of the Microsoft Entra SQL administrator.')
param sqlAdminLogin string

@description('Type of the Microsoft Entra SQL administrator.')
@allowed([
  'User'
  'Group'
  'Application'
])
param sqlAdminPrincipalType string = 'User'

@description('Extra single-page-application redirect URIs, by default the local web client and local Swagger UI.')
param additionalSpaRedirectUris array = [
  'http://localhost:5209/authentication/login-callback'
  'https://localhost:7199/authentication/login-callback'
  'http://localhost:7071/api/oauth2-redirect.html'
]

@description('Redirect URIs for the MAUI app. For Android also add msal<clientId>://auth after the first deployment.')
param publicClientRedirectUris array = [
  'http://localhost'
]

@description('Additional origins allowed to call the Function App from a browser.')
param additionalCorsAllowedOrigins array = []

@description('Extra Function App settings, used by extended deployments that build on this template.')
param extraAppSettings object = {}

@description('Allow work or school accounts from any Microsoft Entra tenant (also set ENTRA_MULTITENANT=true through extraAppSettings).')
param multiTenant bool = false

@description('Application ID URI of the API. Required for multi-tenant deployments (verified domain); defaults to api://<tenantId>/taskcat-<prefix>.')
param apiIdentifierUri string = ''

@description('App roles on the API registration that tenants can assign to users.')
param apiAppRoles array = []

module suffixValidation './modules/suffix-validation.bicep' = {
  name: 'suffix-validation'
  params: {
    first: substring(suffix, 0, 1)
    second: substring(suffix, 1, 1)
    third: substring(suffix, 2, 1)
  }
}

var validatedSuffix = suffixValidation.outputs.suffix
var prefix = 'taskcat-${environment}-${validatedSuffix}'

module network './modules/network.bicep' = {
  name: 'network'
  params: {
    prefix: prefix
    location: location
  }
}

module identity './modules/identity.bicep' = {
  name: 'identity'
  params: {
    prefix: prefix
    location: location
  }
}

module storage './modules/storage.bicep' = {
  name: 'storage'
  params: {
    name: 'sttaskcat${environment}${validatedSuffix}'
    location: location
    identityId: identity.outputs.id
    identityPrincipalId: identity.outputs.principalId
  }
}

module monitoring './modules/monitoring.bicep' = {
  name: 'monitoring'
  params: {
    prefix: prefix
    location: location
    identityId: identity.outputs.id
    identityPrincipalId: identity.outputs.principalId
  }
}

module sql './modules/sql.bicep' = {
  name: 'sql'
  params: {
    prefix: prefix
    location: location
    environment: environment
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
    privateDnsZoneId: network.outputs.privateDnsZoneId
    adminObjectId: sqlAdminObjectId
    adminLogin: sqlAdminLogin
    adminPrincipalType: sqlAdminPrincipalType
  }
}

module web 'br/public:avm/res/web/static-site:0.9.0' = {
  name: 'static-web-app'
  params: {
    name: 'swa-${prefix}'
    location: staticWebAppLocation
    sku: 'Free'
    enableTelemetry: false
  }
}

// The default Flex Consumption host name is derived from the app name, which lets Entra be created first.
var functionHostname = 'func-${prefix}.azurewebsites.net'

module entra './modules/entra.bicep' = {
  name: 'entra'
  params: {
    prefix: prefix
    webHostname: web.outputs.defaultHostname
    functionHostname: functionHostname
    additionalSpaRedirectUris: additionalSpaRedirectUris
    publicClientRedirectUris: publicClientRedirectUris
    multiTenant: multiTenant
    apiIdentifierUriOverride: apiIdentifierUri
    apiAppRoles: apiAppRoles
    functionIdentityPrincipalId: identity.outputs.principalId
  }
}

module functions './modules/functions.bicep' = {
  name: 'functions'
  params: {
    prefix: prefix
    location: location
    subnetId: network.outputs.functionSubnetId
    identityId: identity.outputs.id
    identityClientId: identity.outputs.clientId
    storageAccountName: storage.outputs.accountName
    deploymentContainerUrl: storage.outputs.deploymentContainerUrl
    applicationInsightsConnectionString: monitoring.outputs.connectionString
    webHostname: web.outputs.defaultHostname
    additionalCorsAllowedOrigins: additionalCorsAllowedOrigins
    sqlServerFqdn: sql.outputs.serverFqdn
    sqlDatabaseName: sql.outputs.databaseName
    entraTenantId: entra.outputs.tenantId
    entraApiClientId: entra.outputs.apiClientId
    entraApiIdentifierUri: entra.outputs.apiIdentifierUri
    swaggerClientId: entra.outputs.clientId
    extraAppSettings: extraAppSettings
  }
}

output webUrl string = 'https://${web.outputs.defaultHostname}'
output functionUrl string = functions.outputs.url
output swaggerUrl string = '${functions.outputs.url}/api/docs'
output entraTenantId string = entra.outputs.tenantId
output entraApiClientId string = entra.outputs.apiClientId
output entraApiScope string = entra.outputs.apiScope
output entraClientId string = entra.outputs.clientId
output sqlServerFqdn string = sql.outputs.serverFqdn
output sqlDatabaseName string = sql.outputs.databaseName
output functionIdentityName string = identity.outputs.name
output functionIdentityClientId string = identity.outputs.clientId
output functionIdentityPrincipalId string = identity.outputs.principalId
output prefix string = prefix
output sqlServerName string = sql.outputs.serverName
