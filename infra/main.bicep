targetScope = 'resourceGroup'

@description('azd environment name')
param environmentName string

@description('location for resources')
param location string = resourceGroup().location

var token = toLower(uniqueString(subscription().id, resourceGroup().id, environmentName))

var acrName = 'acr${token}' // 5-50 alnum
var planName = 'asp-${environmentName}-${token}'
var webAppName = 'web-${environmentName}-${token}'

resource acr 'Microsoft.ContainerRegistry/registries@2023-01-01-preview' = {
  name: acrName
  location: location
  sku: { name: 'Basic' }
  properties: {
    adminUserEnabled: false
  }
}

resource plan 'Microsoft.Web/serverfarms@2022-09-01' = {
  name: planName
  location: location
  kind: 'linux'
  sku: {
    name: 'B1'
    tier: 'Basic'
    capacity: 1
  }
  properties: {
    reserved: true
  }
}

resource web 'Microsoft.Web/sites@2022-09-01' = {
  name: webAppName
  location: location
  kind: 'app,linux,container'
  identity: { type: 'SystemAssigned' }
  tags: {
    // azd がリソースを関連付けるためのタグ
    'azd-service-name': 'web'
    'azd-env-name': environmentName
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
  }
}

// Web App に ACR Pull 権限を付与（AcrPull の roleDefinitionId は固定）
var acrPullRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d') // AcrPull :contentReference[oaicite:5]{index=5}

resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, web.id, 'acrpull')
  scope: acr
  properties: {
    principalId: web.identity.principalId
    roleDefinitionId: acrPullRoleId
    principalType: 'ServicePrincipal'
  }
}

// 初期状態ではダミー（postprovision で実イメージに更新）
resource webcfg 'Microsoft.Web/sites/config@2022-09-01' = {
  name: '${web.name}/web'
  properties: {
    linuxFxVersion: 'DOCKER|mcr.microsoft.com/azuredocs/containerapps-helloworld:latest'
    acrUseManagedIdentityCreds: true // MI で ACR から pull :contentReference[oaicite:6]{index=6}
    alwaysOn: true
  }
}

output ACR_NAME string = acr.name
output ACR_LOGIN_SERVER string = acr.properties.loginServer
output WEBAPP_NAME string = web.name
output WEB_ENDPOINT string = 'https://${web.properties.defaultHostName}'
