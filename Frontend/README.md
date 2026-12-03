# CLIMORA — Front-end

Front-end em **HTML + CSS + JavaScript puro**, com cada tecnologia em arquivos separados.

## Como abrir
Sirva a pasta por HTTP (por exemplo, com a extensão Live Server do VS Code) e abra `index.html`.
O login integrado à API não funciona abrindo o arquivo diretamente como `file://`.
Os gráficos usam Chart.js via CDN, então é preciso internet.

## Estrutura
```
index.html              Redireciona para o login
login/                  login.html · login.css · login.js (com o passo do código 2FA)
cadastro/               cadastro.html · cadastro.css · cadastro.js
dashboard/              dashboard.html · dashboard.css · dashboard.js
sensores/               sensores.html · sensores.css · sensores.js
previsoes/              previsoes.html · previsoes.css · previsoes.js
alertas/                alertas.html · alertas.css · alertas.js
relatorios/             relatorios.html · relatorios.css · relatorios.js
admin/                  admin.html · admin.css · admin.js
seguranca/              seguranca.html · seguranca.css · seguranca.js (ativar e desativar o 2FA)
shared/css/             base.css, layout.css, components.css (usados por várias telas)
shared/js/              auth.js, layout.js, charts-theme.js (usados por várias telas)
```
Cada tela tem o seu `.css` só com os estilos exclusivos dela; o que é comum fica em `shared/`.

## Autenticação
O login usa `POST /api/autenticacao/login`; as páginas protegidas validam o token em
`GET /api/autenticacao/eu`. As permissões de interface correspondem aos perfis `PRODUTOR`, `ANALISTA` e `ADMIN`
retornados pelo backend. Produtor e Analista acessam previsões e os dados climáticos das
Propriedades vinculadas; Analista e `ADMIN` também podem calibrar os pesos e limiares globais do modelo
na tela de previsões. Somente `ADMIN` enxerga administração e relatórios.

A URL da API é escolhida pelo host (veja [Ambientes](#ambientes-desenvolvimento-e-produção)). Sirva o front em HTTP e configure `CORS_ORIGINS` no backend com a origem exata do servidor local, por exemplo: `http://localhost:5500,http://127.0.0.1:5500`. O usuário deve existir no banco do backend.

## Integração com o back-end
- `shared/js/auth.js` centraliza as chamadas autenticadas e a URL base da API.
- O dashboard usa `/painel`, `/leituras/:idSensor/thingspeak`, `/frutas`, `/previsoes`, `/mercado` e `/alertas`. Para o clima, exibe apenas canais ThingSpeak configurados e não substitui falhas por leituras demonstrativas.
- A tela de alertas lista os registros de `/alertas` e marca como lidos por `PATCH /alertas/:id/lido`.
- A tela de sensores consulta `/leituras/:idSensor/thingspeak`, mostra todo o histórico disponível (mesmo quando a última leitura é antiga), estatísticas de temperatura e umidade e os campos de máxima, mínima e média. Cadastros sem canal permanecem visíveis, identificados como demonstração, sem misturar seus dados ao histórico real. A tela de previsões consulta `/previsoes/historico` (requer a migração RF10 do backend).
- A tela de previsões carrega resultados atuais por `/previsoes?limit=100` e registra uma previsão para a cultura selecionada por `POST /previsoes`. O histórico persistido ainda depende da migração RF10.
- Analistas e administradores calibram o peso de clima e os limiares de recomendação por `GET/PUT /previsoes/configuracao`; a configuração é global e afeta as previsões futuras, sem reescrever o histórico.
- A tela de relatórios consulta `/relatorios/seguranca?dias=7|30|90` e `/relatorios/qualidade` (somente `ADMIN`), exporta auditorias em CSV e baixa o XML por `/relatorios/qualidade/junit`. A instância do backend precisa ter `test-results.xml` na raiz; gere/atualize com `npm run test:report`. O artefato do GitHub Actions continua disponível na execução do workflow.
- A tela de administração lista, cria, edita e ativa/desativa usuários por `/usuarios` (somente `ADMIN`); os perfis disponíveis são `PRODUTOR`, `ANALISTA` e `ADMIN`.
- O gráfico de exportação apresenta o índice de demanda disponível na API; o backend não expõe volume de remessas.
- As demais telas ainda contêm dados demonstrativos e serão integradas requisito por requisito.
- Não coloque as chaves do ThingSpeak no front (RNF02).

## Tema claro / escuro
Tudo está em `shared/js/theme.js` (lógica, botão sol/lua e CSS do tema claro).
- Basta incluir `<script src="../shared/js/theme.js"></script>` no `<head>`, depois dos `<link>` de CSS.
- A escolha é salva no navegador (`localStorage`); na primeira visita segue o tema do sistema.
- Os gráficos (Chart.js) mudam de cor ao alternar — ver `charts-theme.js`.
- Para ajustar as cores do tema claro, edite o bloco `:root[data-theme="light"]` dentro do `theme.js`.

## Verificação em duas etapas (2FA)
- **Ativar:** em **Segurança** (menu lateral), o usuário clica em *Ativar*, escaneia o QR code no Google
  Authenticator e confirma com o código de 6 dígitos. A tela é `seguranca/seguranca.html`.
- **Login:** com o 2FA ativo, depois de e-mail e senha corretos a tela de login pede o código do app
  (a API responde `requer2fa` e o token só é entregue depois do código certo).
- **Desativar:** na mesma tela, com a senha atual e um código válido.

## Ambientes (desenvolvimento e produção)
O front é estático e não usa arquivo `.env`: a API certa é escolhida pelo endereço em que a página está aberta.

| Ambiente | Onde roda | API usada | Configuração no backend |
|---|---|---|---|
| Desenvolvimento | `localhost` ou `127.0.0.1` (ex.: Live Server na porta 5500) | `http://localhost:3000/api` | `CORS_ORIGINS=http://localhost:5500,http://127.0.0.1:5500` |
| Produção | Netlify | `https://temperaturapi.onrender.com/api` | `CORS_ORIGINS` = URL exata do site no Netlify |

A escolha fica em `shared/js/auth.js` (`API_BASE_URL`) e em `cadastro/cadastro.js` (`API_URL`).
Se a API mudar de endereço, esses são os dois únicos lugares a editar.

## Publicação
O front é estático e publicado no **Netlify** pela pasta `Frontend`, sem etapa de build, conforme o
`netlify.toml` na raiz do repositório. O deploy é automático: quando o CI passa na `main` e algo em
`Frontend/` mudou, o workflow `deploy.yml` publica com o Netlify CLI. Como criar o site, os secrets
necessários e onde ver os logs estão no [README da raiz](../README.md) (seções 4, 5 e 7).

## Segurança
- Nenhuma chave ou segredo fica no front (RNF02): as chaves do ThingSpeak e do banco existem só no backend.
- O token JWT é guardado no navegador e expira conforme o backend; a validação real de permissões é
  sempre feita pela API, o front só esconde o que o perfil não pode usar.
- O acesso é por HTTPS (Netlify) e o `netlify.toml` define cabeçalhos de segurança
  (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`).

## Verificação
O front não tem rota de saúde própria. Para saber se o sistema está de pé, abra
`<URL-da-API>/api/health`: deve responder `{"ok": true, "banco": "ok", ...}`. Se o banco estiver fora,
responde 503.

