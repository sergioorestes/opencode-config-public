#!/usr/bin/env bash
# Roda o `checar-compactacao.py` por timer e avisa SÓ quando o veredito reprova.
#
# POR QUE EXISTE (2026-09-10): o `checar-compactacao.py` é o único detector de resumo copiado
# ou perdido desta máquina, e até aqui só rodava quando alguém digitava. No mesmo dia o
# `compactor_args()` baixou `--presence-penalty` de 1.5 para 0.5 — e o bloco do `ud4xl` no
# `llama-launcher.sh` registra que o laço de saída repetida exigiu as DUAS pontas, "greedy no
# cliente + penalidade inerte no servidor". Ou seja, aquela mudança mexeu de propósito numa das
# condições do laço, e depender de alguém lembrar de conferir é o modo de falha silencioso que
# este repositório passa o tempo todo tentando fechar.
#
# O QUE ELE NÃO FAZ: não muda configuração e não derruba nada. Só lê o `opencode.db` (o script
# abre em modo `ro`) e registra.
#
# UMA VEZ POR ACHADO, não uma por dia: a marca guarda o hash das linhas de falha. Aviso diário
# repetindo o mesmo achado treina o operador a ignorar o log, que é o oposto do objetivo.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="$HOME/.local/share/opencode-plugins"
LOG="$LOG_DIR/compactacao.log"
MARCA="$LOG_DIR/.ultimo-achado-compactacao"
DIAS="${DIAS:-7}"

registrar() {
  mkdir -p "$LOG_DIR"
  printf '%s [compactacao] %s\n' "$(date -Is)" "$*" | tee -a "$LOG"
}

guardas_novas() {
# ── AS GUARDAS NOVAS PRECISAM DE QUEM AS LEIA — 2026-09-16 ──────────────────
# `plugin/guarda-copia-resumo.ts` e `plugin/lista-estagnada.ts` avisam o operador NA HORA, por
# toast, e gravam em log. O toast some com a sessão; o log fica e ninguém abre. Aviso que
# ninguém lê é aviso que não existe — a mesma regra que fez este script nascer.
#
# O QUE CADA CONTAGEM SIGNIFICA:
#   CÓPIA ...... a compactação devolveu o resumo anterior inteiro. Os turnos do meio não foram
#                resumidos; o painel do próximo agente mente sobre eles.
#   catraca .... herança >= 90% sem ser cópia: é o ciclo ANTES da saturação, e é onde ainda dá
#                para agir (ver a escada 37->60->48->68->32->74->84->100 medida em 16/09).
#   estagnada .. sequência que passou de 90 ferramentas sem a lista ser reescrita (6º aviso do
#                `lista-estagnada`). Desde 16/09 a injeção não para mais aos 45, então chegar
#                ao 6º aviso quer dizer que o modelo está atravessando o lembrete, não que ele
#                deixou de existir.
  MARCA_GUARDAS="$LOG_DIR/.ultimo-achado-guardas"
  desde=$(date -d "$DIAS days ago" +%Y-%m-%d 2>/dev/null || echo "0000-00-00")

  # `ses_teste` fica de fora: é o id que a prova de fumaça do `guarda-copia-resumo` usa ao
  # exercitar o plugin com um cliente falso, e ela grava no MESMO log de produção. Sem este
  # filtro, testar a guarda gera um achado de guarda — que é ruído com cara de incidente.
  contar_desde() {  # $1 = arquivo, $2 = padrão
    [ -r "$1" ] || { echo 0; return; }
    awk -v d="$desde" -v pat="$2" '$0 ~ pat && $0 !~ /ses_teste/ { if (substr($0,1,10) >= d) n++ } END { print n+0 }' "$1"
  }

  copias=$(contar_desde "$LOG_DIR/guarda-copia-resumo.log" ": CÓPIA")
  catracas=$(contar_desde "$LOG_DIR/guarda-copia-resumo.log" ": catraca")
  estagnadas=$(contar_desde "$LOG_DIR/lista-estagnada.log" "AVISO \\(([6-9]|[1-9][0-9])º\\)")

  if [ "$copias" -gt 0 ] || [ "$catracas" -gt 0 ] || [ "$estagnadas" -gt 0 ]; then
    achado_guardas="copias=$copias catracas=$catracas listas_estagnadas=$estagnadas"
    hash_guardas=$(printf '%s' "$achado_guardas" | sha1sum | cut -d' ' -f1)
    if [ ! -r "$MARCA_GUARDAS" ] || [ "$(cat "$MARCA_GUARDAS")" != "$hash_guardas" ]; then
      registrar "GUARDAS em $DIAS dia(s): $copias resumo(s) COPIADO(s), $catracas com herança >= 90%, $estagnadas lista(s) estagnada(s) além de 90 ferramentas. Logs: $LOG_DIR/{guarda-copia-resumo,lista-estagnada}.log"
      printf '%s' "$hash_guardas" > "$MARCA_GUARDAS"
    fi
  else
    rm -f "$MARCA_GUARDAS"
  fi
  regime_17_09
}

regime_17_09() {
# ── A PRODUÇÃO NOVA COPIA MENOS? — 2026-09-17 ─────────────────────────────────────────────
# Em 17/09 duas mudanças entraram juntas: o `plugin/resumo-com-achados.ts` (07:06) e o
# desligamento DE FATO do `tamanho-resumo.ts`, que rodava por engano desde 11/09 (07:12). A
# bancada foi encerrada (`docs/catraca-compactacao-20260916.md`) e a pergunta "copia menos?" passou
# a ser medida em produção. Esta função faz a conta que, sem ela, dependeria de alguém lembrar.
#
# CRITÉRIO, o mesmo que produziu a linha de base de 2 cópias em 33 merges: compactações do
# `compactor/qwen35-9b` com texto de 500+ chars, pares consecutivos na mesma sessão, cópia =
# texto idêntico ao resumo anterior. O regime NOVO conta só sessões CRIADAS depois do corte —
# sessão aberta antes roda o código antigo em memória. A linha de base é recalculada aqui com o
# mesmo critério sobre o que veio antes, em vez de ficar escrita como constante.
#
# VEREDITO só com amostra igual à da linha de base (tantos merges quanto ela teve); antes disso
# a linha diz que é cedo. Registra uma vez por mudança de contagem, e o veredito uma vez só.
# NÃO separa o efeito das duas mudanças de 17/09: mede a produção nova contra a antiga.
#
# A JANELA FECHOU EM 2026-09-22 (`FIM_REGIME`), quando o `resumo-com-achados.ts` saiu para
# `plugin-desligado/`. O que ele mediu, sobre 47 merges: 13% de cópia contra 12% do regime
# anterior, e catraca >= 90% em 32% dos merges nos DOIS regimes — nenhum efeito. Sessão criada
# depois do corte roda sem o plugin e é um TERCEIRO regime, fora das duas contas: contá-la como
# "novo" misturaria produção com e sem o plugin no mesmo número.
  local MARCA_REGIME="$LOG_DIR/.regime-17-09-contagem" MARCA_VEREDITO="$LOG_DIR/.regime-17-09-veredito"
  local linha
  linha=$(CORTE_REGIME="${CORTE_REGIME:-2026-09-17T07:12:09}" \
          FIM_REGIME="${FIM_REGIME:-2026-09-22T18:00:00}" python3 - <<'PYREGIME' 2>&1
import json, os, sqlite3
from datetime import datetime
from pathlib import Path
db = Path.home() / ".local/share/opencode/opencode.db"
if not db.exists():
    print("ERRO|opencode.db ausente"); raise SystemExit
corte = datetime.fromisoformat(os.environ["CORTE_REGIME"]).timestamp() * 1000
fim = datetime.fromisoformat(os.environ["FIM_REGIME"]).timestamp() * 1000
c = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
if not c.execute("select 1 from sqlite_master where type = 'table' and name = 'session'").fetchone():
    # banco v2 (OpenCode 2.2.7+, 2026-11-13): não guarda nada da janela de 17-22/09
    print("SEM_V1|"); raise SystemExit
criada = dict(c.execute("select id, time_created from session"))
por = {}
for mid, sid, t, d in c.execute("select id, session_id, time_created, data from message "
                                "where data like '%\"summary\":true%' order by time_created"):
    r = json.loads(d)
    if r.get("mode") != "compaction" or r.get("providerID") != "compactor":
        continue
    txt = "".join(json.loads(p).get("text") or "" for (p,) in c.execute(
        "select data from part where message_id=?", (mid,)) if json.loads(p).get("type") == "text").strip()
    if len(txt) >= 500:
        por.setdefault(sid, []).append((t, txt))
cont = {"antes": [0, 0], "novo": [0, 0]}
for sid, seq in por.items():
    if (criada.get(sid) or 0) >= fim:
        continue  # sessão sem o resumo-com-achados: terceiro regime, fora das duas contas
    nova = (criada.get(sid) or 0) >= corte
    for i in range(1, len(seq)):
        if not nova and seq[i][0] >= corte:
            continue  # sessão antiga compactando depois do corte: código antigo, fora das duas contas
        k = cont["novo" if nova else "antes"]
        k[0] += 1
        k[1] += seq[i][1] == seq[i - 1][1]
(bm, bc), (nm, nc) = cont["antes"], cont["novo"]
print(f"OK|{bm}|{bc}|{nm}|{nc}")
PYREGIME
)
  case "$linha" in
    OK\|*) ;;
    SEM_V1\|*) return ;;
    *) registrar "regime 17/09: a contagem não rodou: $(printf '%s' "$linha" | tail -1)"; return ;;
  esac
  local bm bc nm nc
  IFS='|' read -r _ bm bc nm nc <<< "$linha"
  local estado="$bm|$bc|$nm|$nc"
  if [ "$nm" -ge "$bm" ] && [ "$bm" -gt 0 ]; then
    [ -r "$MARCA_VEREDITO" ] && return
    local txa txn
    txa=$(python3 -c "print(f'{$bc/$bm*100:.1f}')"); txn=$(python3 -c "print(f'{$nc/$nm*100:.1f}')")
    registrar "VEREDITO regime 17/09 (amostra completa): produção NOVA $nc cópia(s) em $nm merges ($txn%) contra ANTIGA $bc em $bm ($txa%). Mede as duas mudanças de 17/09 juntas (resumo-com-achados + tamanho-resumo desligado), não uma delas, e a janela fechou em 22/09 com a saída do resumo-com-achados. Com contagens deste tamanho, diferença de 1-2 cópias não é sinal: leia como tendência. Detalhe: docs/catraca-compactacao-20260916.md."
    mkdir -p "$LOG_DIR"; printf '%s' "$estado" > "$MARCA_VEREDITO"; printf '%s' "$estado" > "$MARCA_REGIME"
    return
  fi
  [ -r "$MARCA_REGIME" ] && [ "$(cat "$MARCA_REGIME")" = "$estado" ] && return
  if [ "$bm" -eq 0 ]; then
    registrar "regime 17/09: SEM linha de base (nenhum merge antes do corte ${CORTE_REGIME:-2026-09-17T07:12:09}); produção nova $nc cópia(s) em $nm merges. Não há contra o que comparar."
    mkdir -p "$LOG_DIR"; printf '%s' "$estado" > "$MARCA_REGIME"
    return
  fi
  registrar "regime 17/09 (amostra INSUFICIENTE, cedo para concluir): produção nova $nc cópia(s) em $nm merges; linha de base antiga $bc em $bm. Veredito quando o novo chegar a $bm merges."
  mkdir -p "$LOG_DIR"; printf '%s' "$estado" > "$MARCA_REGIME"
}

saida=$(python3 "$REPO/checar-compactacao.py" "$DIAS" 2>&1) && status=0 || status=$?

# `status` 0 é veredito limpo. Qualquer outro valor merece o log, mas só o 1 é "o modelo atual
# está copiando ou perdendo resumo" — 2 é banco ausente, e o resto é erro do próprio script.
if [ "$status" -eq 0 ]; then
  rm -f "$MARCA"
  guardas_novas
  exit 0
fi

if [ "$status" -ne 1 ]; then
  registrar "checar-compactacao.py saiu com status $status (não é veredito de qualidade): $(printf '%s' "$saida" | tail -1)"
  guardas_novas
  exit 0
fi

# FILTRO PRÓPRIO, e ele é necessário: o `status 1` do script dispara com QUALQUER linha do
# modelo atual, inclusive "resumo VAZIO sem erro, ÚLTIMA da sessão", que o próprio script
# rotula como "provável encerramento, NÃO perda". Testado na primeira execução deste alerta,
# 2026-09-10: as seis linhas que ele ia gritar eram todas dessa classe benigna. Avisar sobre
# elas é o mesmo erro de contagem que este repositório já corrigiu duas vezes — no campo
# `error` (infraestrutura) e na regra do turno no meio.
#
# O que ATRAVESSA o filtro são os três desfechos que significam resumo ruim de verdade:
# perda de contexto sem recuperação, sha repetido e similaridade acima do limite.
# `TRUNCADO` entrou em 2026-09-10, junto com a checagem que o produz. E o terceiro desfecho
# que significa resumo ruim de verdade, e o mais silencioso dos tres: tem texto, entao nem o
# teste de vazio nem o de copia o pegavam. Sem esta palavra aqui a checagem nova reprovaria
# no `status 1` e o alerta engoliria o achado no proprio filtro.
achado=$(printf '%s\n' "$saida" | grep -F '(ATUAL)' \
  | grep -E 'PERDA DE CONTEXTO|sha REPETIDO|similaridade|TRUNCADO' | sort || true)
if [ -z "$achado" ]; then
  rm -f "$MARCA"
  guardas_novas
  exit 0
fi
hash_novo=$(printf '%s' "$achado" | sha1sum | cut -d' ' -f1)
if [ -r "$MARCA" ] && [ "$(cat "$MARCA")" = "$hash_novo" ]; then
  guardas_novas
  exit 0
fi

registrar "VEREDITO REPROVOU em $DIAS dia(s). Rode \`python3 $REPO/checar-compactacao.py $DIAS\` para o relatório inteiro. O sampler JÁ foi descartado como suspeito: o fatorial de 2026-09-11 mostrou que a cópia de 0,993 aconteceu com \`--presence-penalty\` em 1.5 e que sem ela a similaridade máxima foi 0,083. O suspeito vivo é o \`<prior-summary>\` do pedido — ver a bateria em bin/bench-compactacao/bateria-prior-summary.py."
printf '%s\n' "$achado" | while IFS= read -r linha; do
  [ -z "$linha" ] && continue
  registrar "  $linha"
done
mkdir -p "$LOG_DIR"
printf '%s' "$hash_novo" > "$MARCA"
guardas_novas
