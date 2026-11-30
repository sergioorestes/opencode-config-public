#!/usr/bin/env bash
# Mede o PEDÁGIO POR IDA ao llama-server local — a métrica que a regra "UMA IDA AO SERVIDOR
# CUSTA UM TURNO INTEIRO" (item (7) do `dotnet`, (8) do `typescript`, (10) do `python`)
# existe para baixar. Rode ANTES e DEPOIS de mexer nos prompts e compare os dois relatórios.
#
# POR QUE ESTE SCRIPT EXISTE: a regra entrou em 2026-09-04 como HIPÓTESE. O baseline daquele
# dia está em `docs/baseline-idas-20260904.txt`. Sem ele, a próxima pessoa não tem contra o
# que comparar — os logs são reescritos e a medição custa horas de máquina para refazer.
#
# O QUE CADA NÚMERO SIGNIFICA:
#   decode          — geração pura. É 78% do relógio e NENHUM prompt o move; só troca de
#                     modelo move. Serve de controle: se mudar entre duas rodadas, o
#                     ambiente mudou e a comparação das outras métricas não vale.
#   pedágio por ida — `prompt eval` com poucos tokens novos. É restauração de estado KV,
#                     não processamento. É o custo que agrupar chamadas evita.
#   LCP x LRU       — acerto e erro do prompt cache. LRU alto = reprefill de ~34 s. Se subir
#                     depois de uma mudança, a mudança quebrou o prefixo e piorou tudo.
#   idas por sessão — a métrica ALVO. É ela que a regra deve baixar.
set -euo pipefail

LLAMA_LOG="${1:-$HOME/.local/share/llama-launcher/llama-server-ud4xl.log}"
OC_LOG="${2:-$HOME/.local/share/opencode/log/opencode.log}"

[ -r "$LLAMA_LOG" ] || { echo "medir-idas: não li $LLAMA_LOG" >&2; exit 1; }
[ -r "$OC_LOG" ]    || { echo "medir-idas: não li $OC_LOG" >&2; exit 1; }

echo "medir-idas — $(date +%Y-%m-%d\ %H:%M)"
echo "llama-server: $LLAMA_LOG ($(wc -c < "$LLAMA_LOG") bytes)"
echo "opencode:     $OC_LOG ($(wc -c < "$OC_LOG") bytes)"
echo

python3 - "$LLAMA_LOG" "$OC_LOG" <<'PY'
import re, sys, statistics as st
from collections import defaultdict

llama, oc = sys.argv[1], sys.argv[2]

peval, pn, dev, dn, tot, sel_rows, sel = [], [], [], [], [], [], None
for line in open(llama, errors="ignore"):
    m = re.search(r"selected slot by (LCP similarity|LRU)", line)
    if m:
        sel = m.group(1); continue
    m = re.search(r"prompt eval time =\s+([\d.]+) ms /\s+(\d+) tokens", line)
    if m:
        peval.append(float(m.group(1))); pn.append(int(m.group(2)))
        if sel: sel_rows.append((sel, int(m.group(2)), float(m.group(1)))); sel = None
        continue
    m = re.search(r"\beval time =\s+([\d.]+) ms /\s+(\d+) tokens", line)
    if m and "prompt" not in line:
        dev.append(float(m.group(1))); dn.append(int(m.group(2))); continue
    m = re.search(r"total time =\s+([\d.]+) ms", line)
    if m: tot.append(float(m.group(1)))

print("== RELÓGIO (acumulado no log) ==")
print(f"requests ....... {len(tot)}")
if tot:
    print(f"prompt eval .... {sum(peval)/1000:9.0f} s ({100*sum(peval)/sum(tot):4.1f}%)  {sum(pn):>10} tok  {1000*sum(pn)/sum(peval):6.1f} tok/s")
    print(f"decode ......... {sum(dev)/1000:9.0f} s ({100*sum(dev)/sum(tot):4.1f}%)  {sum(dn):>10} tok  {1000*sum(dn)/sum(dev):6.2f} tok/s   <- controle")
    print(f"total .......... {sum(tot)/1000:9.0f} s")
k = 100
if len(tot) >= k:
    print(f"últimos {k} ..... decode {1000*sum(dn[-k:])/sum(dev[-k:]):.2f} tok/s | prompt {1000*sum(pn[-k:])/sum(peval[-k:]):.1f} tok/s | {sum(tot[-k:])/1000/k:.1f} s/request")

print("\n== PEDÁGIO POR IDA (prompt eval por tamanho, últimos 2000) ==")
for lo, hi, nome in ((0,50,"<=50 tok"),(51,200,"51-200"),(201,600,"201-600"),(601,2000,"601-2000"),(2001,10**9,">2000")):
    v = [ms for n, ms in zip(pn[-2000:], peval[-2000:]) if lo <= n <= hi]
    if v: print(f"  {nome:9s} n={len(v):4d}  mediana {st.median(v):8.0f} ms   min {min(v):7.0f} ms")

print("\n== PROMPT CACHE (últimos 2000) ==")
for tipo in ("LCP similarity", "LRU"):
    linhas = [(n, ms) for t, n, ms in sel_rows[-2000:] if t == tipo]
    if not linhas: continue
    print(f"  {tipo:15s} n={len(linhas):4d}")
    for lo, hi, nome in ((0,50,"<=50 tok"),(51,600,"51-600"),(601,10**9,">600")):
        v = [ms for n, ms in linhas if lo <= n <= hi]
        if v: print(f"     {nome:9s} n={len(v):4d}  mediana {st.median(v):8.0f} ms")
tipos = [t for t, _, _ in sel_rows]
if tipos:
    lcp = tipos.count("LCP similarity")
    print(f"  acerto ......... {lcp} LCP / {len(tipos)-lcp} LRU  ({100*lcp/len(tipos):.1f}%)")

# O agente de uma sessão é o PRIMEIRO que a abre. Não use o último: `compaction` e `title`
# rodam no fim e sobrescreveriam o rótulo — foi o defeito que este baseline pegou em 04/09,
# quando a sessão `typescript` de 143 passos saiu marcada como `compaction`.
# LIMITE CONHECIDO: sessão que troca de agente com Tab fica no PRIMEIRO. Nenhum critério
# acerta esse caso — a sessão é mista de verdade. Não é problema para o antes/depois, que
# usa o mesmo critério dos dois lados, mas é problema para ler um agente isolado.
AUXILIARES = {"compaction", "title", "summary"}
print("\n== IDAS POR SESSÃO (métrica ALVO — opencode) ==")
passos, agente = defaultdict(int), {}
for line in open(oc, errors="ignore"):
    m = re.search(r"message=loop session\.id=(\S+) step=(\d+)", line)
    if m: passos[m.group(1)] = max(passos[m.group(1)], int(m.group(2)))
    m = re.search(r"message=stream .*session\.id=(\S+).*agent=(\S+)", line)
    if m and m.group(1) not in agente: agente[m.group(1)] = m.group(2)

primarias = [(s, n) for s, n in passos.items() if agente.get(s) not in AUXILIARES]
for s, n in primarias[-15:]:
    print(f"  {s:34s} agent={agente.get(s,'?'):12s} passos={n}")

por_agente = defaultdict(list)
for s, n in primarias: por_agente[agente.get(s, "?")].append(n)
print("\n  por agente (todas as sessões primárias do log):")
for ag in sorted(por_agente):
    v = por_agente[ag]
    print(f"    {ag:12s} n={len(v):3d}  mediana {st.median(v):5.0f} | média {sum(v)/len(v):6.1f} | máx {max(v):4d}")
aux = [(agente.get(s), n) for s, n in passos.items() if agente.get(s) in AUXILIARES]
if aux:
    print(f"\n  (fora da conta: {len(aux)} sessões auxiliares — {', '.join(sorted(set(a for a, _ in aux)))})")
PY
