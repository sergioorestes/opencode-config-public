# MCP do Visual Paradigm no OpenCode

Visual Paradigm **Community Edition 18.1**, instalado sem sudo em `~/Visual_Paradigm_CE_18.1`
(instalador oficial em modo silencioso, `-q -dir`). O atalho do menu está na categoria
`Development` (menu Programming do ArcMenu).

Plugin MCP: [NetscapeNav/visual-paradigm-mcp-plugin](https://github.com/NetscapeNav/visual-paradigm-mcp-plugin)
v0.4.2 (Apache 2.0), compilado do fonte com `mvn -Dvp.home=$HOME/Visual_Paradigm_CE_18.1 clean package`
(37 testes passando) e copiado para `~/.config/VisualParadigm/plugins/visual-paradigm-mcp-plugin/`.
O plugin roda no Java 11 do próprio Visual Paradigm e não tem dependência de terceiros.

## Entrada no OpenCode

```jsonc
"vp": {"type": "remote", "url": "http://127.0.0.1:8931/mcp", "enabled": false},
```

**Desativado por padrão**; habilite em /mcps, com o Visual Paradigm já aberto.
Dois motivos: o servidor só existe enquanto o Visual Paradigm está aberto (ligado com ele fechado,
a conexão falha em toda sessão), e as **26 tools** passam da folga de schema dos modelos locais.
A chave é curta porque o nome entra como prefixo: as tools aparecem como `vp_vp_get_project_info`,
`vp_vp_build_diagram` etc.

No Claude Code o mesmo servidor está registrado como `visual-paradigm` (escopo de usuário).

## Segurança

Escuta só em `127.0.0.1:8931` e recusa `Origin` de página que não seja local (DNS rebinding).
Sem autenticação: qualquer processo local fala com ele enquanto o Visual Paradigm está aberto.
Não executa comando no sistema nem acessa a rede; salvar projeto e exportar imagem gravam no
caminho que o cliente pedir.

## Validações

O plugin leva ~2 min para subir depois de abrir o Visual Paradigm; o `~/.config/VisualParadigm/vp.log`
registra `MCP server listening on http://127.0.0.1:8931/mcp (26 tools)`.
`initialize` respondido como `visual-paradigm` 0.4.2; `claude mcp list` mostra ✔ Connected.
No OpenCode, confira pelo sidebar da sessão ou por `grep -a 'server=vp'` no `opencode.log`: no 2.7.0 o
`opencode mcp list` responde "No MCP servers configured" mesmo com servidores conectados.
