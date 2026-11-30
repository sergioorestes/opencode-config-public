"""Reconstroi payloads REAIS de compactacao a partir do opencode.db.

Serializacao copiada de `XX` no binario (SessionCompaction): `[User]: ...`,
`[Assistant]: ...`, `[Assistant reasoning]: ...`, saida de tool truncada em
`lf` = 2000 caracteres com `\n[truncated]`.
"""
import json, sqlite3, time, sys
from pathlib import Path

DB = Path.home()/".local/share/opencode/opencode.db"
TRUNCA = 2000

def corta(t):
    return t if len(t) <= TRUNCA else t[:TRUNCA] + "\n[truncated]"

def serializa(conexao, mid, registro):
    partes = [json.loads(p) for (p,) in conexao.execute(
        "select data from part where message_id=? order by time_created asc", (mid,))]
    linhas = []
    papel = registro.get("role")
    for p in partes:
        tipo = p.get("type")
        if tipo == "text" and p.get("text"):
            marca = "[User]" if papel == "user" else "[Assistant]"
            linhas.append(f"{marca}: {p['text']}")
        elif tipo == "reasoning" and p.get("text"):
            linhas.append(f"[Assistant reasoning]: {p['text']}")
        elif tipo == "tool":
            est = p.get("state") or {}
            nome = p.get("tool")
            ent = json.dumps(est.get("input") or {}, ensure_ascii=False)
            sai = est.get("output") or ""
            if not isinstance(sai, str):
                sai = json.dumps(sai, ensure_ascii=False)
            linhas.append(f"[Tool {nome}]: {corta(ent)}\n[Result]: {corta(sai)}")
    return "\n".join(linhas)

def sessao_com_compactacao(conexao, dias=14):
    desde = int((time.time()-dias*86400)*1000)
    achados = []
    for mid, sid, t, d in conexao.execute(
        "select id,session_id,time_created,data from message where time_created>=? order by time_created asc",(desde,)):
        r = json.loads(d)
        if r.get("summary") is True and r.get("mode") == "compaction":
            tk = r.get("tokens") or {}
            ca = tk.get("cache") or {}
            ent = (tk.get("input") or 0)+(ca.get("read") or 0)+(ca.get("write") or 0)
            if ent > 0:
                achados.append((sid, mid, t, ent, r))
    return achados

def transcricao_antes(conexao, sid, corte_ms, alvo_tokens):
    """Junta as mensagens da sessao ANTES do corte, ate ~alvo_tokens (4 chars/token)."""
    linhas = []
    for mid, t, d in conexao.execute(
        "select id,time_created,data from message where session_id=? and time_created<? order by time_created asc",(sid, corte_ms)):
        r = json.loads(d)
        if r.get("summary") is True:
            continue
        s = serializa(conexao, mid, r)
        if s.strip():
            linhas.append(s)
    texto = "\n\n".join(linhas)
    limite = alvo_tokens*4
    if len(texto) > limite:
        texto = texto[-limite:]          # cauda, que e o que a compactacao ve
    return texto

if __name__ == "__main__":
    saida = Path(sys.argv[1])
    c = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    achados = sessao_com_compactacao(c)
    achados.sort(key=lambda x: x[3])
    # p50 e p90 por tamanho de entrada real
    escolhas = {"p50": achados[len(achados)//2], "p90": achados[int(len(achados)*0.9)]}
    for nome, (sid, mid, t, ent, r) in escolhas.items():
        texto = transcricao_antes(c, sid, t, ent)
        # resumo ANTERIOR da mesma sessao, para o teste de MERGE
        anterior = None
        for m2, t2, d2 in c.execute(
            "select id,time_created,data from message where session_id=? and time_created<? order by time_created desc",(sid, t)):
            r2 = json.loads(d2)
            if r2.get("summary") is True and r2.get("mode") == "compaction":
                partes = [json.loads(p) for (p,) in c.execute(
                    "select data from part where message_id=? order by time_created asc",(m2,))]
                tx = "".join(p.get("text") or "" for p in partes if p.get("type")=="text")
                if tx.strip():
                    anterior = tx
                break
        # resumo que o HAIKU/modelo da epoca produziu, para comparacao
        partes = [json.loads(p) for (p,) in c.execute(
            "select data from part where message_id=? order by time_created asc",(mid,))]
        referencia = "".join(p.get("text") or "" for p in partes if p.get("type")=="text")
        obj = {"sessao": sid, "tokens_entrada_reais": ent,
               "modelo_referencia": f"{r.get('providerID')}/{r.get('modelID')}",
               "conversa": texto, "resumo_anterior": anterior, "referencia": referencia}
        (saida/f"payload_{nome}.json").write_text(json.dumps(obj, ensure_ascii=False), encoding="utf-8")
        print(f"{nome}: sessao={sid} tokens_reais={ent} chars_conversa={len(texto)} "
              f"tem_anterior={anterior is not None} ref_chars={len(referencia)} ref_modelo={obj['modelo_referencia']}")
