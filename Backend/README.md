# Climora — Backend

API Node.js/Express, schema MySQL, testes e rotina de previsão em Python do Climora.
Sensores (ESP32 + DHT22) publicam no ThingSpeak; a API consulta os canais, grava o histórico, gera alertas
quando a leitura sai da faixa ideal da fruta e calcula previsões.

> **Nuvem, arquitetura, pipeline, deploy, custos e escalabilidade** estão no [README da raiz](../README.md).
> Este arquivo cobre só o que é específico do backend. O front-end está em [../Frontend](../Frontend/README.md).

## Banco de dados

O schema está em `src/db/schema.sql` (MySQL 8.0+), com 15 tabelas:

- **Acesso e auditoria:** `usuario`, `usuario_propriedade`, `log_auditoria`
- **Cadastro agrícola:** `propriedade`, `setor`, `fruta`, `sensor`
- **Medição e alertas:** `leitura_climatica`, `alerta`
- **Previsão:** `previsao_temperatura`, `previsao_colheita`, `configuracao_modelo_colheita`
- **Dados externos:** `mercado`, `climapi_coleta`, `climapi_ponto`

Pontos importantes:

- `leitura_climatica` tem `UNIQUE (id_sensor, medido_em)`, o que impede a mesma leitura do ThingSpeak
  de entrar duas vezes.
- Leituras fisicamente impossíveis são gravadas com `valida = FALSE` e ficam fora dos cálculos.
- `fruta` tem `CHECK` garantindo mínimo menor que máximo; a API também valida (zod), mas o banco é a
  garantia final.
- `usuario.perfil` aceita `PRODUTOR`, `ANALISTA` e `ADMIN`.

### Backup
Veja a seção *Dados, segurança e acesso* no [README da raiz](../README.md).

## Perfis de acesso

| Perfil | O que pode fazer |
|---|---|
| `ADMIN` | Gerencia usuários, propriedades, frutas, setores e sensores; vê tudo; acessa relatórios e administração |
| `ANALISTA` | Vê previsões e dados das propriedades vinculadas; calibra pesos e limiares do modelo de previsão |
| `PRODUTOR` | Vê só as propriedades, sensores, leituras, alertas e previsões das propriedades vinculadas a ele |

O cadastro público (`/api/autenticacao/registrar`) sempre cria um `PRODUTOR`.

## Como rodar localmente (ambiente de desenvolvimento)

**1. Banco.** Suba um MySQL 8 (local, Docker ou serviço na nuvem).

**2. Configurar.**
```bash
npm install
cp .env.example .env
```
Preencha o `.env` (veja a tabela de variáveis abaixo; o modelo é `.env.example`). Gere os segredos com:
```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```
Esse comando gera 64 caracteres hexadecimais: use um para `ENCRYPTION_KEY` e outro para `JWT_SECRET`.

**3. Criar o schema.** Atenção: recria o banco do zero, com os dados de exemplo.
```bash
npm run migrate
```

**4. Garantir um admin com senha real.** Preencha `ADMIN_EMAIL` e `ADMIN_PASSWORD` no `.env` e rode:
```bash
npm run seed
```

**5. Subir o servidor.**
```bash
npm run dev      # desenvolvimento (recarrega sozinho)
npm start        # produção
```
Sobe em `http://localhost:3000`. Para o front local conversar com a API, coloque a origem dele em
`CORS_ORIGINS` (ex.: `http://localhost:5500`).

**6. Testes.**
```bash
npm test
npm run test:coverage
```
Os testes ficam em `tests/unit/` e não precisam de banco, mas o `env.js` valida as variáveis ao
carregar: defina valores de teste (`DB_USER`, `JWT_SECRET`, `ENCRYPTION_KEY`) ou use um `.env`.

## Variáveis de ambiente

Sem valores reais aqui. O modelo está em `.env.example`; em produção os valores ficam no painel do
Render e nos secrets do GitHub, nunca no código.

| Variável | Obrigatória | Para que serve |
|---|---|---|
| `NODE_ENV` | sim | `development`, `production` ou `test` |
| `PORT` | não | Porta do servidor (padrão 3000; o Render define sozinho) |
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME` | sim | Conexão com o MySQL |
| `DB_SSL` | não | `true` quando o banco exige TLS |
| `DB_POOL_SIZE` | não | Tamanho do pool de conexões |
| `JWT_SECRET` | sim | Assina os tokens; mínimo de 32 caracteres |
| `JWT_EXPIRES_IN` | não | Validade do token (padrão `2h`) |
| `ENCRYPTION_KEY` | sim | Chave AES-256-GCM para dados sensíveis; exatamente 64 caracteres hexadecimais |
| `CORS_ORIGINS` | sim em produção | Origens do front autorizadas, separadas por vírgula |
| `ALLOW_PUBLIC_REGISTER` | não | Liga ou desliga o cadastro público |
| `THINGSPEAK_POLL_INTERVAL_MS`, `THINGSPEAK_BASE_URL`, `THINGSPEAK_SIMULATE_SEM_CANAL` | não | Consulta ao ThingSpeak |
| `SENSOR_OFFLINE_APOS_MIN` | não | Minutos sem leitura até gerar alerta de sensor offline |
| `ENABLE_SCHEDULERS` | não | Liga ou desliga os agendadores internos |
| `MARKET_SIMULATE`, `MARKET_POLL_INTERVAL_MS` | não | Dados de mercado |
| `ADMIN_NAME`, `ADMIN_EMAIL`, `ADMIN_PASSWORD` | só no `seed` | Criação do administrador |

### Desenvolvimento e produção

| | Desenvolvimento | Produção |
|---|---|---|
| Onde | máquina local | Render |
| Banco | MySQL local | MySQL no Clever Cloud |
| `NODE_ENV` | `development` | `production` |
| `DB_SSL` | `false` | conforme o banco |
| `CORS_ORIGINS` | `http://localhost:5500` | URL exata do Netlify |
| Origem dos valores | arquivo `.env` (fora do Git) | variáveis do painel do Render |

## API

Autenticação: `Authorization: Bearer <token>` (JWT).

| Rota | Quem | Descrição |
|---|---|---|
| `GET /api/health` | público | Verificação de saúde (testa o banco; 503 se estiver fora) |
| `POST /api/autenticacao/registrar` | público | Cria conta `PRODUTOR` |
| `POST /api/autenticacao/login` | público | Retorna o token JWT; se a conta usa 2FA e o `codigo` não veio, retorna `{ "requer2fa": true }` sem token |
| `GET /api/autenticacao/eu` | logado | Dados do usuário |
| `POST /api/autenticacao/trocar-senha` | logado | Troca de senha |
| `POST /api/autenticacao/2fa/configurar` | logado | Gera o segredo e o QR code do 2FA (ainda não ativa) |
| `POST /api/autenticacao/2fa/ativar` | logado | Confirma o código de 6 dígitos e ativa o 2FA |
| `POST /api/autenticacao/2fa/desativar` | logado | Desativa o 2FA (exige senha e código) |
| `/api/usuarios` | admin | Gestão de usuários |
| `/api/propriedades`, `/api/setores`, `/api/sensores`, `/api/frutas` | logado (escopo por perfil); escrita só admin | Cadastros |
| `POST /api/sensores/:id/consultar-agora` | admin | Consulta o ThingSpeak na hora |
| `GET /api/leituras/:idSensor` | logado (escopo) | Histórico climático |
| `GET /api/painel` | logado (escopo) | Última leitura de cada sensor e situação |
| `GET /api/alertas`, `PATCH /api/alertas/:id/lido` | logado (escopo) | Alertas |
| `GET /api/mercado`, `POST /api/mercado`, `POST /api/mercado/ingest-now` | logado; escrita só admin | Dados de mercado |
| `GET/POST /api/previsoes`, `GET /api/previsoes/historico` | logado | Previsões |
| `GET/PUT /api/previsoes/configuracao` | analista e admin | Calibração do modelo |
| `/api/relatorios/seguranca`, `/qualidade`, `/qualidade/junit` | admin | Relatórios |
| `GET /api/lgpd/me/data`, `DELETE /api/lgpd/me` | logado | Exportar e excluir os próprios dados |

## Segurança

- **Segredos fora do código:** senhas, `JWT_SECRET` e `ENCRYPTION_KEY` ficam em variáveis do Render e
  em secrets do GitHub. O repositório só tem o `.env.example`, sem valores reais, e o `.gitignore` bloqueia o `.env`.
- **Verificação em duas etapas (2FA):** TOTP (RFC 6238) compatível com o Google Authenticator. O segredo é
  criptografado em repouso (AES-256-GCM) e nunca é devolvido pela API depois da configuração; o código tem
  validade de 30 s (com tolerância de um passo) e é comparado em tempo constante. O 2FA é opcional por usuário.
- Senhas com bcrypt (custo 12) e política mínima de 10 caracteres com maiúscula, minúscula e número.
- Todo SQL é parametrizado; entrada validada com zod em modo estrito.
- Controle de acesso por perfil em cada rota e escopo de dados por `usuario_propriedade`.
- Cabeçalhos via Helmet; CORS fechado por padrão; limite de requisições por IP, mais rígido na autenticação.
- Dados sensíveis criptografados em repouso (AES-256-GCM) e conexão com o banco com TLS quando `DB_SSL=true`.
- **Menor privilégio:** a aplicação usa a credencial do banco do próprio add-on, restrita a esse banco
  (não é conta administradora do servidor). Cada perfil da aplicação só acessa o que precisa.

## Limitações e próximos passos

- O 2FA não tem códigos de recuperação nem bloqueio de reuso do mesmo código dentro da janela de 30 s. Se o
  usuário perder o celular, o administrador zera o 2FA no banco
  (`UPDATE usuario SET totp_ativo = FALSE, totp_segredo_enc = NULL WHERE email = '...';`).
- Não há recuperação de senha por e-mail.
- O limite de requisições é em memória (veja *Escalabilidade* no [README da raiz](../README.md)).

## Arduino/ESP32

O firmware em `arduino/climora_esp32/` publica no ThingSpeak (`field1` = temperatura, `field2` = umidade)
e não fala com esta API diretamente. Preencha `WIFI_SSID`, `WIFI_PASS`, `CHANNEL_ID` e `WRITE_API_KEY`
no topo do arquivo.
