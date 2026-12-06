extension microsoftGraphV1

param prefix string

@description('Hostname of the Static Web App that hosts the web client.')
param webHostname string

@description('Hostname of the Function App; Swagger UI signs in through it.')
param functionHostname string

@description('Additional redirect URIs for single-page applications, for example local development origins.')
param additionalSpaRedirectUris array

@description('Redirect URIs for the native clients (MAUI app). Android needs msal<client-id>://auth once the client ID is known.')
param publicClientRedirectUris array

var scopeName = 'access_as_user'
var scopeId = guid(prefix, scopeName)
var apiIdentifierUri = 'api://${tenant().tenantId}/taskcat-${prefix}'

resource api 'Microsoft.Graph/applications@v1.0' = {
  uniqueName: 'taskcat-api-${prefix}'
  displayName: 'Task Categorisation API (${prefix})'
  signInAudience: 'AzureADMyOrg'
  identifierUris: [
    apiIdentifierUri
  ]
  api: {
    requestedAccessTokenVersion: 2
    oauth2PermissionScopes: [
      {
        id: scopeId
        type: 'User'
        value: scopeName
        isEnabled: true
        adminConsentDisplayName: 'Access Task Categorisation as the signed-in user'
        adminConsentDescription: 'Allows the application to read and change the signed-in user\'s roles, goals and tasks.'
        userConsentDisplayName: 'Access your roles, goals and tasks'
        userConsentDescription: 'Allows the application to read and change your roles, goals and tasks on your behalf.'
      }
    ]
  }
}

resource apiPrincipal 'Microsoft.Graph/servicePrincipals@v1.0' = {
  appId: api.appId
}

// One public-client registration is shared by the Blazor web client, the MAUI app and Swagger UI.
resource client 'Microsoft.Graph/applications@v1.0' = {
  uniqueName: 'taskcat-client-${prefix}'
  displayName: 'Task Categorisation clients (${prefix})'
  signInAudience: 'AzureADMyOrg'
  isFallbackPublicClient: true
  spa: {
    redirectUris: union([
      'https://${webHostname}/authentication/login-callback'
      'https://${functionHostname}/api/oauth2-redirect.html'
    ], additionalSpaRedirectUris)
  }
  publicClient: {
    redirectUris: publicClientRedirectUris
  }
  requiredResourceAccess: [
    {
      resourceAppId: api.appId
      resourceAccess: [
        {
          id: scopeId
          type: 'Scope'
        }
      ]
    }
  ]
}

resource clientPrincipal 'Microsoft.Graph/servicePrincipals@v1.0' = {
  appId: client.appId
}

output tenantId string = tenant().tenantId
output apiClientId string = api.appId
output apiIdentifierUri string = apiIdentifierUri
output apiScope string = '${apiIdentifierUri}/${scopeName}'
output clientId string = client.appId
