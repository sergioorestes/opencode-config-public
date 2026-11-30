#!/usr/bin/env bash
# Amostra em QUE NÚCLEO as threads do compactador (:8010) rodam durante a compactação.
#
# POR QUE EXISTE (2026-09-10): a rodada cronometrada das 23:22 mediu o prefill do 9B a
# 19,82 tok/s, contra 22,6 tok/s da mesma linha de comando em bancada. Um snapshot tirado
# logo depois do `release` mostrou 22 das 23 threads com último núcleo entre 12 e 19 — os
# E-cores deste i7-12700H, 3,5 GHz de teto contra 4,6-4,7 GHz dos P-cores. Snapshot do FIM
# não é amostragem durante o prefill, então isso é indício, não medição. Este script é a
# medição: se confirmar, o passo seguinte é medir `taskset`/`--cpu-mask` fixando P-cores
# contra os 19,82 tok/s.
#
# NÃO PERTURBA: só lê `/proc` e faz uma chamada ao `/slots` por amostra. Não muda afinidade.
#
# SAÍDA: CSV em ~/.local/share/llama-launcher/nucleos-compactor.csv. Uma linha por amostra,
# com quantas threads estavam em P-core e quantas em E-core. O campo `processor` do
# `/proc/PID/task/*/stat` é o ÚLTIMO núcleo em que a thread rodou, não onde ela está agora;
# numa thread ocupada as duas coisas coincidem, numa thread parada o valor fica velho — por
# isso `is_processing` vai junto, e só as linhas com `true` valem para a conclusão.
#
# PARAR: `pkill -f amostra-nucleos-compactor.sh` (o -f aqui casa com a própria linha de quem
# chama; use de outro processo, não de dentro de um wrapper que tenha o nome no argv).
set -uo pipefail

PIDFILE="${PIDFILE:-$HOME/.local/share/llama-launcher/llama-server-compactor.pid}"
CSV="${CSV:-$HOME/.local/share/llama-launcher/nucleos-compactor.csv}"
INTERVALO="${INTERVALO:-10}"
PRIMEIRO_E="${PRIMEIRO_E:-12}"   # cpu0-11 = P-cores (HT), cpu12-19 = E-cores neste 12700H

[[ -s "$CSV" ]] || echo "ts,pid,is_processing,threads,p_cores,e_cores" >> "$CSV"

while true; do
    pid=$(cat "$PIDFILE" 2>/dev/null || true)
    if [[ -n "${pid:-}" && -d "/proc/$pid" ]]; then
        proc=$(curl -s -m 2 "http://127.0.0.1:8010/slots" 2>/dev/null \
            | grep -o '"is_processing":[a-z]*' | head -1 | cut -d: -f2)
        p=0; e=0; n=0
        for t in /proc/"$pid"/task/*/stat; do
            linha=$(cat "$t" 2>/dev/null) || continue
            resto=${linha#*) }                      # o comm vem entre parênteses e pode ter espaço
            # shellcheck disable=SC2086
            set -- $resto                           # campo 39 do stat = 37º daqui em diante
            cpu=${37:-}
            [[ -z "$cpu" ]] && continue
            n=$((n+1))
            if (( cpu >= PRIMEIRO_E )); then e=$((e+1)); else p=$((p+1)); fi
        done
        echo "$(date +%H:%M:%S),$pid,${proc:-?},$n,$p,$e" >> "$CSV"
    fi
    sleep "$INTERVALO"
done
