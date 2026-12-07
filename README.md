# Azure infrastructure

The Bicep template provisions an independent environment in an existing resource group:

- A Linux .NET 10 isolated Function App on Flex Consumption, with no always-ready instances.
- A free Static Web App. The browser calls the separate Function App directly; CORS allows the deployed static site's origin.
- Azure SQL Database with a private endpoint, private DNS and public network access disabled.
- Function host storage, a user-assigned managed identity, Application Insights and Log Analytics.
- Microsoft Entra app registrations (via the Microsoft Graph Bicep extension): the API (`access_as_user` scope) and a shared public-client registration for the web client, MAUI app and Swagger UI, plus their service principals.

The Function App and its storage account use public service endpoints; **only SQL data-plane connectivity is private**. SQL uses Microsoft Entra-only authentication. The Function identity needs a database user and grants after deployment; see the [database project](../database/README.md).

## Template structure

- [main.bicep](main.bicep) connects the service modules and deploys the Static Web App verified module.
- [modules/network.bicep](modules/network.bicep) defines the virtual network and private DNS.
- [modules/identity.bicep](modules/identity.bicep), [modules/storage.bicep](modules/storage.bicep) and [modules/monitoring.bicep](modules/monitoring.bicep) define supporting services.
- [modules/sql.bicep](modules/sql.bicep) defines the SQL server, database and private endpoint.
- [modules/entra.bicep](modules/entra.bicep) creates the Entra app registrations; [bicepconfig.json](bicepconfig.json) enables the Microsoft Graph extension.
- [modules/functions.bicep](modules/functions.bicep) defines the Function App and hosting plan.
- [modules/suffix-validation.bicep](modules/suffix-validation.bicep) validates the three-digit suffix.

## Database costs

| Environment | Configuration |
| --- | --- |
| `test` | General Purpose serverless, 0.5–2 vCores, 32 GiB maximum data, 15-minute idle auto-pause. The free offer is enabled and pauses the database for the rest of the month when the free compute allowance is exhausted. |
| `prod` | Standard S0, 10 DTUs, 250 GiB maximum data. Compute is provisioned continuously; it does not auto-pause. |

Microsoft's [free-tier offer](https://learn.microsoft.com/azure/azure-sql/database/free-tier) includes 100,000 vCore-seconds, 32 GB data and 32 GB backup per month per eligible database, with restrictions and no SLA. Confirm your subscription's eligibility and verify `useFreeLimit` and `freeLimitExhaustionBehavior` after deployment; do not silently fall back to paid overages. Idle auto-pause requires no active connections and can be prevented by some features. When the monthly allowance is exhausted, test is unavailable until it resets.

S0 includes up to 250 GB of data storage; backup beyond the included allowance may cost extra. Both environments use locally redundant backups. Private endpoints, networking, monitoring, Function storage, data transfer and other resources can incur charges even when the database is paused. The SQL module expresses sizes using binary GiB; check [Azure SQL pricing](https://azure.microsoft.com/pricing/details/azure-sql-database/single/) and the [pricing calculator](https://azure.microsoft.com/pricing/calculator/) for West Europe, your currency, subscription and expected usage. Configure a budget and alerts.

For comparison, a West Europe [public retail-price lookup](https://prices.azure.com/api/retail/prices?%24filter=armRegionName%20eq%20%27westeurope%27%20and%20serviceName%20eq%20%27SQL%20Database%27%20and%20skuName%20eq%20%27S0%27) returned S0 at $0.4839/day (about $14.72 per average 30.42-day month, including its data storage allowance), versus [PostgreSQL Flexible Server B1ms compute](https://prices.azure.com/api/retail/prices?%24filter=armRegionName%20eq%20%27westeurope%27%20and%20serviceName%20eq%20%27Azure%20Database%20for%20PostgreSQL%27%20and%20skuName%20eq%20%27B1MS%27) at $0.0199/hour (about $14.53 per 730-hour month, excluding its separately billed storage). These are USD examples, not quotes; backup, networking, usage, taxes, discounts and prices can change the total.

The former Cosmos DB and SQL resources, if already deployed independently, are not deleted or migrated by incremental deployment and can continue to incur charges. Plan and verify any migration separately.

## Deploy

Use separate resource groups for test and production. Keep the environment and three-digit suffix unchanged on redeployment; changing them creates differently named resources and does not migrate data. SQL server names such as `sql-taskcat-test-001` must be globally unique.

Prerequisites:

1. Install the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) and Bicep CLI, sign in with `az login`, and select the intended subscription.
2. Register `Microsoft.App`, `Microsoft.Web`, `Microsoft.Sql`, `Microsoft.Network`, `Microsoft.Storage`, `Microsoft.ManagedIdentity`, `Microsoft.Insights` and `Microsoft.OperationalInsights`. The deploying identity needs permission to create resources and role assignments.
3. Use an existing resource group in a region supporting Flex Consumption, Azure SQL and Static Web Apps. Regional resources default to the resource-group location; private DNS resources are global.
4. Choose an Entra SQL administrator and obtain its object ID and login/display name. For a group or application, override `sqlAdminPrincipalType` with `Group` or `Application`; the default is `User`.

From the repository root in PowerShell:

```powershell
$resourceGroup = '<existing-resource-group>'
$env:RESOURCE_SUFFIX = '001'
$env:SQL_ADMIN_OBJECT_ID = '<entra-object-id>'
$env:SQL_ADMIN_LOGIN = '<entra-login-or-display-name>'
az deployment group what-if --resource-group $resourceGroup --parameters infrastructure\test.bicepparam
az deployment group create --resource-group $resourceGroup --parameters infrastructure\test.bicepparam
```

Review the preview and costs before deploying. For production use a separate resource group and `infrastructure\prod.bicepparam`. To use another supported Static Web App region, pass `--parameters staticWebAppLocation="<supported-region>"`; `location` overrides the other regional resources.

After deployment, use the `sqlServerFqdn` output with the [migration runner](../database/README.md), then provision the Function identity's database user. The Function App receives `SQL_SERVER`, `SQL_DATABASE` and `AZURE_CLIENT_ID`. CORS is not authentication: the [API](../api/README.md) validates the Entra access token on every request and scopes data to the token's user.

Extended deployments can supply `additionalCorsAllowedOrigins` for other browser clients; the customer Static Web App origin remains allowed.

## Microsoft Entra

The API app registration requests Graph delegated `Calendars.ReadWrite`, lists the client as a known client application (combined consent) and has a federated credential for the Function App's managed identity, used for the on-behalf-of exchange.

The deployment creates the app registrations with the [Microsoft Graph Bicep extension](https://learn.microsoft.com/graph/templates/overview-bicep-templates-for-graph) (requires a recent Azure CLI/Bicep). The deploying identity needs Microsoft Graph permission to create applications (for example the Application Developer role, or `Application.ReadWrite.All`) in addition to Azure permissions. Registrations are single-tenant and named `taskcat-api-<prefix>` / `taskcat-client-<prefix>`.

- API identifier URI `api://<tenant-id>/taskcat-<prefix>`, scope `access_as_user`, v2 tokens.
- Client registration: SPA redirect URIs for the Static Web App (`/authentication/login-callback`), Swagger UI (`/api/oauth2-redirect.html` on the Function App) and local development (`additionalSpaRedirectUris`), plus native redirect URIs (`publicClientRedirectUris`, default `http://localhost`).
- Users consent to the API scope on first sign-in unless an administrator grants consent. The Function App host name is assumed to be `func-<prefix>.azurewebsites.net`; adjust the redirect URI if your Function App uses a different default host name.

Use the outputs `entraTenantId`, `entraApiClientId`, `entraApiScope`, `entraClientId`, `functionUrl` and `swaggerUrl` to configure the clients. Open `swaggerUrl` and choose **Authorize** to test the API.
