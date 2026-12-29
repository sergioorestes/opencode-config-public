# MCP do WhatsApp no OpenCode

Servidor local [BrOrlandi/whatsapp-mcp-local](https://github.com/BrOrlandi/whatsapp-mcp-local) v1.10.2 (MIT),
sobre o cliente não oficial [`wacli`](https://github.com/openclaw/wacli) 0.31.0. Entrada `mcp.whatsapp` em
`opencode.jsonc`, **desconectada por padrão**: habilite em /mcps quando for usar o agente `whatsapp`.

Não existe API oficial para conta pessoal: a conta pode ser desconectada ou restringida pelo WhatsApp.
Evite envio em massa. O computador precisa estar ligado para receber mensagens.

## Instalação

O `install.sh` do projeto não usa sudo e confere o sha256 dos dois binários.

```bash
curl -fsSLO https://raw.githubusercontent.com/BrOrlandi/whatsapp-mcp-local/main/install.sh
less install.sh && bash install.sh
whatsapp-mcp pair        # QR no terminal; o painel em http://127.0.0.1:47821/ mostra o mesmo código
whatsapp-mcp token new   # exige Authorization: Bearer no /mcp
```

| O quê | Onde |
|---|---|
| Binários | `~/.local/bin/whatsapp-mcp` e `~/.local/bin/wacli` |
| Serviço | `whatsapp-mcp.service` (systemd do usuário), só em `127.0.0.1:47821` |
| Token | `~/.whatsapp-mcp/token` (`0600`) |
| Sessão e mensagens | `~/.local/state/wacli/` (`0700`), em SQLite sem criptografia própria |

Nada disso entra no git.

## Entrada no OpenCode

```jsonc
"whatsapp": {
  "type": "remote",
  "url": "http://127.0.0.1:47821/mcp",
  "oauth": false,
  "headers": { "Authorization": "Bearer {file:~/.whatsapp-mcp/token}" },
  "enabled": false
}
```

**Use `{file:}`, não `{env:}`.** A primeira versão lia o token de uma variável carregada pelo `.bashrc`.
Terminal e `opencode serve --service` abertos antes da mudança não tinham a variável, e a conexão falhava com
`needs_auth` e HTTP 401. Com o arquivo, as sessões abertas reconectaram sozinhas. `opencode mcp auth whatsapp`
não se aplica: o servidor usa token fixo, sem OAuth.

## Permissões globais (padrão Slack)

As tools do WhatsApp seguem o mesmo padrão do Slack: leitura livre, escrita pede confirmação. No `opencode.jsonc`:

```jsonc
// WhatsApp: padrão Slack — leitura livre, envio/mídia/áudio pedem confirmação
"whatsapp_*send*": "ask",
"whatsapp_download_media": "ask",
"whatsapp_transcribe_audio": "ask"
```

As demais tools (listagem, busca, leitura de mensagens) caem no `"*": "allow"` global — qualquer sessão com o MCP
habilitado pode ler conversas.

## Agente `whatsapp`

O agente `agents/whatsapp.md` mantém sandbox própria e replica o padrão:

```yaml
"*": deny
"whatsapp_list_*": allow
"whatsapp_search_messages": allow
"whatsapp_get_chat_messages": allow
"whatsapp_get_message_context": allow
"whatsapp_download_media": ask
"whatsapp_transcribe_audio": ask
"whatsapp_send_text_message": ask
"whatsapp_send_media_message": ask
```

Uso: `opencode --agent whatsapp`, ou Tab na sessão, e habilite o servidor em /mcps. Sem isso o agente abre sem
nenhuma tool. O `whatsapp-mcp.service` é independente: segue no ar e recebendo mensagens com o MCP desligado.

- **Sem shell, arquivos ou web.** Mensagem recebida é texto de terceiros e pode trazer instrução maliciosa. Quem a
  lê não consegue ler o token nem rodar comando, e só manda algo para fora por envio confirmado. O `execute` do Code Mode também é negado,
  porque oferece `fetch`; sem ele, as tools chegam diretas, com o schema em todo turno.
- **`mode: primary`.** Outro agente, com shell, não consegue delegar a ele.
- **27B local.** As mensagens não saem da máquina. Um alias pago (`oc-claude-*`) ou a troca de modelo na TUI manda o
  que for lido para a nuvem. O título da sessão usa o `small_model` (Haiku) em qualquer caso.
- Apagar mensagem, administrar grupo e marcar como lida ficam bloqueados. Tool nova do servidor nasce negada.

**O que isso não cobre.** Um agente com shell ainda alcança o token e o `/api/chats`, que responde sem token com o
nome e a última mensagem das conversas recentes. Confira destinatário e texto antes de aprovar um envio.

## Verificação

```bash
whatsapp-mcp status
grep -a 'server=whatsapp' ~/.local/share/opencode/log/opencode.log | tail
# depois de habilitar em /mcps: "mcp connected" server=whatsapp tools=41
```

O log conta as tools do servidor (41), não as do agente (13). O `-a` é necessário: o log tem trecho binário e,
sem ele, o `grep` para no meio. `opencode mcp list` não serve de prova: responde "No MCP servers configured" com
servidores conectados.

Validado em 2026-12-29 com o OpenCode 2.7.0: 401 sem token e 200 com token; nas regras resolvidas
(`opencode api GET /api/agent`) só o agente `whatsapp` recebe as tools, e nele shell, leitura, edição, `execute` e web
ficam em `deny`; no `build`, a busca do catálogo por `whatsapp` volta vazia. O envio sem confirmação é recusado antes de
chegar ao servidor. Ao iniciar, `GET /api/mcp` mostra `whatsapp` como `disabled`; conectar e desconectar sob demanda funciona.

## Atualizar e remover

```bash
whatsapp-mcp update              # baixa, confere o sha256 e reinicia o serviço
whatsapp-mcp logout              # desconecta a conta deste computador
whatsapp-mcp service uninstall   # remove o serviço
```
