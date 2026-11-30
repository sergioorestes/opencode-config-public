#!/usr/bin/env bash
# Amostra temperatura, frequência e thermal throttle da CPU ENQUANTO o compactador (:8010) gera.
#
# POR QUE EXISTE (2026-09-25): a geração do 9B variou de 1,0 a 6,8 tok/s entre compactações
# parecidas, e 93–96% do tempo de compactação é geração. Na bancada de 25/09 (backend de
# produção, máquina sem outra carga) a CPU bateu 100 °C e o contador de throttle subiu 48k
# eventos em 26 min, com perfil `balanced` e governor `powersave`. Isso é indício de que o
# calor explica a variação, não prova: faltava ver as compactações REAIS. Este script é essa
# medição; cruze o CSV com as linhas `eval time` do `llama-server-compactor.log`.
#
# O CALOR SOZINHO JÁ FOI DESCARTADO na mesma noite: `balanced` contra `performance`, n=2 cada,
# deu 5,25/5,73 contra 5,56/5,62 tok/s, com 80–90 °C e throttle ativo nos dois. A máquina
# ociosa gera a ~5,5 tok/s; os 1,0–2,3 de produção precisam de outra causa. Por isso a coluna
# `ud4xl_processando`: se o 27B (:8009) gera junto com o compactor, os dois disputam a banda de
# memória, e as linhas lentas devem coincidir com `true` ali.
#
# DISPUTA CONFIRMADA EM BANCADA, mesma noite (backend de produção, head real, 300 tokens):
# 27B parado 5,07 / 5,28 tok/s; 27B gerando junto 1,96 / 1,97 tok/s. É a faixa lenta de
# produção. O que este amostrador ainda responde é QUANTAS compactações reais caem nessa
# disputa; se forem a maioria, o conserto é o compactor não gerar enquanto o 27B gera.
# Dados em ~/.local/share/llama-launcher/termica-20260925/disputa.out.
#
# NÃO PERTURBA: só lê `/proc`, `/sys` e `sensors`, e faz até duas chamadas locais ao `/slots` por amostra.
# Fora de compactação não grava nada.
#
# SAÍDA: CSV em ~/.local/share/llama-launcher/termica-compactor.csv. `throttle_delta` é quantos
# eventos de throttle de núcleo aconteceram desde a amostra anterior (soma de todos os núcleos).
#
# RODA COMO SERVIÇO: `systemd/amostra-termica-compactor.service` (symlink em
# `~/.config/systemd/user/`, habilitado). Parar: `systemctl --user disable --now
# amostra-termica-compactor.service`. Não use `pkill -f` de dentro de um shell cujo argv tenha
# o nome do script: ele derruba o próprio shell (aconteceu em 25/09).
set -uo pipefail

CSV="${CSV:-$HOME/.local/share/llama-launcher/termica-compactor.csv}"
INTERVALO="${INTERVALO:-10}"
PORTA="${PORTA:-8010}"

[[ -s "$CSV" ]] || echo "data,hora,perfil,mhz_med,temp_pkg,throttle_delta,ud4xl_processando" >> "$CSV"

throttle() { cat /sys/devices/system/cpu/cpu*/thermal_throttle/core_throttle_count 2>/dev/null | paste -sd+ | bc; }
anterior=$(throttle)

while true; do
    sleep "$INTERVALO"
    atual=$(throttle)
    proc=$(curl -s -m 2 "http://127.0.0.1:$PORTA/slots" 2>/dev/null \
        | grep -o '"is_processing":[a-z]*' | head -1 | cut -d: -f2)
    if [[ "${proc:-}" == true ]]; then
        mhz=$(awk '/MHz/{s+=$4;n++}END{printf "%.0f",s/n}' /proc/cpuinfo)
        temp=$(sensors 2>/dev/null | grep -m1 "Package id 0" | awk '{print $4}' | tr -d '+°C')
        ud4xl=$(curl -s -m 2 "http://127.0.0.1:8009/slots" 2>/dev/null \
            | grep -o '"is_processing":[a-z]*' | head -1 | cut -d: -f2)
        echo "$(date +%F),$(date +%T),$(powerprofilesctl get 2>/dev/null),$mhz,${temp:-?},$((atual - anterior)),${ud4xl:-?}" >> "$CSV"
    fi
    anterior=$atual
done
