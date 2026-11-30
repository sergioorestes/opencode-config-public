"""Payload real de compactacao lido de `session_message` (schema do OpenCode v2.1.4).

O `montar_payload.py` le a tabela `message`, que parou em 2026-10-11. Este monta o pedido da
compactacao de 18:04:16 de 2026-10-23 da `ses_e9a1ce481ffe…`: conversa ANTES do
corte e resumo anterior (16:01), com a mesma serializacao do `montar_payload.py`.

Uso: SESSAO=ses_... python3 -I montar_payload_v2.py <saida_dir> <alvo_tokens_conversa>
"""
import json, os, sqlite3, sys, urllib.request
from datetime import datetime
from pathlib import Path

DB = Path.home()/".local/share/opencode/opencode.db"
SESSAO = os.environ["SESSAO"]  # id completo da sessão no banco local
CORTE = int(datetime(2026, 10, 23, 18, 4, 16).timestamp()*1000)
TRUNCA = int(sys.argv[3]) if len(sys.argv) > 3 else 2000

def corta(t):
    return t if len(t) <= TRUNCA else t[:TRUNCA] + "\n[truncated]"

def serializa(tipo, r):
    if tipo == "user":
        return f"[User]: {r['text']}" if r.get("text") else ""
    linhas = []
    for p in r.get("content") or []:
        if p.get("type") == "text" and p.get("text"):
            linhas.append(f"[Assistant]: {p['text']}")
        elif p.get("type") == "reasoning" and p.get("text"):
            linhas.append(f"[Assistant reasoning]: {p['text']}")
        elif p.get("type") == "tool":
            ent = json.dumps((p.get("state") or {}).get("input") or {}, ensure_ascii=False)
            sai = "".join(x.get("text") or "" for x in (p.get("state") or {}).get("content") or [])
            linhas.append(f"[Tool {p.get('name')}]: {corta(ent)}\n[Result]: {corta(sai)}")
    return "\n".join(linhas)

def tokens(texto):
    req = urllib.request.Request("http://127.0.0.1:8010/tokenize",
        data=json.dumps({"content": texto}).encode(), headers={"Content-Type": "application/json"})
    return len(json.loads(urllib.request.urlopen(req, timeout=60).read())["tokens"])

c = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
blocos, anterior = [], None
for mid, tipo, d in c.execute("select id, type, data from session_message where session_id=? and time_created<? "
                              "order by time_created, seq", (SESSAO, CORTE)):
    r = json.loads(d)
    if tipo == "compaction" and r.get("summary"):
        anterior = r["summary"]
        ids = [i for i, _ in blocos]
        keep = (r.get("metadata") or {}).get("keepID")
        blocos = blocos[ids.index(keep):] if keep in ids else []   # OpenCode v2 mantem a cauda desde keepID
    elif tipo in ("user", "assistant"):
        blocos.append((mid, serializa(tipo, r)))
texto = "\n\n".join(b for _, b in blocos if b.strip())
alvo = int(sys.argv[2])
n = tokens(texto)
if n > alvo:
    texto = texto[-int(len(texto)*alvo/n):]
obj = {"sessao": SESSAO, "conversa": texto, "resumo_anterior": anterior}
Path(sys.argv[1], "payload_54k.json").write_text(json.dumps(obj, ensure_ascii=False), encoding="utf-8")
print(f"tokens_conversa_bruta={n} tokens_conversa={tokens(texto)} chars={len(texto)} tokens_anterior={tokens(anterior or '')}")
