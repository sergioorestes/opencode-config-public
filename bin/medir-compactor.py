#!/usr/bin/env python3
"""Mede a velocidade do compactor (:8010) lendo o log do llama-server.

Somente leitura. Criado em 2026-09-23, quando a troca do Q4_K_M pelo IQ4_XS
(commit anterior) foi feita sem bancada e a única forma de comparar os dois passou a ser
o `print_timing` que o próprio servidor grava por pedido.

Agrupa por GGUF carregado e janela (`n_ctx_slot`), porque são as duas coisas que
mudam a velocidade entre boots. Para cada grupo imprime prefill e decode em
tok/s, na forma AGREGADA (tokens somados / tempo somado, que pesa pedido grande
como ele pesa no relógio) e na MEDIANA (que não deixa um pedido sob contenção
arrastar o grupo inteiro).

O MESMO ARQUIVO PODE SER DOIS MODELOS (2026-09-24): o Q4_K_M do Ollama (até 22/09) e o
oficial da Unsloth (desde 24/09) carregam pelo MESMO caminho, e o log não diz de onde veio o
GGUF. Cada grupo imprime o período dos seus boots (linha `wall-clock` do launcher), e
`--desde AAAA-MM-DD` descarta os boots anteriores — boot sem `wall-clock` fica de fora.

O que ele NÃO separa: contenção com o 27B e a fila do `--parallel 1`. O log só
tem tempo relativo ao boot, então não dá para cruzar com o relógio. Uma janela
ruim (22/09, antes de um commit anterior) derrubou o Q4_K_M para 8-17 tok/s de prefill, e
comparar contra ela faz qualquer modelo parecer melhor. Use `--detalhe` e olhe
os pedidos um a um antes de concluir.

Uso:
    python3 ~/.config/opencode/bin/medir-compactor.py [--detalhe] [--min-entrada N] [--desde AAAA-MM-DD]
"""
import argparse
import re
import statistics
from collections import defaultdict
from pathlib import Path

LOG = Path.home() / ".local/share/llama-launcher/llama-server-compactor.log"

RE_BOOT = re.compile(r"=== wall-clock (\S+) \| start compactor ===")
RE_MODELO = re.compile(r"load_model: loading model '.*/([^/']+)'")
RE_CTX = re.compile(r"n_ctx_slot = (\d+)")
RE_PREFILL = re.compile(r"prompt eval time = +([\d.]+) ms / +(\d+) tokens")
RE_DECODE = re.compile(r"\s eval time = +([\d.]+) ms / +(\d+) tokens")
RE_TOTAL = re.compile(r"total time = +([\d.]+) ms")


def ler_boots(caminho):
    boots = []
    atual = None
    quando = None
    for linha in caminho.read_text(errors="replace").splitlines():
        if (m := RE_BOOT.search(linha)):
            quando = m.group(1)[:10]
            continue
        m = RE_MODELO.search(linha)
        if m:
            atual = {"modelo": m.group(1), "ctx": None, "quando": quando, "pedidos": []}
            quando = None
            boots.append(atual)
            continue
        if atual is None:
            continue
        if (m := RE_CTX.search(linha)):
            atual["ctx"] = int(m.group(1))
        elif (m := RE_PREFILL.search(linha)):
            atual["pedidos"].append({"pp_ms": float(m.group(1)), "pp_n": int(m.group(2))})
        elif "prompt" not in linha and (m := RE_DECODE.search(linha)) and atual["pedidos"]:
            atual["pedidos"][-1].update(tg_ms=float(m.group(1)), tg_n=int(m.group(2)))
        elif (m := RE_TOTAL.search(linha)) and atual["pedidos"]:
            atual["pedidos"][-1]["total_s"] = float(m.group(1)) / 1000
    return boots


def taxa(n, ms):
    return n / ms * 1000 if ms else 0.0


def main():
    ap = argparse.ArgumentParser(description="Mede a velocidade do compactor pelo log do llama-server.")
    ap.add_argument("--detalhe", action="store_true", help="lista cada pedido")
    ap.add_argument("--min-entrada", type=int, default=1000,
                    help="ignora pedidos com menos tokens de entrada (sondas e testes manuais)")
    ap.add_argument("--desde", help="só boots a partir desta data (AAAA-MM-DD)")
    args = ap.parse_args()

    if not LOG.exists():
        print(f"log do compactor não encontrado em {LOG}")
        return 1

    grupos = defaultdict(list)
    datas = defaultdict(list)
    for boot in ler_boots(LOG):
        if args.desde and (boot["quando"] is None or boot["quando"] < args.desde):
            continue
        completos = [p for p in boot["pedidos"] if "tg_ms" in p and p["pp_n"] >= args.min_entrada]
        grupos[(boot["modelo"], boot["ctx"])].extend(completos)
        if completos and boot["quando"]:
            datas[(boot["modelo"], boot["ctx"])].append(boot["quando"])

    for (modelo, ctx), pedidos in grupos.items():
        if not pedidos:
            continue
        pp = [taxa(p["pp_n"], p["pp_ms"]) for p in pedidos]
        tg = [taxa(p["tg_n"], p["tg_ms"]) for p in pedidos]
        pp_agg = taxa(sum(p["pp_n"] for p in pedidos), sum(p["pp_ms"] for p in pedidos))
        tg_agg = taxa(sum(p["tg_n"] for p in pedidos), sum(p["tg_ms"] for p in pedidos))
        d = datas[(modelo, ctx)]
        periodo = f"{min(d)} a {max(d)}" if d else "sem data"
        print(f"{modelo}  ctx={ctx}  n={len(pedidos)}  ({periodo})")
        print(f"  prefill  agregado {pp_agg:6.1f} tok/s   mediana {statistics.median(pp):6.1f} tok/s")
        print(f"  decode   agregado {tg_agg:6.2f} tok/s   mediana {statistics.median(tg):6.2f} tok/s")
        print(f"  entrada mediana {statistics.median(p['pp_n'] for p in pedidos):.0f} tok, "
              f"saída mediana {statistics.median(p['tg_n'] for p in pedidos):.0f} tok, "
              f"total mediano {statistics.median(p.get('total_s', 0) for p in pedidos):.0f} s")
        if args.detalhe:
            for p, v_pp, v_tg in zip(pedidos, pp, tg):
                print(f"    entrada={p['pp_n']:6d} prefill={v_pp:5.1f}  saída={p['tg_n']:5d} "
                      f"decode={v_tg:5.2f}  total={p.get('total_s', 0):6.0f} s")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
