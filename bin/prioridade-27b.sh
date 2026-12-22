#!/usr/bin/env bash
# Pausa o compactor (:8010) enquanto o 27B (:8009) calcula — prioridade à sessão interativa.
set -uo pipefail

DIR="${DIR_LAUNCHER:-$HOME/.local/share/llama-launcher}"
PID_FILE="$DIR/llama-server-compactor.pid"
INTERVALO="${INTERVALO:-1}"
pausado=""

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') INFO prioridade-27b $*" >&2; }
ocupado() { curl -s -m 2 "http://127.0.0.1:$1/slots" 2>/dev/null | grep -q '"is_processing":true'; }
# pidfile sobrevive ao reboot: o PID pode ser hoje de outro programa
pid_compactor() {
    local pid
    pid=$(cat "$PID_FILE" 2>/dev/null) && [[ -n "$pid" ]] || return 1
    tr '\0' ' ' 2>/dev/null < "/proc/$pid/cmdline" | grep -q 'llama-server' || return 1
    echo "$pid"
}
# compactação em segundo plano da sessão que ocupa o 27B: pausar só adia o próprio resumo
mesma_sessao() {
    local a b
    a=$(cat "$DIR/dono-27b" 2>/dev/null) && b=$(cat "$DIR/dono-compactor" 2>/dev/null) && [[ -n "$a" && "$a" == "$b" ]]
}
retoma() {
    [[ -z "$pausado" ]] && return
    kill -CONT "$pausado" 2>/dev/null
    log "retomado PID $pausado"
    pausado=""
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

trap retoma EXIT
trap 'exit 0' INT TERM

# vigia morto com o compactor parado o deixaria congelado — destrava na subida
pid=$(pid_compactor) && kill -CONT "$pid" 2>/dev/null

log "no ar (intervalo ${INTERVALO}s)"
while true; do
    if ocupado 8009 && mesma_sessao; then
        retoma
    elif ocupado 8009; then
        if [[ -z "$pausado" ]]; then
            if pid=$(pid_compactor) && ocupado 8010 && kill -STOP "$pid" 2>/dev/null; then
                pausado=$pid
                log "pausado PID $pid (27B calculando)"
            fi
        fi
    else
        retoma
    fi
    sleep "$INTERVALO"
done
