"""Bateria do REMEDIO para a catraca: um `output.context` a mais faz o ciclo que copia parar de copiar?

ORIGEM: `docs/catraca-compactacao-20260916.md`. A `bateria-catraca.py` reproduziu a copia de
producao: na sessao `ses_f5a305e65`, o ciclo 9 devolveu o resumo anterior byte a byte na bancada e
em producao. A hipotese viva e que trecho de INVESTIGACAO sem escrita em arquivo (38 `bash`, zero
`write`/`edit`, zero `todo` no ciclo 9) e lido pelo modelo como "nada mudou". Aquele pedido virou
alvo reproduzivel; esta bateria o usa.

DUAS CELULAS, MESMO PEDIDO:

  CONTROLE ... conversa real entre a 8a e a 9a compactacao + `<prior-summary>` = o
               `resumo_c1_08.md` que a bancada gerou + MERGE + TEMPLATE + os dois `output.context`
               que os plugins de PRODUCAO anexam (`idioma-pt-br.ts`, `resumo-com-conteudo.ts`),
               extraidos executando o gancho deles, nao copiados a mao.
  REMEDIO .... o mesmo + um terceiro `output.context` (`ACHADOS`, abaixo).

POR QUE `output.context` E NAO MEXER NO MERGE: e o unico canal que um plugin tem sem destruir o
resumo ancorado -- `output.prompt` substitui o prompt inteiro E o `previousSummary` junto (ver o
comentario do `plugin/idioma-pt-br.ts`). Um remedio que so funcione editando o MERGE nao e
implantavel; testar um assim mediria a coisa errada.

LEITURA: o remedio so conta se o CONTROLE copiar (senao o alvo nao se reproduziu nesta rodada e nada
se conclui) e o REMEDIO deixar de copiar SEM perder secao e SEM encolher `Relevant Files`. Os textos
ficam salvos: a pergunta "os achados dos 38 comandos entraram?" e lida no arquivo, nao por metrica.

USO (instancia propria na :8012, como nas outras baterias):

    BENCH_BASE=http://127.0.0.1:8012/v1/chat/completions \\
    python3 bateria-remedio.py <saida> qwen35-9b 3600 <dir_da_catraca> [--amostras=2] [--ciclo=9]

<dir_da_catraca> e onde estao os `resumo_c1_NN.md` da `bateria-catraca.py`.
"""
import importlib.util
import sqlite3
import sys
from difflib import SequenceMatcher
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))

_spec = importlib.util.spec_from_file_location("bateria_catraca", AQUI / "bateria-catraca.py")
_cat = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_cat)

from bench import MARGEM_TEMPLATE, SECOES, SISTEMA, contexto_servidor, guarda_truncamento, pedir, tokenizar  # noqa: E402
from montar_payload import DB  # noqa: E402

ACHADOS = (
    "ADDITIONAL REQUIREMENT for combining with the <prior-summary>: investigation is progress. When "
    "the <conversation> contains commands, searches or file reads whose results are not already in "
    "the <prior-summary>, record those results -- what was checked, what was found, what was ruled "
    "out, with the exact commands, outputs, values and paths -- in the sections where they belong, "
    "EVEN IF no file was changed and no task was completed. Returning the <prior-summary> unchanged "
    "is correct only when the <conversation> produced no information that the summary lacks; if it "
    "did, the new summary must differ from the <prior-summary>."
)


def amostra(nome, usuario, anterior, modelo, timeout, ctx, destino, i):
    real = tokenizar(SISTEMA + "\n" + usuario)
    exato = real is not None
    esperado = real if exato else len(SISTEMA + usuario) // 4
    rotulo = f"{nome}#{i}"
    if ctx and esperado + MARGEM_TEMPLATE > ctx:
        print(f"PULADO [{rotulo}]: {esperado} tok nao cabem nos {ctx} do servidor.", flush=True)
        return None
    try:
        seg, dados = pedir(modelo, SISTEMA, usuario, timeout)
    except Exception as e:  # noqa: BLE001 — amostra perdida, nao aborto
        print(f"FALHOU [{rotulo}]: {type(e).__name__}: {e}", flush=True)
        return None
    msg = dados["choices"][0]["message"].get("content") or ""
    uso = dados.get("usage") or {}
    if not guarda_truncamento(rotulo, esperado, uso, ctx, exato) or not msg.strip():
        print(f"INVALIDO [{rotulo}]: truncado ou vazio em {seg:.0f}s.", flush=True)
        return None
    (destino / f"saida_{nome}_{i}.md").write_text(msg, encoding="utf-8")
    r = {"celula": nome, "heranca": _cat.heranca(msg, anterior),
         "similaridade": SequenceMatcher(None, anterior, msg).ratio(),
         "identico": msg.strip() == anterior.strip(), "chars": len(msg),
         "arquivos": _cat.secao_arquivos(msg),
         "faltando": [par[0] for par in SECOES if not any(v in msg for v in par)], "segundos": seg}
    print(f"[{rotulo}] tempo={seg:.0f}s heranca={r['heranca']*100:.0f}% similaridade={r['similaridade']:.3f} "
          f"identico={r['identico']} chars={r['chars']} arquivos={r['arquivos']} "
          f"secoes_faltando={r['faltando'] or 'nenhuma'} prompt_tok={uso.get('prompt_tokens')}", flush=True)
    return r


if __name__ == "__main__":
    if len(sys.argv) < 5:
        raise SystemExit(__doc__)
    destino = Path(sys.argv[1])
    destino.mkdir(parents=True, exist_ok=True)
    modelo, timeout, dir_catraca = sys.argv[2], int(sys.argv[3]), Path(sys.argv[4])
    amostras, ciclo = 2, 9
    for arg in sys.argv[5:]:
        if arg.startswith("--amostras="):
            amostras = int(arg.split("=", 1)[1])
        elif arg.startswith("--ciclo="):
            ciclo = int(arg.split("=", 1)[1])
        else:
            raise SystemExit(f"argumento desconhecido: {arg}\n{__doc__}")

    anterior_arq = dir_catraca / f"resumo_c1_{ciclo - 1:02d}.md"
    if not anterior_arq.exists():
        raise SystemExit(f"FALHOU: {anterior_arq} nao existe; rode a bateria-catraca antes.")
    anterior = anterior_arq.read_text(encoding="utf-8")

    conexao = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    sid, seq = _cat.compactacoes(conexao, _cat.SESSAO_PADRAO)
    comp = seq[ciclo - 1]
    conversa = _cat.conversa_entre(conexao, sid, seq[ciclo - 2]["corte_ms"], comp["corte_ms"],
                                   comp["tokens_entrada"])
    base = _cat.celula_a({"conversa": conversa, "resumo_anterior": anterior})
    producao = _cat.contexto_de_producao()
    celulas = [("CONTROLE", "\n\n".join([base, *producao])),
               ("REMEDIO", "\n\n".join([base, *producao, ACHADOS]))]
    (destino / "pedido_REMEDIO.txt").write_text(celulas[1][1], encoding="utf-8")

    ctx = contexto_servidor()
    print(f"sessao={sid} ciclo={ciclo} anterior={anterior_arq.name} amostras={amostras} "
          f"contexto_servidor={ctx}", flush=True)
    resultados = []
    # Intercalado (C R C R), pelo mesmo motivo das outras baterias.
    for i in range(1, amostras + 1):
        for nome, usuario in celulas:
            r = amostra(nome, usuario, anterior, modelo, timeout, ctx, destino, i)
            if r:
                resultados.append(r)

    print("\n===== RESUMO =====", flush=True)
    for nome, _ in celulas:
        rs = [r for r in resultados if r["celula"] == nome]
        if not rs:
            print(f"{nome}: nenhuma amostra valida")
            continue
        print(f"{nome}: n={len(rs)} identicos={sum(r['identico'] for r in rs)} "
              f"heranca={[round(r['heranca']*100) for r in rs]} arquivos={[r['arquivos'] for r in rs]} "
              f"secoes_faltando={[len(r['faltando']) for r in rs]}")
