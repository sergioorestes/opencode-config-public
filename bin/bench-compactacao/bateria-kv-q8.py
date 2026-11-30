#!/usr/bin/env python3
"""KV `q8_0` x `f16` no compactador, no regime de hoje — 2026-10-23.

Reabre a reprovação de 2026-09-10 (-21% de prefill), medida com prefill em CPU e prompt de
3.533 tokens. Hoje o prefill roda na GPU (op-offload) e pesa 4-14% do relógio; o contexto é de
41-54k, onde o KV f16 soma ~1,7 GiB lidos por token gerado. A pergunta é o DECODE.

Desenho: :8012, args do `compactor_args()` (GPU no prefill, -c 65536, -ub 1024), threads fixas
(default `4 4`, o regime da tarde). A = f16, B = q8_0, ordem A B B A, resumo inteiro até o EOS
com seed fixa — A1 x A2 é o controle de determinismo, A x B a diferença de qualidade.

Cede à produção: só começa um ponto com o :8010 fora do ar; se ele subir no meio, o ponto é
abortado e refeito.

Uso: python3 -I bateria-kv-q8.py <payload.json> [t] [tb]
"""
import json
import os
import re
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
BIN = "/usr/local/lib/ollama/llama-server"
CUDA = "/usr/local/lib/ollama/cuda_v12/libggml-cuda.so"
MODELO = str(Path.home() / ".ollama/imports/Qwen3.5-9B-Q4_K_M.gguf")
TEMPLATE = str(Path.home() / ".config/opencode/qwen35-compactor.jinja")
DIR = Path.home() / ".cache/bench-compactor-20261023"
LOG = Path.home() / ".local/share/llama-launcher/kvq8-20261023.log"
TEMP_ALVO = 62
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


def ocupados_27b():
    try:
        return get("http://127.0.0.1:8009/slots").count('"is_processing":true')
    except Exception:
        return -1


def temp_pacote():
    for z in Path("/sys/class/thermal").glob("thermal_zone*"):
        if (z / "type").read_text().strip() == "x86_pkg_temp":
            return int((z / "temp").read_text()) // 1000
    return -1


def mhz_medio():
    v = [float(m) for m in re.findall(r"cpu MHz\s*:\s*([\d.]+)", Path("/proc/cpuinfo").read_text())]
    return sum(v) / len(v)


def espera_producao_livre():
    if no_ar(8010):
        registra("aguardando o :8010 sair do ar")
    while no_ar(8010):
        time.sleep(15)


def espera_maquina_livre(janela=120):
    """:8010 fora do ar e 27B sem processar por `janela` segundos seguidos."""
    avisou = False
    while True:
        espera_producao_livre()
        ocioso_desde = time.time()
        while time.time() - ocioso_desde < janela:
            if ocupados_27b() != 0 or no_ar(8010):
                if not avisou:
                    registra("aguardando o 27B ficar ocioso")
                    avisou = True
                ocioso_desde = time.time()
            time.sleep(10)
        if not no_ar(8010):
            return


def espera_temperatura():
    limite = time.time() + 300
    while temp_pacote() > TEMP_ALVO and time.time() < limite:
        time.sleep(10)


def sobe(kv, t, tb, log_servidor):
    args = [
        BIN, "--model", MODELO, "--alias", "qwen35-9b-q4km", "--host", "127.0.0.1",
        "--port", str(PORTA), "--metrics", "-ngl", "0", "-c", "65536", "--cache-ram", "0",
        "-t", t, "--threads-batch", tb, "-b", "2048", "-ub", "1024", "-fa", "on",
        "--parallel", "1", "--spec-type", "none", "--chat-template-file", TEMPLATE,
        "-rea", "off", "--reasoning-budget", "0", "--temp", "0.2", "--top-p", "0.8",
        "--top-k", "20", "--presence-penalty", "0.0", "--repeat-penalty", "1.05",
        "--repeat-last-n", "256",
    ]
    if kv == "q8_0":
        args += ["--cache-type-k", "q8_0", "--cache-type-v", "q8_0"]
    env = dict(os.environ, GGML_BACKEND_PATH=CUDA)
    proc = subprocess.Popen(args, stdout=open(log_servidor, "wb"), stderr=subprocess.STDOUT, env=env)
    for _ in range(300):
        time.sleep(1)
        if no_ar(PORTA):
            return proc
        if proc.poll() is not None:
            return None
    proc.terminate()
    return None


def confere_flags(proc, kv):
    # verbosidade 3 do binário do Ollama não loga tipo de KV nem device: confere no processo
    apps = subprocess.run(["nvidia-smi", "--query-compute-apps=pid", "--format=csv,noheader"],
                          capture_output=True, text=True).stdout.split()
    gpu = str(proc.pid) in apps
    cmd = Path(f"/proc/{proc.pid}/cmdline").read_bytes().split(b"\0")
    tipo_k = "q8_0" if b"q8_0" in cmd else "f16"
    rss = re.search(r"RssAnon:\s+(\d+)", Path(f"/proc/{proc.pid}/status").read_text())
    rss_mib = int(rss.group(1)) // 1024 if rss else -1
    return gpu, tipo_k, rss_mib, gpu and tipo_k == kv


def ponto(rot, kv, t, tb, pl):
    log_servidor = DIR / f"servidor-{rot}.log"
    for tentativa in range(1, TENTATIVAS + 1):
        espera_maquina_livre()
        espera_temperatura()
        temp0, mhz0 = temp_pacote(), mhz_medio()
        proc = sobe(kv, t, tb, log_servidor)
        if proc is None:
            registra(f"[{rot}] SERVIDOR NAO SUBIU — veja {log_servidor}")
            return None
        servidor = proc
        gpu, tipo_k, rss_mib, ok = confere_flags(servidor, kv)
        if not ok:
            registra(f"[{rot}] FLAGS FORA DO ESPERADO: gpu={gpu} kv_k={tipo_k} esperado={kv}")
            servidor.terminate()
            servidor.wait(timeout=60)
            return None

        abortado = threading.Event()
        fim = threading.Event()
        amostras = []

        def vigia():
            while not fim.is_set():
                if no_ar(8010):
                    abortado.set()
                    servidor.terminate()
                    return
                rss = re.search(r"RssAnon:\s+(\d+)", Path(f"/proc/{servidor.pid}/status").read_text())
                amostras.append((ocupados_27b(), temp_pacote(), mhz_medio(), int(rss.group(1)) // 1024 if rss else -1))
                fim.wait(5)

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
        servidor.terminate()
        servidor.wait(timeout=60)
        time.sleep(5)
        if abortado.is_set():
            registra(f"[{rot}] ABORTADO na tentativa {tentativa}: o :8010 subiu — refazendo")
            continue
        if dados is None:
            return None

        msg = dados["choices"][0]["message"].get("content") or ""
        tm = dados.get("timings") or {}
        (DIR / f"saida-{rot}.md").write_text(msg, encoding="utf-8")
        falta = [s[0] for s in SECOES if not any(v in msg for v in s)]
        sim_ant = SequenceMatcher(None, pl.get("resumo_anterior") or "", msg).ratio()
        ocup = [a[0] for a in amostras if a[0] >= 0]
        frac = sum(1 for o in ocup if o > 0) / len(ocup) if ocup else -1
        registra(
            f"[{rot}] kv={kv} rss_anon={rss_mib}->{max((a[3] for a in amostras), default=-1)}MiB t/tb={t}/{tb} prefill={tm.get('prompt_per_second', 0):.1f} t/s "
            f"({tm.get('prompt_n')} tok) decode={tm.get('predicted_per_second', 0):.3f} t/s "
            f"({tm.get('predicted_n')} tok) parede={parede:.0f}s chars={len(msg)} "
            f"secoes_faltando={falta or 'NENHUMA'} sim_anterior={sim_ant:.3f} "
            f"27b_ocupado={frac:.0%} temp={temp0}->{max((a[1] for a in amostras), default=-1)}C "
            f"mhz={mhz0:.0f}/{(sum(a[2] for a in amostras) / len(amostras)) if amostras else 0:.0f}")
        return msg
    registra(f"[{rot}] DESISTIU após {TENTATIVAS} abortos")
    return None


def main():
    pl = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    t = sys.argv[2] if len(sys.argv) > 2 else "4"
    tb = sys.argv[3] if len(sys.argv) > 3 else "4"
    registra(f"=== bateria KV q8_0 x f16, payload {sys.argv[1]}, threads {t}/{tb}")
    saidas = {}
    for rot, kv in (("A1-f16", "f16"), ("B1-q8", "q8_0"), ("B2-q8", "q8_0"), ("A2-f16", "f16")):
        saidas[rot] = ponto(rot, kv, t, tb, pl)
    pares = (("A1-f16", "A2-f16"), ("B1-q8", "B2-q8"), ("A1-f16", "B1-q8"), ("A2-f16", "B2-q8"))
    for a, b in pares:
        if saidas.get(a) and saidas.get(b):
            registra(f"similaridade {a} x {b}: {SequenceMatcher(None, saidas[a], saidas[b]).ratio():.3f}"
                     f" identicas={saidas[a] == saidas[b]}")
    registra("=== FIM")


if __name__ == "__main__":
    main()
