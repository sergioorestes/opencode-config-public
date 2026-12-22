#!/usr/bin/env bash
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DIR_LAUNCHER=$(mktemp -d)
trap 'rm -rf "$DIR_LAUNCHER"' EXIT
export DIR_LAUNCHER
# shellcheck source=../bin/prioridade-27b.sh
source "$REPO/bin/prioridade-27b.sh"

caso() {
    local esperado="$1" a="$2" b="$3" nome="$4" obtido
    rm -f "$DIR_LAUNCHER/dono-27b" "$DIR_LAUNCHER/dono-compactor"
    [[ "$a" == - ]] || printf '%s' "$a" > "$DIR_LAUNCHER/dono-27b"
    [[ "$b" == - ]] || printf '%s' "$b" > "$DIR_LAUNCHER/dono-compactor"
    mesma_sessao && obtido=sim || obtido=nao
    [[ "$obtido" == "$esperado" ]] || { echo "FALHOU: $nome: esperado $esperado, obtido $obtido" >&2; exit 1; }
}

caso sim ses_a ses_a "mesma sessão no 27B e no compactor não pausa"
caso nao ses_a ses_b "sessões diferentes pausam"
caso nao - ses_a "sem dono do 27B pausa como antes"
caso nao ses_a - "sem dono do compactor pausa como antes"
caso nao "" "" "donos vazios não contam como mesma sessão"

echo "ok: prioridade-27b só cede à compactação da própria sessão"

pid_como() {
    local pid
    (exec -a "$1" sleep 30) & pid=$!
    sleep 0.2
    echo "$pid" > "$PID_FILE"
    [[ "$(pid_compactor)" == "$pid" ]] && echo sim || echo nao
    kill "$pid" 2>/dev/null
}

[[ "$(pid_como llama-server 2>/dev/null)" == sim ]] || { echo "FALHOU: llama-server do pidfile deve ser aceito" >&2; exit 1; }
[[ "$(pid_como slack 2>/dev/null)" == nao ]] || { echo "FALHOU: PID reciclado não pode receber sinal" >&2; exit 1; }
rm -f "$PID_FILE"
[[ -z "$(pid_compactor)" ]] || { echo "FALHOU: sem pidfile não há PID" >&2; exit 1; }
echo "ok: prioridade-27b não sinaliza PID reciclado"
