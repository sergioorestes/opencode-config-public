#!/usr/bin/env bash
# Wrapper de `opencode run` que CONFERE se a tarefa terminou de verdade, em vez de confiar
# no exit code (2026-08-26).
#
# POR QUE EXISTE: medido no shakedown do agente `python` (ver
# docs/calibracao-modelos-locais.md, seção "o agente python num arquivo de verdade") — em
# duas tentativas reais e limpas, o `opencode run` travou num tool-call malformado (`grep`
# com `input: {}`) ou não emitiu tool-call nenhum, e NAS DUAS voltou `exit code 0`. Um script
# de automação que confiasse só no código de saída teria marcado as duas como sucesso.
#
# O QUE ELE FAZ: roda `opencode run "$@"` normalmente (stdout/stderr passam direto), pega o
# ID da sessão criada (via `--print-logs`, nível INFO — não precisa de DEBUG), exporta a
# sessão depois de terminar e confere se a ÚLTIMA mensagem é de fato uma conclusão: sem
# `finish` nulo e sem tool-call preso em `status: pending`. Se a checagem falhar, IMPRIME o
# aviso em stderr e sai com código 3 — mesmo que o `opencode run` original tenha saído 0.
#
# USO: opencode-run-safe.sh --agent python --auto "tarefa aqui"
#      (mesmos argumentos de `opencode run`, e o diretório é o cwd de onde você chama isto —
#      igual ao `opencode run` puro)
#
# LIMITAÇÃO CONHECIDA: só sabemos que o `opencode run` original ACHOU que tinha terminado
# (foi por isso que devolveu o terminal). Este script não força o processo a continuar; ele
# só evita que "saiu 0" seja lido como "completou a tarefa", que MEDIDO não é a mesma coisa.

set -u

OPENCODE_BIN="$HOME/.config/opencode/bin/opencode"
RAW="$(mktemp)"
EXPORT_JSON="$(mktemp)"
trap 'rm -f "$RAW" "$EXPORT_JSON"' EXIT

"$OPENCODE_BIN" run --print-logs --log-level INFO "$@" 2> >(tee "$RAW" >&2)
run_exit=$?

sid=$(grep -oE 'message=created id=(ses_[A-Za-z0-9]+)' "$RAW" | head -1 | sed -E 's/.*id=(ses_[A-Za-z0-9]+)/\1/')

if [ -z "$sid" ]; then
    echo "opencode-run-safe: não achei o ID da sessão no log de --print-logs — não dá para confirmar conclusão. Devolvendo o exit code original ($run_exit) sem checagem." >&2
    exit "$run_exit"
fi

"$OPENCODE_BIN" export "$sid" > "$EXPORT_JSON" 2>/dev/null

motivo=$(python3 - "$EXPORT_JSON" <<'PYEOF'
import json, sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

# `opencode export` imprime uma linha "Exporting session: ..." antes do JSON.
brace = text.find("{")
if brace == -1:
    print("sem_json")
    sys.exit()

try:
    data = json.loads(text[brace:])
except Exception:
    print("parse_error")
    sys.exit()

msgs = data.get("messages", [])
if not msgs:
    print("sem_mensagens")
    sys.exit()

last = msgs[-1]
info = last.get("info", {})

if info.get("role") != "assistant":
    # terminou num turno do usuário (raro em `run`) — não é o caso que nos preocupa aqui.
    print("ok")
    sys.exit()

if info.get("finish") is None:
    print("sem_finish")
    sys.exit()

for part in last.get("parts", []):
    if part.get("type") == "tool" and part.get("state", {}).get("status") == "pending":
        print("tool_pending")
        sys.exit()

print("ok")
PYEOF
)

if [ "$motivo" = "ok" ]; then
    exit "$run_exit"
fi

echo "opencode-run-safe: a sessão $sid NÃO terminou de verdade (motivo: $motivo), apesar de o 'opencode run' ter saído $run_exit. Ver 'opencode export $sid' para o detalhe." >&2
exit 3
