# Climora

Sistema de monitoramento de temperatura e umidade para propriedades agrícolas do Vale do São Francisco.
Sensores (ESP32 + DHT22) publicam no ThingSpeak; a API consulta os canais, grava o histórico no MySQL,
gera alertas quando a leitura sai da faixa ideal da fruta de cada setor e calcula previsões. Um painel
web consome a API. O acesso tem três perfis (`PRODUTOR`, `ANALISTA`, `ADMIN`) e **verificação em duas
etapas (2FA)** opcional, com QR code para o Google Authenticator.

Este repositório reúne tudo em um só lugar: código do backend e do front-end, pipeline do GitHub Actions,
infraestrutura em código e documentação.

```
CloudAzurePI/
├── Backend/            API Node.js/Express, schema MySQL, testes e rotina de previsão (Python)
├── Frontend/           Painel web estático (HTML, CSS e JS puros)
├── infra/              Bicep do Azure (preparado, não utilizado na entrega)
├── docs/               Diagramas (PNG e código-fonte Graphviz)
├── .github/workflows/  ci.yml, deploy.yml, previsao.yml, deploy-azure.yml
├── render.yaml         Backend no Render, descrito em código
└── netlify.toml        Front-end no Netlify, descrito em código
```

Detalhes técnicos de cada parte: [Backend/README.md](Backend/README.md) e [Frontend/README.md](Frontend/README.md).

---

# Nuvem

## 1. URL do sistema publicado

| Parte | Onde roda | URL |
|---|---|---|
| Front-end | Netlify | [PREENCHER URL DO NETLIFY] |
| API | Render | https://temperaturapi.onrender.com |
| Verificação de saúde | Render | https://temperaturapi.onrender.com/api/health |

O acesso é sempre por **HTTPS** (certificado gerenciado pelo Netlify e pelo Render).

## 2. Provedores, serviços e modelo de serviço

| Componente | Serviço | Modelo | Justificativa |
|---|---|---|---|
| Front-end | Netlify (hospedagem estática, CDN) | PaaS | São só arquivos estáticos: não há servidor para administrar, o HTTPS é automático e a publicação é uma operação de API |
| Backend | Render (Web Service, Node.js 22) | PaaS | A plataforma cuida do servidor, do sistema operacional e do TLS; entregamos só o código |
| Banco de dados | Clever Cloud, MySQL gerenciado | PaaS (banco gerenciado) | O provedor mantém e atualiza o servidor MySQL; não administramos máquina de banco |
| Sensores | ThingSpeak | SaaS | Serviço pronto que recebe as leituras do ESP32 |
| Código, CI/CD e previsão | GitHub e GitHub Actions | SaaS | Versionamento, testes, deploy e a rotina de previsão horária |
| Armazenamento de objetos | não utilizado | n/a | O sistema não recebe arquivos: os dados são leituras numéricas gravadas no MySQL |

Nenhum componente usa IaaS: não administramos máquinas virtuais.

**Modelo de implantação: nuvem pública.** Todos os serviços são de provedores públicos, com planos
gratuitos ou baratos. Os dados (leituras de temperatura e umidade e cadastro de produtores) não exigem
ambiente privado, e não há integração com infraestrutura local que justifique um modelo híbrido.
Também não é multicloud por desenho: cada peça está em um provedor diferente por conveniência de plano
(o Render não oferece MySQL, por exemplo), sem redundância entre provedores.

> **Caminho alternativo preparado, mas não utilizado:** a pasta `infra/` descreve o mesmo sistema no
> **Azure** (App Service, MySQL Flexível, Static Web Apps, Application Insights e alerta), com um
> workflow manual (`deploy-azure.yml`). Ele compila sem erros (o `ci.yml` o compila a cada push), mas **nunca foi aplicado
> em uma assinatura**, então não foi testado em execução real. Veja a seção 5.

## 3. Diagrama da arquitetura na nuvem

![Arquitetura do Climora na nuvem](docs/arquitetura.png)

O usuário abre o front-end no Netlify; o front chama a API no Render com um token JWT (CORS restrito à
URL do front); a API grava e lê no MySQL do Clever Cloud por conexão TLS e consulta o ThingSpeak a cada
20 s. O ESP32 publica no ThingSpeak. O GitHub Actions testa e publica o código e, de hora em hora,
treina o modelo de previsão e grava o resultado no banco.

## 4. Como o pipeline funciona e onde ver as execuções

![Pipeline de CI/CD](docs/pipeline.png)

| Workflow | Quando roda | O que faz |
|---|---|---|
| `ci.yml` | a cada **push** e a cada **pull request** | **backend:** `npm ci`, build (`--if-present`) e `npm test`; **frontend:** confere os arquivos principais e a sintaxe de todos os scripts; **infra:** compila o Bicep |
| `deploy.yml` | quando o `ci` termina com sucesso na **`main`** (e manualmente) | descobre o que mudou desde o último deploy; se o backend mudou, dispara o deploy no Render e espera `/api/health` responder 200; se o front mudou, publica no Netlify |
| `previsao.yml` | manualmente (o agendamento de hora em hora está comentado até os secrets do banco serem cadastrados) | treina o modelo em Python e grava as previsões no MySQL |
| `deploy-azure.yml` | só manualmente | caminho alternativo para o Azure (preparado, não utilizado) |

- **Onde ver as execuções:** aba **Actions** do repositório no GitHub. O histórico não deve ser apagado.
- **Deploy automático:** quem faz o deploy é o `deploy.yml`, a partir da branch `main` e **só depois de o CI
  passar**. Ninguém envia arquivos nem clica no painel do provedor.
- **Publica só o que mudou:** cada deploy de produção no Netlify consome 15 dos 300 créditos mensais do
  plano gratuito, então o front só é publicado quando `Frontend/` ou `netlify.toml` mudam, e o backend
  só quando `Backend/` ou `render.yaml` mudam.
- **Fluxo de trabalho:** mudanças entram por branch e pull request; a `main` é a que vai para produção.

### Secrets e variáveis do GitHub (Settings > Secrets and variables > Actions)

| Nome | Tipo | Para que serve |
|---|---|---|
| `RENDER_DEPLOY_HOOK_URL` | secret | URL do Deploy Hook do serviço no Render |
| `NETLIFY_AUTH_TOKEN` | secret | Token pessoal do Netlify (escopo mínimo) |
| `NETLIFY_SITE_ID` | secret | ID do site no Netlify |
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME` | secrets | Conexão do `previsao.yml` com o MySQL |
| `API_URL` | variável | URL da API (sem `/` no fim), usada na verificação de saúde após o deploy |

Se um secret de deploy não estiver configurado, o passo correspondente avisa e é ignorado, sem quebrar o
pipeline.

## 5. Como refazer o deploy do zero

### Sistema entregue (Clever Cloud + Render + Netlify)

**1. Banco (Clever Cloud).** Crie um add-on **MySQL** e copie host, porta, usuário, senha e nome do banco.
No `Backend/`, com esses valores em um `.env` local (veja a seção 6):

```bash
npm install
npm run migrate    # cria as tabelas (ATENÇÃO: apaga e recria tudo; use só em banco vazio)
npm run seed       # cria o administrador (ADMIN_EMAIL e ADMIN_PASSWORD no .env)
```

Em um banco que **já tem dados**, nunca rode o `migrate`: aplique só o `Backend/src/db/migracao_2fa.sql`.

**2. Backend (Render).** Crie um **Web Service** ligado a este repositório (branch `main`) com:
Root Directory `Backend`, Build Command `npm ci`, Start Command `npm start`, Health Check Path
`/api/health` e **Auto-Deploy ativo** (a cada commit na `main` o Render publica a API; o `deploy.yml` também aciona o Deploy Hook e espera a saúde). Cadastre as variáveis de
ambiente da seção 6 (o `render.yaml` lista todas). Em *Settings > Deploy Hook*, copie a URL.

**3. Front-end (Netlify).** Crie um site (pode ser pelo painel, arrastando a pasta `Frontend` uma vez).
Anote o *Site ID* (Site configuration > Site details) e gere um *Personal access token*
(User settings > Applications). Depois ajuste o `CORS_ORIGINS` do Render para a URL exata do site.

**4. GitHub Actions.** Cadastre os secrets e a variável da seção 4. A partir daí, cada push na `main`
que passa no CI publica sozinho. Para o `previsao.yml`, tire o `#` do bloco `schedule:`.

### Caminho alternativo: Azure (preparado, não aplicado)

Pré-requisitos: assinatura do Azure e um *app registration* com credencial federada (OIDC) para este
repositório, com papel de Colaborador no grupo de recursos. Cadastre os secrets `AZURE_CLIENT_ID`,
`AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `MYSQL_ADMIN_PASSWORD`, `JWT_SECRET` e `ENCRYPTION_KEY`
(e, opcionalmente, a variável `ALERT_EMAIL`) e rode **Actions > deploy-azure > Run workflow**. O Bicep
cria: App Service Linux (B1, Node 22, Always On, health check em `/api/health`, HTTPS obrigatório),
MySQL Flexível (B1ms, backup de 7 dias, TLS obrigatório), Static Web Apps (gratuito), Application
Insights com Log Analytics e um alerta de erros 5xx. Depois, crie as tabelas no MySQL do Azure
(libere seu IP no firewall do servidor e rode `npm run migrate`).

Para validar o Bicep sem aplicar nada: `az bicep build --file infra/main.bicep`.

## 6. Variáveis de ambiente necessárias (sem valores reais)

O modelo completo está em [`Backend/.env.example`](Backend/.env.example). Em produção os valores ficam
nas variáveis do Render (e nos secrets do GitHub), **nunca no código**; o `.gitignore` bloqueia o `.env`.

| Variável | Obrigatória | Para que serve |
|---|---|---|
| `NODE_ENV` | sim | `development`, `production` ou `test` |
| `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME` | sim | Conexão com o MySQL |
| `DB_SSL` | não | `true` quando o banco exige TLS |
| `JWT_SECRET` | sim | Assina os tokens; no mínimo 32 caracteres |
| `ENCRYPTION_KEY` | sim | Chave AES-256-GCM (64 caracteres hexadecimais) para dados sensíveis e o segredo do 2FA |
| `CORS_ORIGINS` | sim em produção | URL exata do front, sem `/` no fim |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD` | só no `seed` | Criação do administrador |

**Desenvolvimento e produção** usam o mesmo código com valores diferentes:

| | Desenvolvimento | Produção |
|---|---|---|
| Onde | máquina local | Render + Netlify + Clever Cloud |
| `NODE_ENV` | `development` | `production` |
| Banco | MySQL local | MySQL gerenciado |
| `CORS_ORIGINS` | `http://localhost:5500` | URL do Netlify |
| Origem dos valores | `.env` (fora do Git) | variáveis do Render |
| API usada pelo front | `http://localhost:3000` (escolhida pelo host `localhost`) | API do Render |

## 7. Logs e verificação de saúde

- **Logs da API em produção:** painel do Render, serviço, aba **Logs** (tempo real).
- **Logs do deploy do front:** painel do Netlify, aba **Deploys**.
- **Logs do pipeline:** aba **Actions** do GitHub.
- **Verificação de saúde:** `GET /api/health` responde `200` com `{"ok": true, "banco": "ok"}` quando a API
  e o banco estão de pé, e `503` quando o banco está fora (sem vazar detalhes do erro). O Render usa essa
  rota como *health check* do serviço (o deploy só é considerado saudável se ela responder), e o
  `deploy.yml` também espera 200 nessa rota antes de publicar o front.
- **Alerta:** no caminho Azure, o Bicep cria um alerta de erros HTTP 5xx. No sistema entregue, a
  verificação de saúde é a checagem automática (Render e pipeline); não há alerta por e-mail configurado.

## 8. Estimativa de custos

Valores em dólar (Render e Netlify) e euro (Clever Cloud), conforme as páginas oficiais dos provedores
consultadas em 01/12/2026. São **estimativas**, baseadas nas hipóteses abaixo.

**Hipóteses.** *Uso atual:* 20 usuários ativos, uma sessão por dia, 10 sensores com uma leitura a cada
20 s (cerca de 1,3 milhão de linhas por mês no banco), até 10 deploys do front por mês. *Cenário 10 vezes
maior:* 200 usuários e 100 sensores.

| Componente | Cenário 1: uso atual | Cenário 2: 10 vezes mais usuários |
|---|---|---|
| Render (API) | **Free: US$ 0.** Hiberna após 15 min sem acesso e a coleta do ThingSpeak para enquanto dorme. Para ficar sempre ligada: Starter, US$ 7/mês | **Standard: US$ 25/mês** (2 GB de RAM, 1 vCPU, sempre ligada) |
| Netlify (front) | **Free: US$ 0** (300 créditos/mês; uso estimado de uns 160) | **Personal: US$ 9/mês** (1.000 créditos e recarga automática, para não pausar o site) |
| Clever Cloud (MySQL) | **Plano compartilhado DEV: gratuito**; sem backup automático, conforme a documentação do provedor | **Plano dedicado: [CONFIRMAR no Price Estimator]**. Referência da tabela oficial de 08/2023: € 5,00/mês (XXS Small Space, 1 GB de disco) |
| GitHub (repositório e Actions) | US$ 0 | US$ 0 |
| **Total** | **US$ 0** (US$ 7 com a API sempre ligada) | **US$ 34 + valor do MySQL dedicado** |

Observações: com 100 sensores o banco cresce uns 2 GB por mês, mais que o plano de 1 GB; no cenário 2 é
preciso escolher um plano maior ou adotar uma política de retenção. No Netlify, cada deploy de produção
consome 15 créditos, e os créditos se somam a 20 por GB de tráfego e 2 por 10.000 requisições.

**Caminho Azure (preparado, não utilizado).** App Service Linux B1: referência de cerca de US$ 13/mês
([CONFIRMAR na calculadora do Azure]); MySQL Flexível B1ms, Static Web Apps (gratuito) e Application
Insights: [CONFIRMAR na calculadora]. Anexe aqui as capturas das calculadoras usadas.

Fontes: render.com/pricing, netlify.com/pricing, docs.netlify.com (como os créditos funcionam),
clever.cloud/pricing e azure.microsoft.com/pricing/calculator.

---

## Como rodar localmente

```bash
# Backend (porta 3000)
cd Backend
cp .env.example .env     # preencha DB_*, JWT_SECRET, ENCRYPTION_KEY e CORS_ORIGINS
npm install
npm run migrate && npm run seed
npm run dev

# Front-end: sirva a pasta Frontend em HTTP (ex.: extensão Live Server na porta 5500)
# e coloque http://localhost:5500 em CORS_ORIGINS.
```

Testes do backend: `npm test` (os testes não precisam de banco; veja o `ci.yml` para as variáveis de teste).

## Verificação em duas etapas (2FA)

No menu **Segurança** o usuário escaneia um QR code no Google Authenticator e confirma com o código de 6
dígitos; a partir daí o login pede o código depois da senha. É TOTP (RFC 6238), o segredo fica
criptografado no banco (AES-256-GCM) e nunca volta pela API. Desativar exige a senha e um código. Se um
usuário perder o celular, o administrador zera o 2FA dele no banco:
`UPDATE usuario SET totp_ativo = FALSE, totp_segredo_enc = NULL WHERE email = '...';`.

## Dados, segurança e acesso

- **Banco gerenciado e backups:** o MySQL é gerenciado pelo Clever Cloud. Nos planos dedicados há backup
  diário com retenção de 7 dias, baixável no painel; o plano gratuito DEV **não** tem backup automático
  [CONFIRMAR o plano usado e ajustar esta frase].
- **Segredos:** senhas, tokens e chaves ficam nos secrets do GitHub e nas variáveis do provedor, nunca no
  código. O repositório só tem o `.env.example`, sem valores reais.
- **Menor privilégio:** a API usa a credencial do banco do próprio add-on, restrita a esse banco (não é
  conta administradora do servidor). O token do Netlify e o Deploy Hook do Render só permitem publicar.
  No Azure, a identidade do pipeline recebe papel só no grupo de recursos. Dentro da aplicação, cada
  perfil acessa apenas o que precisa e o escopo de dados é por propriedade.
- **Aplicação:** senhas com bcrypt, SQL parametrizado, validação de entrada com zod, cabeçalhos do
  Helmet, CORS fechado por padrão e limite de requisições por IP.

## Escalabilidade

- **Vertical:** subir o plano do Render e do banco (mais CPU e memória), sem mudar código.
- **Horizontal:** possível no Render com mais instâncias, mas hoje a API consulta o ThingSpeak por um
  agendador **dentro do processo**; com várias instâncias a consulta seria duplicada. Antes de escalar, o
  agendador precisa virar um worker único ou ganhar uma trava compartilhada. O limite de requisições
  também está em memória e precisaria de um armazenamento compartilhado (Redis).
- **Limites atuais:** plano gratuito do Render hiberna (a coleta para), o banco gratuito é compartilhado
  e sem backup, e o front consome créditos do Netlify a cada deploy.
- **No Azure:** o App Service escala na vertical (B1 para P0v3) e na horizontal (mais instâncias, com
  autoscale nos planos S1 ou superiores), com as mesmas ressalvas sobre o agendador.

## Limitações e próximos passos

- O 2FA não tem códigos de recuperação nem bloqueio de reuso do mesmo código dentro da janela de 30 s.
- Tirar o agendador do ThingSpeak de dentro da API (worker único) para permitir escala horizontal.
- Guardar os segredos do Azure em um Key Vault, com identidade gerenciada, em vez de configurações do app.
- Política de retenção ou agregação das leituras para o banco não crescer sem limite.
