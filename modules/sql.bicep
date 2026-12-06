param prefix string
param location string
@allowed([
  'test'
  'prod'
])
param environment string
param privateEndpointSubnetId string
param privateDnsZoneId string
param adminObjectId string
param adminLogin string
param adminPrincipalType string

var bytesPerGiB = 1024 * 1024 * 1024
var bytesPerTiB = 1024 * bytesPerGiB
var testMaxSizeBytes = 32 * bytesPerGiB
var prodMaxSizeBytes = bytesPerTiB / 1024 * 250

resource server 'Microsoft.Sql/servers@2023-08-01' = {
  name: 'sql-${prefix}'
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Disabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true
      login: adminLogin
      principalType: adminPrincipalType
      sid: adminObjectId
      tenantId: tenant().tenantId
    }
  }
}

resource database 'Microsoft.Sql/servers/databases@2023-08-01' = {
  parent: server
  name: 'task_categorisation'
  location: location
  sku: environment == 'test' ? {
    name: 'GP_S_Gen5'
    tier: 'GeneralPurpose'
    family: 'Gen5'
    capacity: 2
  } : {
    name: 'S0'
    tier: 'Standard'
    capacity: 10
  }
  properties: environment == 'test' ? {
    maxSizeBytes: testMaxSizeBytes
    minCapacity: json('0.5')
    autoPauseDelay: 15
    useFreeLimit: true
    freeLimitExhaustionBehavior: 'AutoPause'
    requestedBackupStorageRedundancy: 'Local'
  } : {
    maxSizeBytes: prodMaxSizeBytes
    requestedBackupStorageRedundancy: 'Local'
  }
}

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-sql-${prefix}'
  location: location
  properties: {
    subnet: {
      id: privateEndpointSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'sql'
        properties: {
          privateLinkServiceId: server.id
          groupIds: [
            'sqlServer'
          ]
        }
      }
    ]
  }
}

resource privateDnsGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'sql'
        properties: {
          privateDnsZoneId: privateDnsZoneId
        }
      }
    ]
  }
}

output serverFqdn string = server.properties.fullyQualifiedDomainName
output databaseName string = database.name
output serverName string = server.name
