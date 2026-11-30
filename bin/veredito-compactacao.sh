#!/usr/bin/env bash
# Escreve UMA linha de veredito de DESEMPENHO por compactação concluída, e cala.
#
# POR QUE EXISTE (2026-09-11): em 2026-09-10 entraram três mudanças que só se verificam numa
# compactação real — a thread condicional do `compactor_threads`, o corte de 3.685 tokens do
# `AGENTS.md` do repositório e a convenção do vigia. Todas foram aplicadas DEPOIS da última
# compactação, então nenhuma tem medição. Colher isso à mão exige estar olhando no momento
# certo: a compactação dura ~15 min, o compactador é derrubado 5 min depois pelo reaper, e o
# `/slots` some com ele.
#
# O QUE ELE NÃO FAZ: não muda configuração, não sobe nem derruba nada, não avisa. Só lê o log
# do compactador, o log do launcher e o CSV do amostrador de núcleo, e escreve uma linha.
# Quem avisa sobre QUALIDADE do resumo é o `avisa-compactacao.sh`, que é outro eixo.
#
# A MARCA guarda quantas compactações já foram reportadas. Na primeira execução ela reporta a
# ÚLTIMA concluída — serve de autoteste do parser contra dado real — e daí em diante só as novas.
set -uo pipefail

LOG="${LOG:-$HOME/.local/share/llama-launcher/llama-server-compactor.log}"
CSV="${CSV:-$HOME/.local/share/llama-launcher/nucleos-compactor.csv}"
SAIDA_DIR="$HOME/.local/share/opencode-plugins"
SAIDA="$SAIDA_DIR/veredito-compactacao.log"
MARCA="$SAIDA_DIR/.veredito-compactacao-marca"

mkdir -p "$SAIDA_DIR"
[[ -r "$LOG" ]] || exit 0

# Cada compactação concluída deixa um trio `prompt eval time` / `eval time` / `total time`.
total=$(grep -c "total time =" "$LOG" || true)
(( total == 0 )) && exit 0

marca=$(cat "$MARCA" 2>/dev/null || echo "")
if [[ -z "$marca" ]]; then marca=$(( total - 1 )); fi
(( marca >= total )) && exit 0

for (( i = marca + 1; i <= total; i++ )); do
    # `grep -n` PURO: com `-A 0` o GNU grep intercala linhas `--` entre trechos não
    # contíguos, e o i-ésimo item da saída deixa de ser a i-ésima ocorrência. Custou um
    # veredito errado no autoteste (leu 7.053 tokens de prefill onde eram 12.540).
    bloco=$(grep -n "total time =" "$LOG" | sed -n "${i}p" | cut -d: -f1)
    [[ -z "$bloco" ]] && continue

    pe=$(sed -n "$(( bloco - 2 )),${bloco}p" "$LOG" | grep "prompt eval time" | tail -1)
    ev=$(sed -n "$(( bloco - 2 )),${bloco}p" "$LOG" | grep -E "^\S+ I slot print_timing.*\beval time =" | grep -v "prompt eval" | tail -1)
    tt=$(sed -n "${bloco}p" "$LOG")

    pe_tok=$(grep -oP 'prompt eval time =\s+\K[0-9.]+' <<<"$pe")
    pe_n=$(grep -oP 'prompt eval time =\s+[0-9.]+ ms /\s+\K[0-9]+' <<<"$pe")
    pe_tps=$(grep -oP 'prompt eval time.*?,\s+\K[0-9.]+(?= tokens per second)' <<<"$pe")
    ev_n=$(grep -oP '\beval time =\s+[0-9.]+ ms /\s+\K[0-9]+' <<<"$ev")
    ev_tps=$(grep -oP '\beval time.*?,\s+\K[0-9.]+(?= tokens per second)' <<<"$ev")
    tt_ms=$(grep -oP 'total time =\s+\K[0-9.]+' <<<"$tt")

    [[ -z "${tt_ms:-}" ]] && continue
    tt_min=$(awk -v ms="$tt_ms" 'BEGIN{printf "%.1f", ms/60000}')

    # Qual par de thread a regra escolheu na subida mais recente do compactador.
    # SEM `-u llama-launcher.service`: quem escreve essa linha é o subshell que atende o
    # `POST /start/compactor`, e ele sai do cgroup da unidade, então o journal da UNIDADE não
    # o contém. Filtrar pelo prefixo do próprio launcher no journal do usuário acha.
    thr=$(journalctl --user --since "3 hours ago" -o cat 2>/dev/null \
          | grep "llama-launcher compactor threads" | tail -1 \
          | grep -oP 'compactor threads \K\S+ \(.*\)' || true)

    # Em que núcleos ele rodou, contando só as amostras com o slot OCUPADO.
    nuc=$(awk -F, 'NR>1 && $3=="true" {p+=$5; e+=$6; n++} END{ if(n) printf "P=%.0f%% E=%.0f%% (%d amostras)", 100*p/(p+e), 100*e/(p+e), n; else print "sem amostra com slot ocupado" }' "$CSV" 2>/dev/null || echo "sem CSV")

    # ── A ENTRADA ENCOSTOU NO TETO? — 2026-09-16 ────────────────────────────
    # O `limit.input` do compactor subiu de 31.744 para 40.960 em 16/09 para matar o
    # `ContextOverflowError` que deixava resumo VAZIO. A troca foi deliberada — "resumo
    # perdido" por "resumo lento" —, mas o lento tem um teto que ninguém mediu ainda: a
    # 22,6 tok/s de prefill (perfil 4/4), 40.960 tokens são ~30 min de sessão parada; a
    # 41,5 (perfil 10/20), ~16 min. Este aviso existe para que o dia em que isso acontecer
    # apareça na linha do veredito, e não seja descoberto pelo operador esperando.
    # 80% do teto (32.768) é o gatilho: acima disso a próxima compactação pode encostar.
    # SE APARECER, o ajuste NÃO é subir a janela de novo — é antecipar o gatilho
    # (`preserve_recent_tokens`), para a compactação acontecer antes de o payload inchar.
    aviso_teto=""
    if [[ -n "${pe_n:-}" ]] && (( pe_n >= 32768 )); then
        aviso_teto=$(awk -v n="$pe_n" -v tps="${pe_tps:-22.6}" 'BEGIN{printf " | ATENÇÃO: entrada a %.0f%% do teto de 40.960 (%.0f min só de prefill)", 100*n/40960, n/tps/60}')
    fi

    printf '%s | prefill %s tok em %ss = %s tok/s | geração %s tok a %s tok/s | total %s min | threads %s | núcleos %s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" \
        "${pe_n:-?}" "$(awk -v ms="${pe_tok:-0}" 'BEGIN{printf "%.0f", ms/1000}')" "${pe_tps:-?}" \
        "${ev_n:-?}" "${ev_tps:-?}" "$tt_min" \
        "${thr:-desconhecido}" "$nuc$aviso_teto" >> "$SAIDA"
done

echo "$total" > "$MARCA"
