#!/usr/bin/env bash
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
LAUNCHER="$REPO/llama-launcher.sh"

funcao=$(sed -n '/^compactor_threads() {/,/^}/p' "$LAUNCHER")
[[ -n "$funcao" ]] || { echo "compactor_threads não encontrada" >&2; exit 1; }

rodar() {
    local slots="$1" override="${2:-}" vigia="${3:-inativo}"
    FUNCAO="$funcao" SLOTS="$slots" COMPACTOR_THREADS="$override" VIGIA="$vigia" bash -c '
        pgrep() { printf "1\n"; }
        systemctl() { [[ "$VIGIA" == ativo ]]; }
        curl() {
            [[ "$SLOTS" != __FALHA__ ]] || return 1
            printf "%s\n" "$SLOTS"
        }
        log() { :; }
        eval "$FUNCAO"
        compactor_threads
    '
}

assert_igual() {
    local esperado="$1" obtido="$2" caso="$3"
    if [[ "$obtido" != "$esperado" ]]; then
        printf 'FALHOU: %s: esperado <%s>, obtido <%s>\n' "$caso" "$esperado" "$obtido" >&2
        return 1
    fi
}

assert_igual "10 20" "$(rodar '[{"id":0,"is_processing":false}]')" \
    "27B ocioso preserva o perfil rápido do compactador"
assert_igual "4 4" "$(rodar '[{"id":0,"is_processing":true}]')" \
    "27B ocupado protege sua banda de memória"
assert_igual "4 4" "$(rodar '__FALHA__')" \
    "falha ao consultar slots escolhe o perfil conservador"
assert_igual "6 8" "$(rodar '[{"id":0,"is_processing":true}]' '6 8')" \
    "override explícito continua tendo precedência"
assert_igual "10 20" "$(rodar '[{"id":0,"is_processing":true}]' '' ativo)" \
    "vigia prioridade-27b ativo dispensa o perfil defensivo"
assert_igual "4 4" "$(rodar '__FALHA__' '' ativo)" \
    "sonda de slots indisponível segue conservadora mesmo com o vigia"

echo "ok: seleção condicional de threads do compactador"

# `reavaliar_compactor` (2026-10-07): a compactação sobe o perfil de uma instância que nasceu
# com menos threads, e nunca rebaixa nem derruba quem está ocupado. Saída = o que foi chamado.
reavaliar=$(sed -n '/^reavaliar_compactor() {/,/^}/p' "$LAUNCHER")
[[ -n "$reavaliar" ]] || { echo "reavaliar_compactor não encontrada" >&2; exit 1; }

reavaliar() {
    local rodando="$1" atual="$2" desejado="$3" ocupado="$4" parada="${5:-}"
    FUNCAO="$reavaliar" RODANDO="$rodando" ATUAL="$atual" DESEJADO="$desejado" OCUPADO="$ocupado" PARADA="$parada" bash -c '
        COMPACTOR_PID=/dev/null COMPACTOR_LOG=/dev/null
        reconciliar_pidfile() { :; }
        is_running() { [[ "$RODANDO" == sim ]]; }
        threads_em_uso() { echo "$ATUAL"; }
        compactor_threads() { echo "${COMPACTOR_THREADS:-$DESEJADO}"; }
        compactor_threads_para_compactacao() { compactor_threads; }
        compactor_args() { echo "args:$(compactor_threads)"; }
        curl() { [[ "$OCUPADO" == sim ]] && echo "[{\"is_processing\":true}]" || echo "[{\"is_processing\":false}]"; }
        # O stdout do `stop_model` É LIDO desde 24/10 — `still_running` aborta o reinício em
        # vez de cair num `start_model` que responderia `already_running` com a porta morta.
        stop_model() { printf "stop;" >&2; [[ -z "$PARADA" ]] || printf "%s" "$PARADA"; }
        start_model() { printf "start(%s)" "$4"; }
        log() { :; }
        eval "$FUNCAO"
        reavaliar_compactor
    ' 2>&1
}

assert_igual "stop;start(args:10 20)" "$(reavaliar sim '4 4' '10 20' nao)" \
    "instância 4/4 ociosa sobe para 10/20 na compactação"
assert_igual '{"status":"already_running","model":"compactor","threads":"10 20"}' \
    "$(reavaliar sim '10 20' '4 4' nao)" "nunca rebaixa: 10/20 com o 27B ocupado fica"
assert_igual '{"status":"already_running","model":"compactor","threads":"4 4"}' \
    "$(reavaliar sim '4 4' '4 4' nao)" "mesmo perfil não reinicia"
assert_igual '{"status":"busy","model":"compactor","threads":"4 4"}' \
    "$(reavaliar sim '4 4' '10 20' sim)" "ocupado não é derrubado"
assert_igual "start(args:10 20)" "$(reavaliar nao '' '10 20' nao)" \
    "parado sobe direto com o perfil decidido"
assert_igual '{"status":"already_running","model":"compactor","threads":""}' \
    "$(reavaliar sim '' '10 20' nao)" "cmdline ilegível não reinicia às cegas"

# STOP QUE FALHA NÃO VIRA START (2026-10-24). Era o terceiro elo do travamento: com o
# `>/dev/null` original, `still_running` sumia e o `start_model` seguinte devolvia
# `already_running` — HTTP 200 sem ninguém escutando na :8010.
assert_igual 'stop;{"status":"still_running","model":"compactor","pid":999,"hint":"ignorou SIGTERM; confira antes de forcar"}' \
    "$(reavaliar sim '4 4' '10 20' nao '{"status":"still_running","model":"compactor","pid":999,"hint":"ignorou SIGTERM; confira antes de forcar"}')" \
    "stop que não derrubou aborta o reinício e devolve o erro, sem chamar start"
assert_igual "stop;start(args:10 20)" \
    "$(reavaliar sim '4 4' '10 20' nao '{"status":"killed","model":"compactor","pid":999}')" \
    "stop que escalou para SIGKILL é sucesso e o start segue"

echo "ok: reavaliação dos threads na compactação"

# `vram_free_mib` (2026-10-08): o `nvidia-smi` escreve a falha do NVML no STDOUT, então o
# `2>/dev/null` não a filtra. Às 10:52 o apt trocou o driver sem reboot, a função devolveu
# "Failed to initialize NVML: ...", o `(( free >= ... ))` do `compactor_args` abortou em
# `set -u` e o `start_model` rodou `setsid` sem comando — :8010 nunca subiu.
vram=$(sed -n '/^vram_free_mib() {/,/^}/p' "$LAUNCHER")
[[ -n "$vram" ]] || { echo "vram_free_mib não encontrada" >&2; exit 1; }

vram_free() {
    FUNCAO="$vram" SAIDA="$1" STATUS="$2" bash -c '
        set -uo pipefail
        nvidia-smi() { printf "%s\n" "$SAIDA"; return "$STATUS"; }
        eval "$FUNCAO"
        vram_free_mib
    '
}

assert_igual "11234" "$(vram_free '11234' 0)" "número do nvidia-smi passa"
assert_igual "" "$(vram_free $'Failed to initialize NVML: Driver/library version mismatch\nNVML library version: 595.99' 18)" \
    "falha do NVML vira vazio, não texto"

echo "ok: vram_free_mib só devolve número"

# A cauda do turno anterior pode terminar antes do despacho da compactação.
selecao=$(sed -n '/^compactor_threads_para_compactacao() {/,/^}/p' "$LAUNCHER")
selecionar() {
    FUNCAO="$selecao" PERFIL_INICIAL="$1" PERFIL_FINAL="$2" COMPACTOR_THREADS="${3:-}" bash -c '
        perfil="$PERFIL_INICIAL"
        compactor_threads() { echo "${COMPACTOR_THREADS:-$perfil}"; }
        sleep() { printf "espera;" >&2; perfil="$PERFIL_FINAL"; }
        eval "$FUNCAO"
        compactor_threads_para_compactacao
    ' 2>&1
}
assert_igual "10 20" "$(selecionar '10 20' '10 20')" "ocioso não adiciona espera"
assert_igual "espera;10 20" "$(selecionar '4 4' '10 20')" "cauda encerrada promove antes do despacho"
assert_igual "espera;espera;espera;4 4" "$(selecionar '4 4' '4 4')" "concorrência persistente mantém proteção com espera limitada"
assert_igual "4 4" "$(selecionar '4 4' '10 20' '4 4')" "override não espera nem muda"
echo "ok: espera limitada pela cauda do turno do 27B"

# ── ZUMBI SEM LISTEN — 2026-10-24 ──────────────────────────────────────────────
# Regressão do travamento de 24/10: processo VIVO com o LISTEN já fechado fazia o pidfile
# mentir `running`, e a compactação ia para uma porta morta. Detalhe no cabeçalho de
# `stop_model`, no `llama-launcher.sh`.
zumbi=$(sed -n '/^zumbi_sem_listen() {/,/^}/p' "$LAUNCHER")
[[ -n "$zumbi" ]] || { echo "zumbi_sem_listen não encontrada" >&2; exit 1; }

eh_zumbi() {
    FUNCAO="$zumbi" LISTEN="$1" IDADE="$2" EH_LLAMA="${3:-sim}" bash -c '
        ZUMBI_IDADE_MIN_S=90
        pid_na_porta() { [[ -n "$LISTEN" ]] && printf "%s\n" "$LISTEN"; return 0; }
        e_llama_server() { [[ "$EH_LLAMA" == sim ]]; }
        ps() { [[ "$IDADE" == __SEM__ ]] || printf "   %s\n" "$IDADE"; }
        eval "$FUNCAO"
        pf=$(mktemp); printf 1234 > "$pf"
        if zumbi_sem_listen "$pf" 8010; then echo zumbi; else echo vivo; fi
        rm -f "$pf"
    '
}

assert_igual "vivo"  "$(eh_zumbi 1234 3600)"   "porta com LISTEN nunca é zumbi, qualquer que seja a idade"
assert_igual "vivo"  "$(eh_zumbi '' 12)"       "vivo sem LISTEN dentro da carga do modelo (12,9 s medidos) não é zumbi"
assert_igual "zumbi" "$(eh_zumbi '' 90)"       "o piso é inclusivo"
assert_igual "zumbi" "$(eh_zumbi '' 400)"      "vivo sem LISTEN além do piso é teardown travado"
assert_igual "vivo"  "$(eh_zumbi '' __SEM__)"  "idade ilegível não autoriza SIGKILL"
assert_igual "vivo"  "$(eh_zumbi '' 400 nao)"  "PID reciclado por processo alheio nunca leva SIGKILL"
echo "ok: zumbi_sem_listen distingue teardown travado de subida em curso"

# `reconciliar_pidfile` precisa LIMPAR o zumbi, não só reportá-lo: enquanto o pidfile existe,
# `start_model` responde `already_running` e não sobe servidor nenhum.
reconc=$(sed -n '/^reconciliar_pidfile() {/,/^}/p' "$LAUNCHER")
[[ -n "$reconc" ]] || { echo "reconciliar_pidfile não encontrada" >&2; exit 1; }

reconciliar() {
    FUNCAO="$reconc" EH_ZUMBI="$1" bash -c '
        pf=$(mktemp); printf 4321 > "$pf"
        ZUMBI_IDADE_MIN_S=90
        is_running() { [[ -f "$pf" ]]; }
        zumbi_sem_listen() { [[ "$EH_ZUMBI" == sim ]]; }
        pid_na_porta() { :; }
        e_llama_server() { :; }
        log() { :; }
        kill() { printf "kill[%s]\n" "$*"; }
        eval "$FUNCAO"
        reconciliar_pidfile "$pf" 8010 && echo "rc=0" || echo "rc=1"
        [[ -f "$pf" ]] && echo "pidfile=ficou" || echo "pidfile=removido"
        rm -f "$pf"
    '
}

assert_igual "$(printf 'kill[-9 4321]\nrc=1\npidfile=removido')" "$(reconciliar sim)" \
    "zumbi leva SIGKILL e o pidfile é removido, liberando o próximo start"
assert_igual "$(printf 'rc=0\npidfile=ficou')" "$(reconciliar nao)" \
    "servidor saudável não é tocado"
echo "ok: reconciliar_pidfile limpa o zumbi e preserva o servidor vivo"

# `stop_model`: a escalada para SIGKILL acontece SÓ com o LISTEN fechado. Com a porta ainda
# escutando, a saída continua sendo `still_running` — a decisão de forçar é do operador.
stopf=$(sed -n '/^stop_model() {/,/^}/p' "$LAUNCHER")
[[ -n "$stopf" ]] || { echo "stop_model não encontrada" >&2; exit 1; }

parar() {
    FUNCAO="$stopf" LISTEN="$1" bash -c '
        pf=$(mktemp); printf 999 > "$pf"
        reconciliar_pidfile() { :; }
        is_running() { [[ -f "$pf" ]]; }
        pid_na_porta() { [[ -n "$LISTEN" ]] && printf "%s\n" "$LISTEN"; return 0; }
        log() { :; }
        sleep() { :; }
        morto=0
        # Processo que ACEITA o TERM e não morre — o deadlock de saída medido em 24/10.
        kill() {
            case "$1" in
                -0) (( morto == 0 )) ;;
                -9) morto=1 ;;
                *)  : ;;
            esac
        }
        eval "$FUNCAO"
        stop_model compactor "$pf" 8010
        printf "\n"
        [[ -f "$pf" ]] && echo "pidfile=ficou" || echo "pidfile=removido"
        rm -f "$pf"
    '
}

assert_igual "$(printf '{"status":"killed","model":"compactor","pid":999}\npidfile=removido')" \
    "$(parar '')" "TERM ignorado + LISTEN fechado escala para SIGKILL"
assert_igual "pidfile=ficou" "$(parar 999 | tail -1)" \
    "TERM ignorado com a porta ainda escutando NÃO é forçado"
assert_igual '"status":"still_running"' \
    "$(parar 999 | head -1 | grep -o '"status":"still_running"')" \
    "e a saída segue sendo still_running, para o operador decidir"
echo "ok: stop_model escala para SIGKILL apenas quando o LISTEN já caiu"

is_run=$(sed -n '/^is_running() {/,/^}/p;/^e_llama_server() {/,/^}/p' "$LAUNCHER")
[[ "$is_run" == *is_running* && "$is_run" == *e_llama_server* ]] || { echo "is_running/e_llama_server não encontradas" >&2; exit 1; }

vivo_como() {
    FUNCAO="$is_run" NOME="$1" bash -c '
        pf=$(mktemp)
        (exec -a "$NOME" sleep 30) & pid=$!
        trap "kill $pid 2>/dev/null; rm -f $pf" EXIT
        sleep 0.2
        echo "$pid" > "$pf"
        eval "$FUNCAO"
        is_running "$pf" && echo sim || echo nao
    ' 2>/dev/null
}

assert_igual "sim" "$(vivo_como llama-server)" "llama-server vivo conta como rodando"
assert_igual "nao" "$(vivo_como slack)" "PID reciclado por outro programa não conta como rodando"
echo "ok: is_running rejeita PID reciclado"
