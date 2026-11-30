#!/usr/bin/env bash
# Extrai o bloco `mcpServers` de cada `.claude.json` para um arquivo VERSIONÁVEL dentro do
# respectivo config dir do Claude Code.
#
# POR QUE EXISTE (2026-09-10). O `.claude.json` é o arquivo que quebrou em 2026-09-09 — o
# caminho do `codebase-memory-mcp` apontando para um binário apagado, um dia inteiro de
# sessões subindo com ENOENT —, mas ele NÃO pode ser versionado: são ~60 KB de estado
# volátil que muda a cada sessão, com campos sensíveis (`customApiKeyResponses`) e o
# histórico de projetos junto. Versionar daria ruído a cada diff e arrastaria o que não deve
# sair daqui.
#
# A parte que precisa de reversão é só o `mcpServers`: meia dúzia de linhas que alguém edita
# à mão e cuja quebra é silenciosa. Este script a destaca num arquivo próprio.
#
# Saída DETERMINÍSTICA (chaves ordenadas, indentação fixa): sem isso o diff viraria ruído de
# ordenação e o arquivo perderia a serventia.
#
# Rode depois de mexer em servidor MCP. O `conferir-config.sh` avisa quando o retrato está
# atrás do `.claude.json`.
set -u
falhou=0
for cdir in "$HOME/.claude" "$HOME/.claude-work" "$HOME/.claude-personal"; do
  [ -d "$cdir" ] || continue
  if [ "$cdir" = "$HOME/.claude" ]; then cjson="$HOME/.claude.json"; else cjson="$cdir/.claude.json"; fi
  [ -f "$cjson" ] || continue
  CJSON="$cjson" DEST="$cdir/mcp-servers.json" python3 - <<'PY' || falhou=1
import json, os
cjson, dest = os.environ["CJSON"], os.environ["DEST"]
d = json.load(open(cjson))
saida = {"_origem": os.path.basename(cjson), "mcpServers": d.get("mcpServers") or {}}
porprojeto = {k: v["mcpServers"] for k, v in (d.get("projects") or {}).items()
              if isinstance(v, dict) and v.get("mcpServers")}
if porprojeto:
    saida["projectMcpServers"] = porprojeto
novo = json.dumps(saida, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
antigo = open(dest).read() if os.path.exists(dest) else None
if novo != antigo:
    open(dest, "w").write(novo)
    print(f"snapshot-mcp-servers: atualizado {dest}")
else:
    print(f"snapshot-mcp-servers: {dest} ja estava em dia")
PY
done
exit "$falhou"
