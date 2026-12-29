# MCP do WhatsApp no OpenCode

Servidor local [BrOrlandi/whatsapp-mcp-local](https://github.com/BrOrlandi/whatsapp-mcp-local) v1.10.2 (MIT),
sobre o cliente não oficial [`wacli`](https://github.com/openclaw/wacli) 0.31.0. Entrada `mcp.whatsapp` em
`opencode.jsonc`, conectada por padrão desde 2026-12-29.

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
  "enabled": true
}
```

**Use `{file:}`, não `{env:}`.** A primeira versão lia o token de uma variável carregada pelo `.bashrc`.
Terminal e `opencode serve --service` abertos antes da mudança não tinham a variável, e a conexão falhava com
`needs_auth` e HTTP 401. Com o arquivo, as sessões abertas reconectaram sozinhas. `opencode mcp auth whatsapp`
não se aplica: o servidor usa token fixo, sem OAuth.

## Permissões

O servidor tem 41 tools; o OpenCode expõe 13. Tudo é negado e só o necessário volta, porque vale a última
regra que casa:

```jsonc
"whatsapp_*": "deny",
"whatsapp_list_*": "allow",
"whatsapp_search_messages": "allow",
"whatsapp_get_chat_messages": "allow",
"whatsapp_get_message_context": "allow",
"whatsapp_download_media": "allow",
"whatsapp_transcribe_audio": "allow",
"whatsapp_send_text_message": "ask",
"whatsapp_send_media_message": "ask"
```

Apagar mensagem, administrar grupo e marcar como lida ficam bloqueados. Tool nova do servidor nasce negada.

**O filtro não é isolamento.** Ele vale para as tools do MCP. Um agente com `bash` liberado consegue ler o
token e chamar o servidor pelo terminal, sem passar pelo `ask`. Mensagem recebida é texto de terceiros e pode
trazer instrução maliciosa: confira destinatário e texto antes de aprovar um envio. Para uso frequente, prefira
um agente sem `bash`.

## Verificação

```bash
whatsapp-mcp status
grep -a 'server=whatsapp' ~/.local/share/opencode/log/opencode.log | tail
# esperado: "mcp connected" server=whatsapp tools=41
```

O log conta as tools do servidor (41), não as liberadas (13). O `-a` é necessário: o log tem trecho binário e,
sem ele, o `grep` para no meio. `opencode mcp list` não serve de prova: responde "No MCP servers configured" com
servidores conectados.

Validado em 2026-12-29 com o OpenCode 2.7.0: 401 sem token e 200 com token; o catálogo do Code Mode lista as 13
tools; `delete_message` responde `Unknown tool`. O envio com confirmação ainda não foi exercitado.

## Atualizar e remover

```bash
whatsapp-mcp update              # baixa, confere o sha256 e reinicia o serviço
whatsapp-mcp logout              # desconecta a conta deste computador
whatsapp-mcp service uninstall   # remove o serviço
```
