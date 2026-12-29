# MCP do Slack no OpenCode

Servidor oficial remoto `https://mcp.slack.com/mcp`, entrada `mcp.slack` em `opencode.jsonc`.
App próprio do Slack `<APP_ID>` (o servidor não aceita registro dinâmico de cliente).
Credenciais pelo ambiente: `SLACK_MCP_CLIENT_ID` e `SLACK_MCP_CLIENT_SECRET`, porque o repositório fica no GitHub.
Redirect URL fixa: `http://127.0.0.1:19876/mcp/oauth/callback`. Sem `redirectUri`, o `mcp auth` usa porta aleatória e o Slack recusa.

## Estado desde 2026-11-16

**Conectado por padrão** (`"enabled": true`): o servidor sobe em toda sessão, sem `/mcps`. No OpenCode 2.x as tools
de MCP ficam no catálogo do Code Mode (tool `execute`).

**Leitura e escrita.** Aos escopos de leitura somaram-se `chat:write` (mensagem) e `files:write` (arquivo).
Depois da reautenticação, a conexão passou de 14 para 19 tools (log de 2026-11-16 22:05); em 2026-12-29 são 20.

**Envio com confirmação.** A permissão geral é `"*": "allow"`; para o agente não postar sozinho, `permission` põe as tools de envio em `ask`:

```jsonc
"slack_*send*": "ask",
"slack_*schedule*": "ask",
"slack_*upload*": "ask"
```

Os padrões seguem o nome `<servidor>_<tool>` do OpenCode. Se uma tool de envio rodar sem pedir confirmação, acrescente o nome exato dela aqui.

## Ampliar escopo

1. Em api.slack.com, app `<APP_ID>` → **OAuth & Permissions → User Token Scopes**: adicione o escopo e reinstale o app no workspace.
2. Acrescente o escopo em `mcp.slack.oauth.scope`.
3. `opencode mcp auth slack` (login no navegador; o token anterior não ganha escopo novo).
4. Abra uma sessão nova do OpenCode.

O token emitido não traz refresh token (`hasRefreshToken=false`): se expirar ou for revogado, repita o passo 3.

## Verificação

```bash
grep -a 'server=slack' ~/.local/share/opencode/log/opencode.log | tail
# esperado: "mcp connected" server=slack tools=20
bash ~/.config/opencode/bin/conferir-config.sh
```
