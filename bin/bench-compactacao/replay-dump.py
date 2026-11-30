#!/usr/bin/env python3
"""Replay do pedido REAL de compactação (`ultima-compactacao.json`) com variantes — 2026-11-23.

Variantes: `exato`, `reforco` (instrução contra cópia no fim), `sem-sistema` (sistema só com a
instrução do plugin, sem o prompt do agente), `ambos`. Compara a saída com o resumo do checkpoint.

Uso: python3 -I replay-dump.py <dump.json> <variante> [porta]
"""
import copy
import json
import re
import sys
import time
import urllib.request
from difflib import SequenceMatcher
from pathlib import Path

LOG = Path.home() / ".local/share/llama-launcher/replay-dump-20261123.log"
DIR = Path.home() / ".cache/bench-compactor-20261123"
REFORCO = (
    "ATENÇÃO — o checkpoint acima é ANTERIOR a toda a conversa que vem depois dele e pode estar "
    "desatualizado. Reescreva Objective, Work State e Next Move a partir do que o usuário pediu e do que o "
    "assistente fez DEPOIS do checkpoint; do checkpoint, mantenha só Requirements, Decisions e contexto que "
    "continuem válidos. Devolver o checkpoint sem mudança é ERRO. Pedidos do usuário posteriores ao "
    "checkpoint, do mais antigo ao mais recente:\n{pedidos}\n\nResponda em Português do Brasil, mantendo os "
    "cabeçalhos `##` do template em inglês.")


def texto(c):
    if isinstance(c, str):
        return c
    return "".join(p.get("text", "") for p in c or [] if isinstance(p, dict))


def variar(corpo, nome):
    c = copy.deepcopy(corpo)
    ms = c["messages"]
    if nome in ("sem-sistema", "ambos"):
        s = texto(ms[0]["content"])
        corte = s.find("Não sacrifique informações necessárias para retomar o trabalho.")
        ms[0] = {"role": "system", "content": s[:corte + len("Não sacrifique informações necessárias para retomar o trabalho.")]}
    if nome in ("reforco", "ambos"):
        pedidos = [texto(m["content"]) for m in ms[2:-1] if m["role"] == "user"]
        lista = "\n".join(f"- «{p.strip()[:500]}»" for p in pedidos) or "- (nenhum)"
        ms[-1] = {"role": "user", "content": texto(ms[-1]["content"]) + "\n\n" + REFORCO.format(pedidos=lista)}
    c.update(stream=False, seed=42)
    c.pop("stream_options", None)
    return c


def main():
    corpo = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    nome = sys.argv[2]
    porta = sys.argv[3] if len(sys.argv) > 3 else "8010"
    ck = texto(corpo["messages"][1]["content"])
    anterior = ck[ck.index("<summary>\n") + 10:ck.index("\n</summary>")]
    req = urllib.request.Request(f"http://127.0.0.1:{porta}/v1/chat/completions",
                                 data=json.dumps(variar(corpo, nome)).encode(),
                                 headers={"Content-Type": "application/json"})
    t0 = time.time()
    dados = json.loads(urllib.request.urlopen(req, timeout=7200).read())
    msg = dados["choices"][0]["message"].get("content") or ""
    tm = dados.get("timings") or {}
    DIR.mkdir(parents=True, exist_ok=True)
    (DIR / f"dump-{nome}.md").write_text(msg, encoding="utf-8")
    obj = next((l for l in msg.split("\n")[1:4] if l.strip()), "")
    linha = (f"{time.strftime('%FT%T')} [{nome}] prompt={tm.get('prompt_n')} "
             f"prefill={tm.get('prompt_per_second', 0):.0f}t/s gerados={tm.get('predicted_n')} "
             f"decode={tm.get('predicted_per_second', 0):.2f}t/s parede={time.time() - t0:.0f}s "
             f"identico={msg == anterior} sim_anterior={SequenceMatcher(None, anterior, msg).ratio():.3f} "
             f"ingles={bool(re.search(r'^- [A-Z][a-z]+ (the|to|and) ', msg, re.M))} objective={obj[:110]!r}")
    print(linha, flush=True)
    with open(LOG, "a") as f:
        f.write(linha + "\n")


if __name__ == "__main__":
    main()
