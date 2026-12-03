// Infraestrutura do Climora no Azure (PREPARADA, mas NÃO aplicada: o sistema entregue roda em
// Render + Clever Cloud + Netlify). Escopo: grupo de recursos.
//
//   az group create -n rg-climora -l brazilsouth
//   az deployment group create -g rg-climora -f infra/main.bicep -p infra/main.bicepparam
//
// Segredos entram só como parâmetros seguros em tempo de deploy (nunca ficam neste arquivo).

targetScope = 'resourceGroup'

@description('Prefixo dos nomes dos recursos (3 a 12 letras minúsculas ou números).')
@minLength(3)
@maxLength(12)
param nome string = 'climora'

@description('Região dos recursos.')
param location string = resourceGroup().location

@description('Região do Static Web Apps (só algumas regiões são aceitas).')
@allowed([ 'westus2', 'centralus', 'eastus2', 'westeurope', 'eastasia' ])
param swaLocation string = 'eastus2'

@description('Plano do App Service. B1 tem Always On, necessário porque a API consulta o ThingSpeak em segundo plano.')
@allowed([ 'B1', 'B2', 'S1', 'P0v3' ])
param appServiceSku string = 'B1'

@description('Tamanho do MySQL (Burstable é o mais barato).')
param mysqlSku string = 'Standard_B1ms'

@description('Usuário administrador do MySQL.')
param mysqlAdminUser string = 'climoraadmin'

@secure()
@description('Senha do administrador do MySQL.')
param mysqlAdminPassword string

@secure()
@description('Segredo de assinatura dos tokens JWT (mínimo 32 caracteres).')
param jwtSecret string

@secure()
@description('Chave AES-256-GCM: exatamente 64 caracteres hexadecimais.')
param encryptionKey string

@description('Origem do front autorizada no CORS (URL do Static Web Apps). Pode ser atualizada depois do primeiro deploy.')
param corsOrigins string = ''

@description('E-mail que recebe o alerta de falhas. Vazio = o alerta existe mas não envia e-mail.')
param alertEmail string = ''

var sufixo = uniqueString(resourceGroup().id)
var nomeBase = '${nome}-${sufixo}'
var bancoNome = 'climora'

// ---------------------------------------------------------------- Monitoramento
resource logs 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${nomeBase}'
  location: location
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: 30
  }
}

resource insights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-${nomeBase}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logs.id
  }
}

// ---------------------------------------------------------------- Banco gerenciado (MySQL)
resource mysql 'Microsoft.DBforMySQL/flexibleServers@2023-12-30' = {
  name: 'mysql-${nomeBase}'
  location: location
  sku: {
    name: mysqlSku
    tier: 'Burstable'
  }
  properties: {
    version: '8.0.21'
    administratorLogin: mysqlAdminUser
    administratorLoginPassword: mysqlAdminPassword
    storage: {
      storageSizeGB: 20
      autoGrow: 'Enabled'
    }
    backup: {
      backupRetentionDays: 7
      geoRedundantBackup: 'Disabled'
    }
    network: {
      publicNetworkAccess: 'Enabled'
    }
  }
}

resource banco 'Microsoft.DBforMySQL/flexibleServers/databases@2023-12-30' = {
  parent: mysql
  name: bancoNome
  properties: {
    charset: 'utf8mb4'
    collation: 'utf8mb4_unicode_ci'
  }
}

// Libera o acesso dos serviços do Azure (o App Service). O IP de quem administra deve ser liberado à parte.
resource regraAzure 'Microsoft.DBforMySQL/flexibleServers/firewallRules@2023-12-30' = {
  parent: mysql
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

// ---------------------------------------------------------------- Backend (App Service, PaaS)
resource plano 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: 'plan-${nomeBase}'
  location: location
  kind: 'linux'
  sku: { name: appServiceSku }
  properties: { reserved: true }
}

resource api 'Microsoft.Web/sites@2023-12-01' = {
  name: 'app-${nomeBase}'
  location: location
  kind: 'app,linux'
  properties: {
    serverFarmId: plano.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: 'NODE|22-lts'
      appCommandLine: 'npm start'
      alwaysOn: true
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      healthCheckPath: '/api/health'
      appSettings: [
        { name: 'NODE_ENV', value: 'production' }
        { name: 'SCM_DO_BUILD_DURING_DEPLOYMENT', value: 'true' }
        { name: 'DB_HOST', value: mysql.properties.fullyQualifiedDomainName }
        { name: 'DB_PORT', value: '3306' }
        { name: 'DB_USER', value: mysqlAdminUser }
        { name: 'DB_PASSWORD', value: mysqlAdminPassword }
        { name: 'DB_NAME', value: bancoNome }
        { name: 'DB_SSL', value: 'true' }
        { name: 'JWT_SECRET', value: jwtSecret }
        { name: 'ENCRYPTION_KEY', value: encryptionKey }
        { name: 'CORS_ORIGINS', value: corsOrigins }
        { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: insights.properties.ConnectionString }
      ]
    }
  }
}

// ---------------------------------------------------------------- Front-end (Static Web Apps, PaaS)
resource front 'Microsoft.Web/staticSites@2023-12-01' = {
  name: 'swa-${nomeBase}'
  location: swaLocation
  sku: {
    name: 'Free'
    tier: 'Free'
  }
  properties: {}
}

// ---------------------------------------------------------------- Alerta de falhas da API
resource grupoAcao 'Microsoft.Insights/actionGroups@2023-01-01' = if (!empty(alertEmail)) {
  name: 'ag-${nomeBase}'
  location: 'global'
  properties: {
    groupShortName: 'climora'
    enabled: true
    emailReceivers: [
      {
        name: 'equipe'
        emailAddress: alertEmail
        useCommonAlertSchema: true
      }
    ]
  }
}

resource alertaErros 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'alerta-http5xx-${nomeBase}'
  location: 'global'
  properties: {
    description: 'A API devolveu mais de 5 erros HTTP 5xx em 5 minutos.'
    severity: 2
    enabled: true
    scopes: [ api.id ]
    evaluationFrequency: 'PT1M'
    windowSize: 'PT5M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        {
          name: 'Http5xx'
          criterionType: 'StaticThresholdCriterion'
          metricName: 'Http5xx'
          metricNamespace: 'Microsoft.Web/sites'
          operator: 'GreaterThan'
          threshold: 5
          timeAggregation: 'Total'
        }
      ]
    }
    actions: !empty(alertEmail) ? [ { actionGroupId: grupoAcao.id } ] : []
  }
}

// ---------------------------------------------------------------- Saídas
output apiNome string = api.name
output apiUrl string = 'https://${api.properties.defaultHostName}'
output frontNome string = front.name
output frontUrl string = 'https://${front.properties.defaultHostname}'
output mysqlHost string = mysql.properties.fullyQualifiedDomainName
