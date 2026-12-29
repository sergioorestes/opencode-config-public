#!/usr/bin/env python3
"""Reproduz, num servidor local, o request exato de um ponto de uma sessão do OpenCode, em braços.

POR QUE EXISTE (2026-10-01). As bancadas de sessão inteira (`docs/laco-27b-causa-20260929.md`)
levaram dias e não separaram as hipóteses: a sessão diverge cedo, e o laço não se reproduz. O que
separou foi reenviar o MESMO request do ponto de decisão, mudando uma variável por braço. Três
peças, cada uma paga com um erro antes de funcionar:

  1. FORK NO PONTO EXATO, pela API (`POST /session/{id}/fork` com `messageID`). O
     `opencode run --session X --fork` bifurca a sessão inteira e manda só o estado
     pós-compactação, sem o ponto que se quer.
  2. CAPTURA POR PROXY QUE NÃO REPASSA. O provider é apontado, por `OPENCODE_CONFIG_CONTENT`,
     para um proxy local que grava o corpo do request e devolve 400. Nenhuma ferramenta executa
     e nada chega ao modelo.
  3. REENVIO DIRETO ao `llama-server`, sem o OpenCode no meio, com os braços intercalados
     (o prefixo fica no cache do slot entre um braço e outro).

Uso:
  capturar --sessao ses_X --antes-de msg_Y --saida req.json [--agente dotnet]
           [--diretorio D] [--compactar] [--config-de-pid PID] [--manter-fork]
  rodar --req req.json --saida res.jsonl --braco 'nome:{"temperature":0.1}' --braco ... [--n 6]
        [--max-tokens 120] [--porta 8009] [--tirar-recusa guarda-leitura:]

`capturar` bifurca ANTES de `--antes-de` (a mensagem fica de fora), pede um turno ("continue") ou,
com `--compactar`, uma compactação no `compactor/qwen35-9b-q4km`, grava o request e apaga o fork.
Em turno normal, o "continue" final é tirado na hora de `rodar`: o request reproduz o passo que o
modelo daria sozinho depois do último resultado de ferramenta.

FIDELIDADE: sem `--config-de-pid`, a config é a do arquivo mais o redirecionamento ao proxy; o
wrapper `bin/opencode` acrescenta fragmentos (mslearn, slot de compactação) que mudam a lista de
tools. Para COMPARAR BRAÇOS isso não importa (os braços recebem o mesmo request); para reproduzir
o request de produção byte a byte, passe o PID de uma sessão aberta pelo wrapper.
"""
import argparse
import http.server
import json
import os
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request

OPENCODE = os.path.expanduser("~/.bun/bin/opencode")
PORTA_SERVE = 4097
PORTA_PROXY = 8019
COMPACTOR = ("compactor", "qwen35-9b-q4km")
LOCAL = ("llamacpp", "qwen3.8-27b-think")


# ── capturar ──────────────────────────────────────────────────────────────────

def proxy_que_grava(destino: str) -> http.server.HTTPServer:
    class Grava(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            corpo = self.rfile.read(int(self.headers.get("content-length", 0)))
            if b'"messages"' in corpo:
                open(destino, "wb").write(corpo)
            self.send_response(400)
            self.send_header("content-type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"error":{"message":"replay-sessao: capturado"}}')

        def log_message(self, format, *args):
            pass

    srv = http.server.HTTPServer(("127.0.0.1", PORTA_PROXY), Grava)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def config_content(pid: int | None) -> str:
    base = {}
    if pid:
        env = open(f"/proc/{pid}/environ", "rb").read().split(b"\0")
        achado = [e for e in env if e.startswith(b"OPENCODE_CONFIG_CONTENT=")]
        if achado:
            base = json.loads(achado[0].split(b"=", 1)[1])
    proxy = {"options": {"baseURL": f"http://127.0.0.1:{PORTA_PROXY}/v1"}}
    base.setdefault("provider", {}).update({LOCAL[0]: proxy, COMPACTOR[0]: proxy})
    return json.dumps(base)


def api(metodo: str, caminho: str, diretorio: str, corpo=None):
    url = f"http://127.0.0.1:{PORTA_SERVE}{caminho}?directory={urllib.parse.quote(diretorio)}"
    dados = json.dumps(corpo).encode() if corpo is not None else None
    req = urllib.request.Request(url, dados, {"content-type": "application/json"}, method=metodo)
    with urllib.request.urlopen(req, timeout=600) as r:
        texto = r.read()
    return json.loads(texto) if texto else None


def diretorio_da_sessao(sessao: str) -> str:
    import sqlite3
    db = os.path.expanduser("~/.local/share/opencode/opencode.db")
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    # O OpenCode 2.2.7 cria o banco só com o esquema v2 (`session_v2`); `session` é o v1.
    tabelas = {n for (n,) in con.execute("select name from sqlite_master where type = 'table'")}
    tabela = "session" if "session" in tabelas else "session_v2"
    linha = con.execute(f"select directory from {tabela} where id = ?", (sessao,)).fetchone()
    if not linha:
        sys.exit(f"sessão inexistente: {sessao}")
    return linha[0]


def capturar(a) -> None:
    diretorio = a.diretorio or diretorio_da_sessao(a.sessao)
    if os.path.exists(a.saida):
        os.remove(a.saida)
    proxy = proxy_que_grava(a.saida)
    env = dict(os.environ, OPENCODE_CONFIG_CONTENT=config_content(a.config_de_pid))
    serve = subprocess.Popen(
        [OPENCODE, "serve", "--port", str(PORTA_SERVE), "--hostname", "127.0.0.1"],
        cwd=diretorio, env=env, stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    fork = None
    try:
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{PORTA_SERVE}/doc", timeout=1)
                break
            except OSError:
                time.sleep(1)
        criado = api("POST", f"/session/{a.sessao}/fork", diretorio, {"messageID": a.antes_de})
        fork = criado["id"] if criado else sys.exit("o fork não devolveu sessão")
        try:
            if a.compactar:
                api("POST", f"/session/{fork}/summarize", diretorio,
                    {"providerID": COMPACTOR[0], "modelID": COMPACTOR[1]})
            else:
                api("POST", f"/session/{fork}/message", diretorio, {
                    "agent": a.agente,
                    "model": {"providerID": LOCAL[0], "modelID": LOCAL[1]},
                    "parts": [{"type": "text", "text": "continue"}],
                })
        except Exception as e:  # o 400 do proxy volta como erro do turno, e é o esperado
            print(f"turno encerrado pelo proxy ({type(e).__name__})", file=sys.stderr)
    finally:
        if fork and not a.manter_fork:
            api("DELETE", f"/session/{fork}", diretorio)
        serve.terminate()
        serve.wait(timeout=30)
        proxy.shutdown()
    if not os.path.exists(a.saida):
        sys.exit("nenhum request capturado")
    req = json.load(open(a.saida))
    print(f"capturado: {a.saida} ({os.path.getsize(a.saida)} bytes, {len(req['messages'])} mensagens, "
          f"temperature={req.get('temperature')})")


# ── rodar ─────────────────────────────────────────────────────────────────────

def preparar(req: dict, tirar_recusa: list[str]) -> list:
    msgs = req["messages"]
    if msgs[-1]["role"] == "user" and msgs[-1].get("content") == "continue":
        msgs = msgs[:-1]
    texto = lambda m: m["content"] if isinstance(m.get("content"), str) else json.dumps(m.get("content"))
    recusadas = {m["tool_call_id"] for m in msgs
                 if m["role"] == "tool" and any(texto(m).startswith(p) for p in tirar_recusa)}
    return [m for m in msgs
            if not (m["role"] == "tool" and m["tool_call_id"] in recusadas)
            and not (m["role"] == "assistant" and m.get("tool_calls")
                     and all(t["id"] in recusadas for t in m["tool_calls"]))]


def gerar(base: dict, msgs: list, extra: dict, max_tokens: int, porta: int) -> dict:
    corpo = {k: v for k, v in base.items() if k not in ("messages", "stream_options")}
    corpo.update(messages=msgs, max_tokens=max_tokens, stream=True, **extra)
    req = urllib.request.Request(f"http://127.0.0.1:{porta}/v1/chat/completions",
                                 json.dumps(corpo).encode(), {"content-type": "application/json"})
    texto, nome, args, inicio = "", "", "", time.time()
    for linha in urllib.request.urlopen(req, timeout=7200):
        linha = linha.decode().strip()
        if not linha.startswith("data:") or linha.endswith("[DONE]"):
            continue
        escolhas = json.loads(linha[5:]).get("choices") or []
        if not escolhas:
            continue
        delta = escolhas[0].get("delta") or {}
        texto += delta.get("content") or ""
        for tc in delta.get("tool_calls") or []:
            f = tc.get("function") or {}
            nome += f.get("name") or ""
            args += f.get("arguments") or ""
    return dict(texto=texto, tool=nome, args=args, seg=round(time.time() - inicio, 1))


def rodar(a) -> None:
    base = json.load(open(a.req))
    msgs = preparar(base, a.tirar_recusa)
    bracos = []
    for b in a.braco:
        nome, _, params = b.partition(":")
        bracos.append((nome, json.loads(params)))
    print(f"{a.req}: {len(msgs)} mensagens, última {msgs[-1]['role']}", file=sys.stderr)
    with open(a.saida, "a") as out:
        for rep in range(a.n):
            for nome, extra in bracos:
                r = gerar(base, msgs, extra, a.max_tokens, a.porta)
                r.update(req=os.path.basename(a.req), braco=nome, rep=rep)
                out.write(json.dumps(r, ensure_ascii=False) + "\n")
                out.flush()
                print(f"{nome:>10} rep {rep}: {r['tool'] or '-':>8} {(r['args'] or r['texto'])[:90]!r}",
                      file=sys.stderr)


def main() -> None:
    ap = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("capturar")
    c.add_argument("--sessao", required=True)
    c.add_argument("--antes-de", required=True, help="messageID; o fork termina antes dela")
    c.add_argument("--saida", required=True)
    c.add_argument("--agente", default="dotnet")
    c.add_argument("--diretorio")
    c.add_argument("--compactar", action="store_true")
    c.add_argument("--config-de-pid", type=int)
    c.add_argument("--manter-fork", action="store_true")
    r = sub.add_parser("rodar")
    r.add_argument("--req", required=True)
    r.add_argument("--saida", required=True)
    r.add_argument("--braco", action="append", required=True, help='nome:{"temperature":0.7}')
    r.add_argument("--n", type=int, default=6)
    r.add_argument("--max-tokens", type=int, default=120)
    r.add_argument("--porta", type=int, default=8009)
    r.add_argument("--tirar-recusa", action="append", default=[],
                   help="prefixo do resultado de tool recusada por guarda; o par sai do histórico")
    a = ap.parse_args()
    capturar(a) if a.cmd == "capturar" else rodar(a)


if __name__ == "__main__":
    main()
