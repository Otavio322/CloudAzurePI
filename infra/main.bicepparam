using './main.bicep'

// Valores não sensíveis ficam aqui. Os segredos são lidos de variáveis de ambiente na hora do deploy
// (no GitHub Actions vêm dos Secrets) e nunca ficam gravados neste arquivo.
param nome = 'climora'
param appServiceSku = 'B1'
param mysqlSku = 'Standard_B1ms'
param swaLocation = 'eastus2'
param corsOrigins = readEnvironmentVariable('CORS_ORIGINS', '')
param alertEmail = readEnvironmentVariable('ALERT_EMAIL', '')

param mysqlAdminPassword = readEnvironmentVariable('MYSQL_ADMIN_PASSWORD')
param jwtSecret = readEnvironmentVariable('JWT_SECRET')
param encryptionKey = readEnvironmentVariable('ENCRYPTION_KEY')
