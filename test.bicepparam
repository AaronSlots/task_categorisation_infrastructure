using './main.bicep'

param environment = 'test'
param suffix = readEnvironmentVariable('RESOURCE_SUFFIX')
param sqlAdminObjectId = readEnvironmentVariable('SQL_ADMIN_OBJECT_ID')
param sqlAdminLogin = readEnvironmentVariable('SQL_ADMIN_LOGIN')
