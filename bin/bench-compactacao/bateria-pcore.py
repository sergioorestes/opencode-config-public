#!/usr/bin/env python3
"""Mede se fixar o compactador nos P-cores acelera o prefill — 2026-09-22.

A pendência é de 2026-09-10 (`bin/amostra-nucleos-compactor.sh`): um snapshot mostrou 22 das
23 threads do compactador com último núcleo entre 12 e 19, que são os E-cores deste i7-12700H
(3,5 GHz contra 4,6-4,7 GHz dos P-cores). Snapshot não é medição; isto é a medição.

DESENHO: instância própria na :8012, mesma linha de comando do `compactor_args()` com `-c
16384`, threads 10/20 nos dois braços. Braço A sem afinidade (o que a produção faz hoje),
braço B com `taskset -c 0-11` (P-cores com HT). Ordem A B B A para cancelar deriva de máquina.
Cada ponto manda um prompt de ~8k tokens com `n_predict 1` — isola o PREFILL, que é a fase
que a afinidade deveria mexer. O prompt leva o número da rodada no PRIMEIRO token, então o
cache de prompt do servidor não serve nenhuma rodada.

NÃO É CEGO PARA O RESTO DA MÁQUINA: o 27B da :8009 segue atendendo as sessões do operador.
Cada ponto registra se algum slot da :8009 estava computando, e ponto com disputa não é
comparável com ponto sem. Rode com a máquina como ela está e leia as duas colunas.

Uso: python3 bateria-pcore.py [tokens_do_prompt]
Saída: uma linha por ponto no stdout e em ~/.local/share/llama-launcher/pcore-20260922.log
"""

import json
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

PORTA = 8012
BIN = "/usr/local/lib/ollama/llama-server"
MODELO = str(Path.home() / ".ollama/imports/Qwen3.5-9B-IQ4_XS.gguf")
TEMPLATE = str(Path.home() / ".config/opencode/qwen35-compactor.jinja")
LOG = Path.home() / ".local/share/llama-launcher/pcore-20260922.log"
SERVIDOR_LOG = Path.home() / ".local/share/llama-launcher/pcore-servidor-8012.log"
PALAVRAS = ("arquivo build teste erro linha classe metodo campo tipo valor retorno " "chamada tenant sessao token resumo compactacao servidor cliente ").split()


def prompt(rodada, tokens):
    # ~1 token por palavra curta; o marcador da rodada vai na frente para furar o cache.
    corpo = " ".join(PALAVRAS[(i + rodada) % len(PALAVRAS)] for i in range(tokens))
    return f"rodada {rodada}. {corpo}"


def sobe(afinidade):
    args = [
        BIN, "--model", MODELO, "--alias", "qwen35-9b", "--host", "127.0.0.1",
        "--port", str(PORTA), "--metrics", "-ngl", "0", "-c", "16384", "--cache-ram", "0",
        "-t", "10", "--threads-batch", "20", "-b", "2048", "-ub", "2048", "-fa", "on",
        "--parallel", "1", "--spec-type", "none", "--chat-template-file", TEMPLATE,
        "-rea", "off", "--reasoning-budget", "0", "--temp", "0.2", "--top-p", "0.8",
        "--top-k", "20", "--presence-penalty", "0.0", "--repeat-penalty", "1.05",
        "--repeat-last-n", "256",
    ]
    if afinidade:
        args = ["taskset", "-c", afinidade] + args
    log = open(SERVIDOR_LOG, "ab")
    proc = subprocess.Popen(args, stdout=log, stderr=log)
    for _ in range(300):
        time.sleep(1)
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{PORTA}/health", timeout=2).read()
            return proc
        except Exception:
            if proc.poll() is not None:
                raise SystemExit("servidor da bancada morreu na subida; veja " + str(SERVIDOR_LOG))
    raise SystemExit("servidor da bancada não respondeu em 300 s")


def ocupado_27b():
    try:
        s = urllib.request.urlopen("http://127.0.0.1:8009/slots", timeout=2).read().decode()
        return s.count('"is_processing":true')
    except Exception:
        return -1


def ponto(rodada, tokens):
    dados = json.dumps({"prompt": prompt(rodada, tokens), "n_predict": 1, "cache_prompt": False}).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{PORTA}/completion", data=dados,
        headers={"Content-Type": "application/json"})
    disputa = ocupado_27b()
    r = json.loads(urllib.request.urlopen(req, timeout=3600).read())
    t = r["timings"]
    return t["prompt_n"], t["prompt_per_second"], disputa


def main():
    tokens = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
    saida = open(LOG, "a")
    rodada = 0
    for braco, afinidade in (("A sem afinidade", None), ("B P-cores 0-11", "0-11"),
                             ("B P-cores 0-11", "0-11"), ("A sem afinidade", None)):
        proc = sobe(afinidade)
        try:
            for _ in range(2):
                rodada += 1
                n, taxa, disputa = ponto(rodada, tokens)
                linha = (f"{time.strftime('%Y-%m-%dT%H:%M:%S')} braco={braco!r} rodada={rodada} "
                         f"prefill={taxa:.2f} tok/s tokens={n} slots_27b_ocupados={disputa}")
                print(linha, flush=True)
                saida.write(linha + "\n")
                saida.flush()
        finally:
            proc.terminate()
            proc.wait(timeout=60)
            time.sleep(5)


if __name__ == "__main__":
    main()
