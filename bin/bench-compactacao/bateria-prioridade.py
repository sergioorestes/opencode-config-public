"""A/B do vigia prioridade-27b.sh; produção, A B B A, ponto com tráfego alheio não compara."""

import json
import re
import subprocess
import threading
import time
import urllib.request
from pathlib import Path

VIGIA = str(Path.home() / ".config/opencode/bin/prioridade-27b.sh")
LOG = Path.home() / ".local/share/llama-launcher/prioridade-20261123.log"
PALAVRAS = ("arquivo build teste erro linha classe metodo campo tipo valor retorno "
            "chamada tenant sessao token resumo compactacao servidor cliente ").split()


def texto(marca, palavras):
    corpo = " ".join(PALAVRAS[(i * 7 + marca) % len(PALAVRAS)] for i in range(palavras))
    return f"rodada {marca} {time.time_ns()}. {corpo}"


def http(url, dados=None, prazo=3600):
    req = urllib.request.Request(url, data=json.dumps(dados).encode() if dados else None,
                                 headers={"Content-Type": "application/json"},
                                 method="POST" if dados is not None else "GET")
    with urllib.request.urlopen(req, timeout=prazo) as r:
        return r.read().decode()


def ocupado(porta):
    try:
        return '"is_processing":true' in http(f"http://127.0.0.1:{porta}/slots", prazo=3)
    except Exception:
        return True


def metricas(porta):
    m = {}
    for nome in ("prompt_tokens_total", "tokens_predicted_total"):
        achado = re.search(rf"^llamacpp:{nome} (\S+)", http(f"http://127.0.0.1:{porta}/metrics"), re.M)
        m[nome] = float(achado.group(1)) if achado else 0.0
    return m


def espera_ocioso(segundos=30):
    quieto = 0
    while quieto < segundos:
        quieto = 0 if ocupado(8009) else quieto + 1
        time.sleep(1)


def pede(porta, prompt, n, saida):
    t0 = time.time()
    r = json.loads(http(f"http://127.0.0.1:{porta}/completion", {
        "prompt": prompt, "n_predict": n, "ignore_eos": True, "cache_prompt": False}))
    saida.update(parede=time.time() - t0, fim=time.time(), **r["timings"])


def ponto(braco, marca):
    espera_ocioso()
    http("http://127.0.0.1:8011/start/compactor", {})
    while True:
        try:
            if '"ok"' in http("http://127.0.0.1:8010/health", prazo=3):
                break
        except Exception:
            pass
        time.sleep(1)
    while ocupado(8010):
        time.sleep(1)
    vigia = subprocess.Popen([VIGIA], stderr=subprocess.DEVNULL) if braco == "B" else None
    antes = {p: metricas(p) for p in (8009, 8010)}
    comp, turno = {}, {}
    t0 = time.time()
    tc = threading.Thread(target=pede, args=(8010, texto(marca, 20000), 600, comp))
    tc.start()
    time.sleep(5)
    pede(8009, texto(marca + 1, 6000), 400, turno)
    tc.join()
    if vigia:
        vigia.terminate()
        vigia.wait()
    depois = {p: metricas(p) for p in (8009, 8010)}
    esperado = {8009: (turno["prompt_n"], turno["predicted_n"]), 8010: (comp["prompt_n"], comp["predicted_n"])}
    alheio = any(
        depois[p]["prompt_tokens_total"] - antes[p]["prompt_tokens_total"] > esperado[p][0] + 64
        or depois[p]["tokens_predicted_total"] - antes[p]["tokens_predicted_total"] > esperado[p][1] + 64
        for p in (8009, 8010))
    pid = (Path.home() / ".local/share/llama-launcher/llama-server-compactor.pid").read_text().strip()
    args = Path(f"/proc/{pid}/cmdline").read_text().split("\0")
    threads = args[args.index("-t") + 1]
    linha = (f"{time.strftime('%F %T')} braco={braco} comp_t={threads} "
             f"27B pp={turno['prompt_per_second']:.1f} tg={turno['predicted_per_second']:.2f} parede={turno['parede']:.1f}s | "
             f"comp pp={comp['prompt_per_second']:.1f} tg={comp['predicted_per_second']:.2f} parede={comp['parede']:.1f}s | "
             f"total={max(turno['fim'], comp['fim']) - t0:.1f}s alheio={alheio}")
    print(linha, flush=True)
    with open(LOG, "a") as f:
        f.write(linha + "\n")


if __name__ == "__main__":
    for i, braco in enumerate("ABBA"):
        ponto(braco, i * 10)
