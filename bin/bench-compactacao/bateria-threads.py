#!/usr/bin/env python3
"""Threads do compactor com o 27B ocioso — 2026-11-23.

Com o `prioridade-27b.sh` o compactor nunca computa junto com o 27B; a pergunta é qual `t/tb`
gera mais rápido sozinho. :8012, args do `compactor_args()` (GPU no prefill, KV q8_0), resumo
até o EOS com seed 42, ordem A B C D D C B A. Ponto com :8010 no ar ou 27B processando é
abortado e refeito.

Uso: python3 -I bateria-threads.py <payload.json>
"""
import json
import subprocess
import sys
import threading
import time
import urllib.request
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, str(Path.home() / ".config/opencode/bin/bench-compactacao"))
from bench import SISTEMA, SECOES, monta_usuario  # noqa: E402

PORTA = 8012
BIN = "/opt/llama.cpp/llama-server"
MODELO = str(Path.home() / ".ollama/imports/Qwen3.5-9B-Q4_K_M.gguf")
TEMPLATE = str(Path.home() / ".config/opencode/qwen35-compactor.jinja")
DIR = Path.home() / ".cache/bench-compactor-20261123"
LOG = Path.home() / ".local/share/llama-launcher/threads-20261123.log"
BRACOS = (("A", "4", "4"), ("B", "6", "20"), ("C", "8", "20"), ("D", "10", "20"))
TENTATIVAS = 3


def registra(linha):
    linha = f"{time.strftime('%Y-%m-%dT%H:%M:%S')} {linha}"
    print(linha, flush=True)
    with open(LOG, "a") as f:
        f.write(linha + "\n")


def get(url, timeout=2):
    return urllib.request.urlopen(url, timeout=timeout).read().decode()


def no_ar(porta):
    try:
        get(f"http://127.0.0.1:{porta}/health")
        return True
    except Exception:
        return False


def ocupado_27b():
    try:
        return '"is_processing":true' in get("http://127.0.0.1:8009/slots")
    except Exception:
        return True


def espera_maquina_livre(janela=60):
    avisou = False
    desde = time.time()
    while time.time() - desde < janela:
        if no_ar(8010) or ocupado_27b():
            if not avisou:
                registra("aguardando :8010 fora do ar e 27B ocioso")
                avisou = True
            desde = time.time()
        time.sleep(5)


def sobe(t, tb, log_servidor):
    args = [
        BIN, "--model", MODELO, "--alias", "qwen35-9b-q4km", "--host", "127.0.0.1",
        "--port", str(PORTA), "--metrics", "-ngl", "0", "-c", "65536", "--cache-ram", "0",
        "-t", t, "--threads-batch", tb, "-b", "2048", "-ub", "1024", "-fa", "on",
        "--cache-type-k", "q8_0", "--cache-type-v", "q8_0",
        "--parallel", "1", "--spec-type", "none", "--chat-template-file", TEMPLATE,
        "-rea", "off", "--reasoning-budget", "0", "--temp", "0.2", "--top-p", "0.8",
        "--top-k", "20", "--presence-penalty", "0.0", "--repeat-penalty", "1.05",
        "--repeat-last-n", "256",
    ]
    proc = subprocess.Popen(args, stdout=open(log_servidor, "wb"), stderr=subprocess.STDOUT)
    for _ in range(300):
        time.sleep(1)
        if no_ar(PORTA):
            return proc
        if proc.poll() is not None:
            return None
    proc.terminate()
    return None


def ponto(rot, t, tb, pl):
    log_servidor = DIR / f"servidor-{rot}.log"
    for tentativa in range(1, TENTATIVAS + 1):
        espera_maquina_livre()
        proc = sobe(t, tb, log_servidor)
        if proc is None:
            registra(f"[{rot}] SERVIDOR NAO SUBIU — veja {log_servidor}")
            return None
        servidor = proc
        apps = subprocess.run(["nvidia-smi", "--query-compute-apps=pid", "--format=csv,noheader"],
                              capture_output=True, text=True).stdout.split()
        gpu = str(proc.pid) in apps
        abortado, fim = threading.Event(), threading.Event()

        def vigia():
            while not fim.is_set():
                if no_ar(8010) or ocupado_27b():
                    abortado.set()
                    servidor.terminate()
                    return
                fim.wait(2)

        threading.Thread(target=vigia, daemon=True).start()
        corpo = {
            "model": "qwen35-9b-q4km",
            "messages": [{"role": "system", "content": SISTEMA},
                         {"role": "user", "content": monta_usuario(pl)}],
            "stream": False, "max_tokens": 8192, "seed": 42, "temperature": 0.2,
            "top_p": 0.8, "top_k": 20, "presence_penalty": 0, "repeat_penalty": 1.05,
            "repeat_last_n": 256, "chat_template_kwargs": {"enable_thinking": False},
        }
        req = urllib.request.Request(f"http://127.0.0.1:{PORTA}/v1/chat/completions",
                                     data=json.dumps(corpo).encode(),
                                     headers={"Content-Type": "application/json"})
        inicio = time.time()
        try:
            dados = json.loads(urllib.request.urlopen(req, timeout=7200).read())
        except Exception as erro:
            dados = None
            if not abortado.is_set():
                registra(f"[{rot}] ERRO no pedido: {erro!r}")
        parede = time.time() - inicio
        fim.set()
        proc.terminate()
        proc.wait(timeout=60)
        time.sleep(5)
        if abortado.is_set():
            registra(f"[{rot}] ABORTADO na tentativa {tentativa}: :8010 no ar ou 27B processando")
            continue
        if dados is None:
            return None
        msg = dados["choices"][0]["message"].get("content") or ""
        tm = dados.get("timings") or {}
        (DIR / f"saida-{rot}.md").write_text(msg, encoding="utf-8")
        falta = [s[0] for s in SECOES if not any(v in msg for v in s)]
        registra(
            f"[{rot}] t/tb={t}/{tb} gpu={gpu} prefill={tm.get('prompt_per_second', 0):.1f} t/s "
            f"({tm.get('prompt_n')} tok) decode={tm.get('predicted_per_second', 0):.3f} t/s "
            f"({tm.get('predicted_n')} tok) parede={parede:.0f}s secoes_faltando={falta or 'NENHUMA'}")
        return msg
    registra(f"[{rot}] DESISTIU após {TENTATIVAS} abortos")
    return None


def main():
    DIR.mkdir(parents=True, exist_ok=True)
    pl = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    registra(f"=== bateria threads, payload {sys.argv[1]}")
    ordem = list(BRACOS) + list(reversed(BRACOS))
    saidas = {}
    for i, (b, t, tb) in enumerate(ordem):
        rot = f"{b}{1 if i < len(BRACOS) else 2}-{t}x{tb}"
        saidas[rot] = ponto(rot, t, tb, pl)
    for b, t, tb in BRACOS:
        a1, a2 = saidas.get(f"{b}1-{t}x{tb}"), saidas.get(f"{b}2-{t}x{tb}")
        if a1 and a2:
            registra(f"controle {b}: similaridade {SequenceMatcher(None, a1, a2).ratio():.3f} identicas={a1 == a2}")
    registra("=== FIM")


if __name__ == "__main__":
    main()
