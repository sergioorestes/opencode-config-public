#!/usr/bin/env python3
"""Mede `--spec-type draft-mtp` SOZINHO na geração do compactador — 2026-09-22.

A pendência é do índice de reprovados do `llama-launcher.sh`: o que foi medido e reprovado em
2026-09-10 foi a COMBINAÇÃO `draft-mtp,ngram-mod` (aceitação 0,30, arrastada pelo ngram, que
não serve para prosa nova). O MTP sozinho nunca foi medido neste posto, e é a fase certa: com
a entrada de hoje a geração leva ~55% do relógio da compactação.

DESENHO: instância própria na :8012, mesma linha de comando do `compactor_args()` com
`-c 16384`, threads 10/20 nos dois braços. Braço A `--spec-type none` (produção), braço B
`--spec-type draft-mtp`. Ordem A B B A. Cada ponto manda um pedaço REAL de payload de
compactação (`montar_payload.py`, p50) com `n_predict` fixo, e o que se compara é
`predicted_per_second` — prosa nova, que é o que a especulação precisa acertar.

O prompt é o MESMO nos dois braços e leva o número da rodada na frente, para o cache de
prompt do servidor não servir ninguém. O prefill vai junto no relatório só como controle: se
ele divergir entre braços, a máquina mudou no meio e o ponto não vale.

SE O MODELO NÃO TIVER CABEÇA MTP, o servidor não sobe no braço B — e isso É o resultado:
significa que a flag não se aplica a este GGUF, e não que ela é lenta.

Uso: python3 bateria-mtp.py <dir-dos-payloads> [n_predict] [tokens_de_prompt]
Saída: uma linha por ponto no stdout e em ~/.local/share/llama-launcher/mtp-20260922.log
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
LOG = Path.home() / ".local/share/llama-launcher/mtp-20260922.log"
SERVIDOR_LOG = Path.home() / ".local/share/llama-launcher/mtp-servidor-8012.log"

PEDIDO = (
    "Summarize the conversation below for another agent to continue the work. Use the "
    "sections Work State, Completed, Active, Blocked and Relevant Files. Record what the "
    "commands and file reads found, with the exact paths and values that matter.\n\n"
)


def sobe(spec):
    args = [
        BIN, "--model", MODELO, "--alias", "qwen35-9b", "--host", "127.0.0.1",
        "--port", str(PORTA), "--metrics", "-ngl", "0", "-c", "16384", "--cache-ram", "0",
        "-t", "10", "--threads-batch", "20", "-b", "2048", "-ub", "2048", "-fa", "on",
        "--parallel", "1", "--spec-type", spec, "--chat-template-file", TEMPLATE,
        "-rea", "off", "--reasoning-budget", "0", "--temp", "0.2", "--top-p", "0.8",
        "--top-k", "20", "--presence-penalty", "0.0", "--repeat-penalty", "1.05",
        "--repeat-last-n", "256",
    ]
    log = open(SERVIDOR_LOG, "ab")
    proc = subprocess.Popen(args, stdout=log, stderr=log)
    for _ in range(300):
        time.sleep(1)
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{PORTA}/health", timeout=2).read()
            return proc
        except Exception:
            if proc.poll() is not None:
                return None
    proc.terminate()
    return None


def ocupado_27b():
    try:
        s = urllib.request.urlopen("http://127.0.0.1:8009/slots", timeout=2).read().decode()
        return s.count('"is_processing":true')
    except Exception:
        return -1


def ponto(rodada, conversa, n_predict):
    prompt = f"rodada {rodada}. {PEDIDO}{conversa}"
    # `ignore_eos`: sem ele o modelo encerrou em 12 tokens na primeira rodada e o ponto não
    # media geração nenhuma. A especulação se julga sobre prosa CONTÍNUA, e os dois braços
    # têm de gerar a MESMA quantidade de tokens para serem comparáveis.
    dados = json.dumps({"prompt": prompt, "n_predict": n_predict, "cache_prompt": False,
                        "ignore_eos": True}).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{PORTA}/completion", data=dados,
        headers={"Content-Type": "application/json"})
    disputa = ocupado_27b()
    r = json.loads(urllib.request.urlopen(req, timeout=7200).read())
    t = r["timings"]
    return t["prompt_n"], t["prompt_per_second"], t["predicted_n"], t["predicted_per_second"], disputa


def main():
    payloads = Path(sys.argv[1])
    n_predict = int(sys.argv[2]) if len(sys.argv) > 2 else 500
    chars = int(sys.argv[3]) if len(sys.argv) > 3 else 4000 * 4
    conversa = json.loads((payloads / "payload_p50.json").read_text())["conversa"][-chars:]
    saida = open(LOG, "a")
    rodada = 0
    for braco, spec in (("A none", "none"), ("B draft-mtp", "draft-mtp"),
                        ("B draft-mtp", "draft-mtp"), ("A none", "none")):
        proc = sobe(spec)
        if proc is None:
            linha = f"{time.strftime('%Y-%m-%dT%H:%M:%S')} braco={braco!r} SERVIDOR NAO SUBIU — veja {SERVIDOR_LOG}"
            print(linha, flush=True)
            saida.write(linha + "\n")
            saida.flush()
            continue
        try:
            for _ in range(2):
                rodada += 1
                pn, pps, gn, gps, disputa = ponto(rodada, conversa, n_predict)
                linha = (f"{time.strftime('%Y-%m-%dT%H:%M:%S')} braco={braco!r} rodada={rodada} "
                         f"geracao={gps:.2f} tok/s ({gn} tok) prefill={pps:.2f} tok/s ({pn} tok) "
                         f"slots_27b_ocupados={disputa}")
                print(linha, flush=True)
                saida.write(linha + "\n")
                saida.flush()
        finally:
            proc.terminate()
            proc.wait(timeout=60)
            time.sleep(5)


if __name__ == "__main__":
    main()
