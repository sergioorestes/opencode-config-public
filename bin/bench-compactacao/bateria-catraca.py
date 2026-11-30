"""Bateria da CATRACA: a copia do `<prior-summary>` se acumula ao longo dos ciclos?

PERGUNTA, deixada aberta pela `bateria-prior-summary.py` em 2026-09-16: com o mesmo payload
que copiou 100% em producao, nenhuma das 9 amostras isoladas reproduziu a copia (61%, 50% e
0% de heranca nas tres celulas). So que em producao a heranca SOBE ciclo a ciclo --

  ses_f5a305e65 .. 37% -> 60% -> 48% -> 68% -> 32% -> 74% -> 84% -> 100% -> 45%

-- e cada amostra daquela bateria comecava do zero, com UM resumo anterior escrito por outra
execucao. Se o mecanismo for cumulativo (o resumo N herda o vicio do N-1, que herdou do N-2),
um ciclo isolado nunca o enxerga. Esta bateria encadeia.

COMO: repete uma sessao real que copiou, compactacao por compactacao.

  ciclo 1 ....... conversa real ate a 1a compactacao -> ramo SEM resumo anterior (`HP`, ancora)
  ciclo k>=2 .... conversa real ENTRE a (k-1)a e a k-esima compactacao
                  + o resumo que ESTA BANCADA gerou no ciclo k-1 -> ramo de producao (celula A)

A conversa e a real, o resumo anterior e o da bancada: e isso que deixa a catraca acontecer
(ou nao) sozinha. Os prompts, a ordem dos blocos e o cliente HTTP vem da `bateria-prior-summary`
e do `bench.py`, para nao haver segunda verdade.

LEITURA: para cada ciclo imprime a heranca da bancada ao lado da heranca de PRODUCAO no mesmo
ciclo. Se a coluna da bancada subir e saturar como a de producao, o mecanismo e cumulativo e
reproduzivel -- e da para testar remedio em cima. Se ficar baixa e plana, a copia de producao
depende de algo que a bancada nao tem (ordem real das mensagens, poda do OpenCode, sorte).
Uma cadeia so e UMA trajetoria: `--cadeias=2` roda duas, intercaladas por ciclo.

USO: a mesma instancia propria da `bateria-prior-summary.py` (ver o cabecalho dela), com `-c`
de pelo menos 40960, porque o maior pedido desta sessao passou de 27k:

    BENCH_BASE=http://127.0.0.1:8012/v1/chat/completions \\
    python3 bateria-catraca.py /tmp/catraca qwen35-9b 3600 [--cadeias=1] [--sessao=ses_f5a305e65]
    python3 bateria-catraca.py /tmp/catraca qwen35-9b 3600 --seco   # so monta e conta tokens

`--contexto-producao` anexa ao pedido os `output.context` dos plugins de PRODUCAO
(`idioma-pt-br.ts`, `resumo-com-conteudo.ts`), extraidos executando o gancho deles. DESLIGADO por
padrao, para a cadeia continuar comparavel com as de 16/09, que rodaram sem ele. Por que existe: na
primeira cadeia a bancada herdou MAIS que a producao em 8 de 9 ciclos, e a producao tem esses dois
textos no pedido -- o `resumo-com-conteudo` exige registrar o conteudo dos arquivos lidos, um motivo
plausivel para ela reescrever mais. Sem eles, bancada e producao nao pedem a mesma coisa.

CUSTO: 10 ciclos a 15-30 min cada = 3 a 5 HORAS por cadeia. Rode com a sessao do 27B parada.
"""
import json
import sqlite3
import subprocess
import sys
from difflib import SequenceMatcher
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))

import importlib.util  # noqa: E402

# O nome do arquivo tem hifen, entao `import` direto nao serve.
_spec = importlib.util.spec_from_file_location("bateria_prior_summary", AQUI / "bateria-prior-summary.py")
_bps = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_bps)
celula_a, celula_c, heranca, secao_arquivos = _bps.celula_a, _bps.celula_c, _bps.heranca, _bps.secao_arquivos

from bench import (  # noqa: E402
    MARGEM_TEMPLATE, SECOES, SISTEMA, contexto_servidor, guarda_truncamento, pedir, tokenizar)
from montar_payload import DB, serializa  # noqa: E402

SESSAO_PADRAO = "ses_f5a305e65"

PLUGINS_DE_PRODUCAO = ["idioma-pt-br.ts", "resumo-com-conteudo.ts"]

EXTRAI_CONTEXTO_JS = """
const saida = [];
for (const f of JSON.parse(process.argv.at(-1))) {
  const mod = await import(f);
  for (const fabrica of Object.values(mod)) {
    if (typeof fabrica !== "function") continue;
    const hooks = await fabrica({ client: {}, directory: "/tmp", project: {}, worktree: "/tmp", $: null });
    const h = hooks?.["experimental.session.compacting"];
    if (!h) continue;
    const out = { context: [], prompt: undefined };
    await h({ sessionID: "bancada" }, out);
    saida.push(...out.context);
  }
}
console.log(JSON.stringify(saida));
"""


def contexto_de_producao():
    """Os `output.context` que os plugins de producao anexam ao pedido de compactacao, obtidos
    EXECUTANDO o gancho deles -- copiar o texto a mao criaria uma segunda verdade."""
    caminhos = [str(AQUI.parents[1] / "plugin" / f) for f in PLUGINS_DE_PRODUCAO]
    bun = Path.home() / ".bun/bin/bun"
    r = subprocess.run([str(bun), "-e", EXTRAI_CONTEXTO_JS, json.dumps(caminhos)],
                       capture_output=True, text=True, timeout=120)
    try:
        textos = json.loads(r.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        raise SystemExit(f"FALHOU: nao extraiu o contexto dos plugins: {r.stderr[-400:]}")
    if len(textos) != len(PLUGINS_DE_PRODUCAO):
        raise SystemExit(f"FALHOU: esperava {len(PLUGINS_DE_PRODUCAO)} textos de contexto, vieram {len(textos)}")
    return textos


def compactacoes(conexao, prefixo):
    linha = conexao.execute("select id from session where id like ?", (prefixo + "%",)).fetchone()
    if not linha:
        raise SystemExit(f"FALHOU: nenhuma sessao comeca com {prefixo}")
    sid = linha[0]
    seq = []
    for mid, t, d in conexao.execute(
            "select id,time_created,data from message where session_id=? "
            "and data like '%\"summary\":true%' order by time_created asc", (sid,)):
        r = json.loads(d)
        if r.get("summary") is not True or r.get("mode") != "compaction":
            continue
        partes = [json.loads(p) for (p,) in conexao.execute(
            "select data from part where message_id=? order by time_created asc", (mid,))]
        texto = "".join(p.get("text") or "" for p in partes if p.get("type") == "text").strip()
        seq.append({"corte_ms": t, "texto": texto,
                    "tokens_entrada": (r.get("tokens") or {}).get("input") or 0})
    return sid, seq


def conversa_entre(conexao, sid, inicio_ms, fim_ms, alvo_tokens):
    """Mensagens nao-resumo em [inicio, fim), cauda de ~alvo_tokens (4 chars/token, como a
    `transcricao` da bateria-prior-summary)."""
    blocos = []
    for mid, _t, d in conexao.execute(
            "select id,time_created,data from message where session_id=? and time_created>=? "
            "and time_created<? order by time_created asc", (sid, inicio_ms, fim_ms)):
        r = json.loads(d)
        if r.get("summary") is True:
            continue
        s = serializa(conexao, mid, r)
        if s.strip():
            blocos.append(s)
    texto = "\n\n".join(blocos)
    limite = max(alvo_tokens, 1) * 4
    return texto[-limite:] if len(texto) > limite else texto


def ciclo(k, pl, modelo, timeout, ctx, destino, cadeia, seco, contexto=()):
    # O binario anexa o `output.context` dos plugins no fim do pedido nos DOIS ramos (com e sem
    # resumo anterior), separado por linha em branco como os blocos do `HP`.
    usuario = "\n\n".join([celula_c(pl) if k == 1 else celula_a(pl), *contexto])
    real = tokenizar(SISTEMA + "\n" + usuario)
    exato = real is not None
    esperado = real if exato else len(SISTEMA + usuario) // 4
    rotulo = f"c{cadeia}#{k}"
    if ctx and esperado + MARGEM_TEMPLATE > ctx:
        print(f"PULADO [{rotulo}]: {esperado} tok nao cabem nos {ctx} do servidor.", flush=True)
        return None
    if seco:
        print(f"[{rotulo}] seco: {esperado} tok ({'exato' if exato else 'chars/4'})", flush=True)
        return pl.get("resumo_anterior") or ""
    try:
        seg, dados = pedir(modelo, SISTEMA, usuario, timeout)
    except Exception as e:  # noqa: BLE001 — ciclo perdido quebra a cadeia, mas nao aborta as outras
        print(f"FALHOU [{rotulo}]: {type(e).__name__}: {e}", flush=True)
        return None
    msg = dados["choices"][0]["message"].get("content") or ""
    uso = dados.get("usage") or {}
    if not guarda_truncamento(rotulo, esperado, uso, ctx, exato) or not msg.strip():
        print(f"INVALIDO [{rotulo}]: truncado ou vazio em {seg:.0f}s; cadeia interrompida.", flush=True)
        return None
    (destino / f"resumo_c{cadeia}_{k:02d}.md").write_text(msg, encoding="utf-8")
    anterior = pl.get("resumo_anterior") or ""
    h = heranca(msg, anterior) if anterior else 0.0
    ratio = SequenceMatcher(None, anterior, msg).ratio() if anterior else 0.0
    faltando = [par[0] for par in SECOES if not any(v in msg for v in par)]
    print(f"[{rotulo}] tempo={seg:.0f}s heranca={h*100:.0f}% similaridade={ratio:.3f} "
          f"identico={msg.strip() == anterior.strip()} chars={len(msg)} "
          f"arquivos={secao_arquivos(msg)} secoes_faltando={faltando or 'nenhuma'} "
          f"prompt_tok={uso.get('prompt_tokens')}", flush=True)
    return msg


if __name__ == "__main__":
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    destino = Path(sys.argv[1])
    destino.mkdir(parents=True, exist_ok=True)
    modelo, timeout = sys.argv[2], int(sys.argv[3])
    cadeias, prefixo, seco, com_contexto = 1, SESSAO_PADRAO, False, False
    for arg in sys.argv[4:]:
        if arg.startswith("--cadeias="):
            cadeias = int(arg.split("=", 1)[1])
        elif arg.startswith("--sessao="):
            prefixo = arg.split("=", 1)[1]
        elif arg == "--seco":
            seco = True
        elif arg == "--contexto-producao":
            com_contexto = True
        else:
            raise SystemExit(f"argumento desconhecido: {arg}\n{__doc__}")

    conexao = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    sid, seq = compactacoes(conexao, prefixo)
    if len(seq) < 3:
        raise SystemExit(f"FALHOU: {sid} tem {len(seq)} compactacao(oes); a catraca pede 3 ou mais.")
    producao = [None] + [heranca(seq[k]["texto"], seq[k - 1]["texto"]) for k in range(1, len(seq))]
    ctx = contexto_servidor()
    contexto = contexto_de_producao() if com_contexto else []
    print(f"sessao={sid} ciclos={len(seq)} cadeias={cadeias} contexto_servidor={ctx} "
          f"contexto_producao={'sim' if contexto else 'nao'}", flush=True)

    anteriores = {c: None for c in range(1, cadeias + 1)}
    vivas = set(anteriores)
    resultados = {c: [] for c in anteriores}
    inicio = 0
    # INTERCALADO POR CICLO (c1#k, c2#k, c1#k+1, ...), pelo mesmo motivo da outra bateria: a
    # maquina muda ao longo das horas, e rodar uma cadeia inteira antes da outra mede o relogio.
    for k, comp in enumerate(seq, 1):
        conversa = conversa_entre(conexao, sid, inicio, comp["corte_ms"], comp["tokens_entrada"])
        inicio = comp["corte_ms"]
        for c in sorted(vivas):
            pl = {"conversa": conversa, "resumo_anterior": anteriores[c]}
            msg = ciclo(k, pl, modelo, timeout, ctx, destino, c, seco, contexto)
            if msg is None:
                vivas.discard(c)
                continue
            h = heranca(msg, anteriores[c]) if anteriores[c] else None
            resultados[c].append(h)
            anteriores[c] = msg
        if not vivas:
            break

    if seco:
        raise SystemExit(0)
    print("\n===== HERANCA POR CICLO: bancada x producao =====", flush=True)
    print("ciclo  producao  " + "  ".join(f"cadeia{c}" for c in resultados))
    for k in range(len(seq)):
        prod = "-" if producao[k] is None else f"{producao[k]*100:.0f}%"
        cols = []
        for c in resultados:
            v = resultados[c][k] if k < len(resultados[c]) else "x"
            cols.append(f"{'-' if v is None else ('x' if v == 'x' else f'{v*100:.0f}%'):>7}")
        print(f"{k+1:>5}  {prod:>8}  " + "  ".join(cols))
