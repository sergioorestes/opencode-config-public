#!/usr/bin/env bash
# Derruba o `llama-server` do perfil `compactor` (:8010) depois de um período de inatividade.
#
# POR QUE EXISTE (2026-09-10): o desenho do perfil `compactor` se justifica por ser SOB
# DEMANDA — "44% das sessões do 27B nunca compactam (52 de 119 em 30 dias), então o servidor
# não fica de pé à toa". O comentário do `plugin/llama-launcher.ts` afirmava que ele "é
# derrubado pelo `/stop/compactor`", mas NÃO EXISTE chamada a essa rota em lugar nenhum do
# plugin — só a afirmação. Medido no dia: o processo ficou residente com 7,2 GB de RSS numa
# máquina com 228 MB livres e 3,7 GB de swap em uso. O custo que o argumento do "sob demanda"
# dizia evitar estava sendo pago em silêncio.
#
# A PREMISSA DOS 30 MINUTOS CAIU — 2026-09-10. O parágrafo anterior dizia que a residência
# "é o que faz o cache de prompt PAGAR", que compactações da mesma sessão "compartilham quase
# todo o prefixo", e que por isso o teardown imediato jogaria fora o reaproveitamento. As três
# afirmações eram raciocínio, não medição, e a medição desmente:
#
#   /slots do :8010 ............ n_prompt_tokens_cache: 0
#   llama-server-compactor.log . as CINCO compactações prefillam o prompt INTEIRO
#
# Inclusive as três da mesma sessão `ses_f76c22fea…`, servidas pela MESMA instância — tasks 0,
# 27 e 30, com `prompt eval` de 22.076, 18.772 e 21.602 tokens, o tamanho cheio em todas. O
# motivo é do OpenCode: o pedido leva os turnos que `SessionCompaction.select` escolhe, e essa
# janela DESLIZA, então o prefixo comum a partir da posição zero muda a cada ciclo. Não há
# cache a preservar, e o `--cache-ram 0` do perfil no `llama-launcher.sh` tira o teto ocioso.
#
# O QUE A RESIDÊNCIA CUSTA, medido no mesmo dia: swap 16.203 de 16.383 MiB (99% cheio), com o
# compactor em 7,64 GiB de VmSwap e o 27B em 4,52 GiB. Um 9B recém-subido faz 45,3 tok/s de
# prefill; o de produção, mesma linha de comando e memória em swap, faz 33,6.
#
# DE ONDE VÊM OS 5 MINUTOS: o gasto que a folga anterior protegia não existe, então o teto cai
# para o que o relógio ainda precisa cobrir — uma passada ociosa de granularidade do timer
# (2 min) mais margem. O pior caso de residência sai de ~35 min para ~7. O 9B é chamado uma vez
# a cada 44-68 turnos (`opencode.db`), então na prática ele passa a estar fora do ar quase todo
# o tempo de trabalho, que é quando o 27B precisa da RAM. O custo é o cold start de ~20 s
# medido na subida, contra os 10+ min da compactação em si: 3% de sobrecarga.
# Ajustar por env: `IDLE_MIN=45 reaper-compactor.sh`.
#
# O QUE ELE NÃO FAZ: não sobe nada. Quem sobe é o `POST /start/compactor` do launcher,
# disparado pelo gancho do plugin quando o agente `compaction` aparece. Este script só desce.
set -euo pipefail

PORTA_COMPACTOR="${PORTA_COMPACTOR:-8010}"
LAUNCHER="${LAUNCHER:-http://127.0.0.1:8011}"
IDLE_MIN="${IDLE_MIN:-5}"
MARCA="$HOME/.local/share/llama-launcher/compactor-ultimo-uso"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') INFO reaper-compactor $*" >&2; }

# Servidor fora do ar: nada a derrubar, e a marca não deve sobreviver ao processo — senão a
# próxima subida herda um relógio velho e é derrubada antes de ser usada.
if ! curl -fsS -m 3 "http://127.0.0.1:${PORTA_COMPACTOR}/health" >/dev/null 2>&1; then
    rm -f "$MARCA"
    exit 0
fi

mkdir -p "$(dirname "$MARCA")"

# `/slots` fora do ar ou ilegível conta como OCUPADO, de propósito: guarda que derruba
# servidor por não saber medir é pior que a folga de memória que ela compra.
# Durante o PREFILL isso é o caso NORMAL, não a exceção: o llama-server só atende o `/slots`
# entre um ubatch e outro (2048 tokens, ~100 s em CPU), o `-m 3` estoura e o log do compactor
# ganha um `stop: cancel task, id_task = N` a cada passada do timer. É este curl desistindo,
# não a compactação — a `task 0` segue (medido em 2026-09-23: ids 3, 6, 9, 12 cancelados a
# cada ~2 min com o prefill avançando de 7% a 45% sem interrupção).
ocupado=$(curl -fsS -m 3 "http://127.0.0.1:${PORTA_COMPACTOR}/slots" 2>/dev/null \
    | python3 -c 'import sys,json;print("sim" if any(s.get("is_processing") for s in json.load(sys.stdin)) else "nao")' 2>/dev/null \
    || echo sim)

if [ "$ocupado" = sim ]; then
    touch "$MARCA"
    exit 0
fi

# Primeira passada ociosa: começa a contar agora em vez de derrubar na hora.
if [ ! -e "$MARCA" ]; then
    touch "$MARCA"
    exit 0
fi

idade=$(( $(date +%s) - $(stat -c %Y "$MARCA") ))
if [ "$idade" -ge $(( IDLE_MIN * 60 )) ]; then
    log "compactor ocioso há ${idade}s (teto ${IDLE_MIN}min) — derrubando via ${LAUNCHER}/stop/compactor"
    curl -fsS -m 15 -X POST "${LAUNCHER}/stop/compactor" >&2 || log "falha ao chamar /stop/compactor"
    rm -f "$MARCA"
fi
