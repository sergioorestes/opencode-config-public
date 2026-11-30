"""Payload real de compactação com o conteúdo em `session_part` (OpenCode v2, schema de 2026-11).

Uso: python3 -I montar_payload_v3.py <saida.json> <sessao> <indice_compactacao> <alvo_tokens>
O índice conta as compactações `completed` da sessão a partir de 0; a conversa é a de antes dela,
desde o `keepID` da anterior, e o resumo anterior é o dela. Tokens estimados a 3,5 chars.
"""
import json
import sqlite3
import sys
from pathlib import Path

DB = Path.home() / ".local/share/opencode/opencode.db"
TRUNCA = 2000
saida, sessao, indice, alvo = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])


def corta(t):
    return t if len(t) <= TRUNCA else t[:TRUNCA] + "\n[truncated]"


c = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
partes = {}
for mid, d in c.execute("select message_id, data from session_part where session_id=? order by message_id, ordinal",
                        (sessao,)):
    partes.setdefault(mid, []).append(json.loads(d))


def serializa(mid, tipo, r):
    if tipo == "user":
        return f"[User]: {r['text']}" if r.get("text") else ""
    linhas = []
    for p in partes.get(mid, []):
        if p.get("type") == "text" and p.get("text"):
            linhas.append(f"[Assistant]: {p['text']}")
        elif p.get("type") == "reasoning" and p.get("text"):
            linhas.append(f"[Assistant reasoning]: {p['text']}")
        elif p.get("type") == "tool":
            est = p.get("state") or {}
            ent = json.dumps(est.get("input") or {}, ensure_ascii=False)
            sai = est.get("output") or "".join(x.get("text") or "" for x in est.get("content") or [])
            linhas.append(f"[Tool {p.get('name')}]: {corta(ent)}\n[Result]: {corta(str(sai))}")
    return "\n".join(linhas)


blocos, anterior, vistas = [], None, 0
for mid, tipo, d in c.execute("select id, type, data from session_message where session_id=? order by time_created, seq",
                              (sessao,)):
    r = json.loads(d)
    if tipo == "compaction" and r.get("status") == "completed":
        if vistas == indice:
            break
        vistas += 1
        anterior = r.get("summary")
        ids = [i for i, _ in blocos]
        keep = (r.get("metadata") or {}).get("keepID")
        blocos = blocos[ids.index(keep):] if keep in ids else []
    elif tipo in ("user", "assistant"):
        blocos.append((mid, serializa(mid, tipo, r)))
texto = "\n\n".join(b for _, b in blocos if b.strip())
bruto = len(texto) / 3.5
if bruto > alvo:
    texto = texto[-int(alvo * 3.5):]
Path(saida).write_text(json.dumps({"sessao": sessao, "conversa": texto, "resumo_anterior": anterior},
                                  ensure_ascii=False), encoding="utf-8")
print(f"tokens_estimados_brutos={bruto:.0f} chars={len(texto)} chars_anterior={len(anterior or '')}")
