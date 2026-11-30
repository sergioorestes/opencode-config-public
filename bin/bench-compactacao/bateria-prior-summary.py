"""Bateria do `<prior-summary>`: a POSICAO dele no pedido muda a copia?

PERGUNTA, e ela nasceu de uma medicao, nao de palpite (auditoria de 2026-09-16 sobre o
`opencode.db`): nas sessoes do 27B compactando no `compactor/qwen35-9b`, a fracao de linhas
do resumo N que ja existiam no resumo N-1 SOBE ate saturar --

  ses_f5a305e65 .. 37% -> 60% -> 48% -> 68% -> 32% -> 74% -> 84% -> 100% -> 45%
  ses_f638ecc70 ..  7% -> 93% -> 86% -> 100%

Os dois 100% sao byte a byte identicos ao resumo anterior e vieram de entradas DIFERENTES
(24.315 contra 23.745 tokens; 22.479 contra 19.973). O sampler ja foi descartado como causa
pelo fatorial 2x2 de 2026-09-11 (`llama-launcher.sh`): com `presence 1.5` a copia de 0,993
aconteceu, e com `0.0` a similaridade maxima em 6 amostras foi 0,083. Sobra o PEDIDO.

O QUE ESTA BATERIA TESTA, e por que ela existe separada do `bench.py`: o binario monta o
pedido nesta ordem (`HP` no bundle, confirmada com uma unica ocorrencia da string no
executavel) --

    <conversation> ... </conversation>
    Here is the summary of the conversation before the <conversation> above:
    <prior-summary> ... </prior-summary>
    MERGE (as regras de combinacao)
    TEMPLATE (as oito secoes)

... ou seja o resumo anterior e a ULTIMA coisa antes das instrucoes. O `bench.py` monta ao
contrario: `monta_usuario` poe o `<prior-summary>` ANTES da `<conversation>`. Isso nao e
detalhe: e a diferenca entre "o texto a copiar esta colado nas regras" e "o texto a copiar
esta a 24k tokens de distancia". Toda a bancada anterior mediu a segunda forma, que NAO e a
de producao -- inclusive o fatorial que concluiu "nenhuma copia". A bateria abaixo mede as
tres formas com o MESMO payload, para que a comparacao seja de posicao e nao de sorte.

  A_producao ..... conversation -> prior-summary -> MERGE -> TEMPLATE   (o que roda hoje)
  B_topo ......... prior-summary -> conversation -> MERGE -> TEMPLATE   (o que o bench.py media)
  C_sem_anterior . conversation -> ancora -> TEMPLATE                   (ramo real do binario,
                                                                         o da PRIMEIRA compactacao)

A celula C nao e invencao: e o outro ramo do `HP`, palavra por palavra, usado quando a
sessao ainda nao tem resumo. Ela mede o teto do que se ganha tirando o `<prior-summary>` --
e o preco, porque o que ela nao carregar some para sempre.

METRICA PRINCIPAL: HERANCA POR LINHA (fracao das linhas do resumo novo que ja estavam no
anterior), a mesma da auditoria. O `checar-compactacao.py` usa sha1 + SequenceMatcher, que
so acusam depois que a catraca satura; a heranca enxerga 84% antes do 100%. As duas sao
impressas, porque o veredito do outro script fala na segunda.

USO (o 9B de producao nao serve: subir uma instancia PROPRIA, como o fatorial de 11/09 fez
na :8012, evita disputar CPU com a sessao e evita que o `reaper-compactor.timer` derrube o
posto no meio da bateria). A instancia, com os MESMOS flags do `compactor_args()` do
llama-launcher.sh -- menos a porta e o `-c`, que aqui so precisa caber o payload de ~25,5k:

    /usr/local/lib/ollama/llama-server \\
      --model ~/.ollama/imports/Qwen3.5-9B-IQ4_XS.gguf --alias qwen35-9b \\
      --host 127.0.0.1 --port 8012 -ngl 0 -c 32768 --cache-ram 0 \\
      -t 10 --threads-batch 20 -b 2048 -ub 2048 -fa on --parallel 1 --spec-type none \\
      --chat-template-file ~/.config/opencode/qwen35-compactor.jinja \\
      -rea off --reasoning-budget 0 \\
      --temp 0.2 --top-p 0.8 --top-k 20 --presence-penalty 0.0 \\
      --repeat-penalty 1.05 --repeat-last-n 256

    BENCH_BASE=http://127.0.0.1:8012/v1/chat/completions \\
    python3 bateria-prior-summary.py /tmp/bateria qwen35-9b 3600 3

O `-t 10 --threads-batch 20` aqui e deliberado e NAO contradiz o portao do launcher: a
bateria mede QUALIDADE, e rodar no perfil lento so multiplica as horas. Se o 27B estiver
trabalhando ao lado, a bateria rouba geracao dele -- rode com a sessao parada.

    argumentos: <dir_saida> <modelo> <timeout_s> [amostras_por_celula] [--temp=0.2]

CUSTO: cada amostra e uma compactacao inteira. Com os payloads reais de copia (~24k tokens
de entrada) o posto local leva 15-30 min por amostra, entao 3 celulas x 3 amostras sao 2 a 4
HORAS. Para uma passada rapida, `--amostras=1` ou um payload menor (`--payload=` aceita o
`payload_p50.json` que o `montar_payload.py` gera).
"""
import json
import sqlite3
import statistics
import sys
from difflib import SequenceMatcher
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))

# Do `bench.py` vem tudo que ja foi extraido do binario e conferido la: os prompts
# (SISTEMA/TEMPLATE/MERGE), as oito secoes em ingles e portugues, o cliente HTTP com a
# exigencia de `BENCH_BASE`, o tokenizador real e a guarda de truncamento. Reimplementar
# qualquer um deles aqui criaria uma segunda verdade para manter em sincronia.
from bench import (  # noqa: E402
    MARGEM_TEMPLATE,
    MERGE,
    SECOES,
    SISTEMA,
    TEMPLATE,
    contexto_servidor,
    guarda_truncamento,
    pedir,
    tokenizar,
)
from montar_payload import DB, serializa  # noqa: E402

# A frase do ramo SEM resumo anterior, copiada LITERALMENTE do `HP` no binario.
ANCORA = ("Create a new anchored summary from the conversation history in the <conversation> "
          "tags above so another coding agent can continue the work.")

CABECALHO_CONVERSA = "Here is the conversation so far:"
CABECALHO_ANTERIOR = "Here is the summary of the conversation before the <conversation> above:"


def bloco_conversa(conversa):
    return f"{CABECALHO_CONVERSA}\n\n<conversation>\n{conversa}\n</conversation>"


def bloco_anterior(anterior):
    return f"{CABECALHO_ANTERIOR}\n\n<prior-summary>\n{anterior}\n</prior-summary>"


def celula_a(pl):
    """Producao: identica ao `HP` do binario, incluindo os `\\n\\n` entre blocos."""
    return "\n\n".join([bloco_conversa(pl["conversa"]), bloco_anterior(pl["resumo_anterior"]),
                        MERGE, TEMPLATE])


def celula_b(pl):
    """O que o `bench.py` mede hoje: resumo anterior no TOPO."""
    return "\n\n".join([bloco_anterior(pl["resumo_anterior"]), bloco_conversa(pl["conversa"]),
                        MERGE, TEMPLATE])


def celula_c(pl):
    """Ramo real do binario quando nao ha resumo anterior. Sem MERGE, de proposito."""
    return "\n\n".join([bloco_conversa(pl["conversa"]), ANCORA, TEMPLATE])


CELULAS = [("A_producao", celula_a), ("B_topo", celula_b), ("C_sem_anterior", celula_c)]


def linhas(texto):
    return [l.strip() for l in texto.split("\n") if l.strip()]


def heranca(novo, anterior):
    """Fracao das linhas do resumo NOVO que ja estavam no anterior. 1.0 = nada de novo."""
    atuais = linhas(novo)
    if not atuais:
        return 0.0
    antes = set(linhas(anterior))
    return sum(1 for l in atuais if l in antes) / len(atuais)


def secao_arquivos(texto):
    """Chars da secao `Relevant Files`/`Arquivos Relevantes`, que e a ultima do template.

    E a secao que o fatorial de 11/09 usou como medida de EVIDENCIA: ela existe para o
    proximo agente nao reabrir arquivo ja lido, e e a primeira a encolher quando o modelo
    economiza. Sem ela a comparacao entre celulas viraria so tamanho total.
    """
    for marca in ("## Relevant Files", "## Arquivos Relevantes"):
        i = texto.find(marca)
        if i >= 0:
            return len(texto[i:])
    return 0


def pares_de_copia(conexao, limite=2):
    """Compactacoes que devolveram o resumo anterior INTEIRO, as mais recentes primeiro.

    Sao os casos que a auditoria achou. Reproduzi-los e o teste forte: se a celula A copia
    e a C nao, com a MESMA entrada que ja copiou em producao, a posicao explica o defeito.
    """
    porsessao = {}
    for mid, sid, t, d in conexao.execute(
            "select id,session_id,time_created,data from message "
            "where data like '%\"summary\":true%' order by time_created asc"):
        r = json.loads(d)
        if r.get("summary") is not True or r.get("mode") != "compaction":
            continue
        partes = [json.loads(p) for (p,) in conexao.execute(
            "select data from part where message_id=? order by time_created asc", (mid,))]
        texto = "".join(p.get("text") or "" for p in partes if p.get("type") == "text").strip()
        if len(texto) < 500:
            continue
        tk = r.get("tokens") or {}
        porsessao.setdefault(sid, []).append((mid, t, texto, tk.get("input") or 0))

    achados = []
    for sid, seq in porsessao.items():
        for i in range(1, len(seq)):
            if seq[i][2] == seq[i - 1][2]:
                achados.append({"sessao": sid, "mid": seq[i][0], "corte_ms": seq[i][1],
                                "copia": seq[i][2], "anterior": seq[i - 1][2],
                                "tokens_entrada_reais": seq[i][3]})
    achados.sort(key=lambda a: a["corte_ms"], reverse=True)
    return achados[:limite]


def transcricao(conexao, sid, corte_ms, alvo_tokens):
    """A conversa que a compactacao viu: mensagens antes do corte, cauda de ~alvo_tokens.

    Mesma regra do `montar_payload.transcricao_antes` (4 chars/token, cauda), reescrita aqui
    so porque aquela versao filtra por `summary is True` sem olhar o `mode` e este caminho
    precisa do corte por mensagem especifica.
    """
    blocos = []
    for mid, _t, d in conexao.execute(
            "select id,time_created,data from message where session_id=? and time_created<? "
            "order by time_created asc", (sid, corte_ms)):
        r = json.loads(d)
        if r.get("summary") is True:
            continue
        s = serializa(conexao, mid, r)
        if s.strip():
            blocos.append(s)
    texto = "\n\n".join(blocos)
    limite = max(alvo_tokens, 1) * 4
    return texto[-limite:] if len(texto) > limite else texto


def monta_payloads(destino, quantos=2):
    conexao = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    achados = pares_de_copia(conexao, quantos)
    if not achados:
        raise SystemExit("FALHOU: nenhum par de copia no banco. Passe --payload=<arquivo.json> "
                         "com um payload do montar_payload.py que tenha `resumo_anterior`.")
    caminhos = []
    for n, a in enumerate(achados, 1):
        pl = {"sessao": a["sessao"], "tokens_entrada_reais": a["tokens_entrada_reais"],
              "conversa": transcricao(conexao, a["sessao"], a["corte_ms"], a["tokens_entrada_reais"]),
              "resumo_anterior": a["anterior"], "referencia": a["copia"],
              "modelo_referencia": "copia_em_producao"}
        caminho = destino / f"payload_copia_{n}.json"
        caminho.write_text(json.dumps(pl, ensure_ascii=False), encoding="utf-8")
        caminhos.append(caminho)
        print(f"payload {n}: sessao={a['sessao'][:18]} entrada_real={a['tokens_entrada_reais']} tok "
              f"conversa={len(pl['conversa'])} chars anterior={len(pl['resumo_anterior'])} chars "
              f"(este par COPIOU em producao)", flush=True)
    return caminhos


def roda(pl, nome_celula, monta, modelo, timeout, temperatura, ctx, destino, indice):
    usuario = monta(pl)
    real = tokenizar(SISTEMA + "\n" + usuario)
    exato = real is not None
    esperado = real if exato else len(SISTEMA + usuario) // 4
    if ctx and esperado + MARGEM_TEMPLATE > ctx:
        print(f"PULADO [{nome_celula}#{indice}]: {esperado} tok (+{MARGEM_TEMPLATE} de folga) "
              f"nao cabem nos {ctx} do servidor. Suba o `-c` e rode de novo.", flush=True)
        return None
    try:
        seg, dados = pedir(modelo, SISTEMA, usuario, timeout, temperatura)
    except Exception as e:  # noqa: BLE001 — qualquer falha de rede vira amostra perdida, nao aborto
        print(f"FALHOU [{nome_celula}#{indice}]: {type(e).__name__}: {e}", flush=True)
        return None
    msg = (dados["choices"][0]["message"].get("content") or "")
    uso = dados.get("usage") or {}
    if not guarda_truncamento(f"{nome_celula}#{indice}", esperado, uso, ctx, exato):
        return None
    if not msg.strip():
        print(f"VAZIO [{nome_celula}#{indice}]: resposta sem texto em {seg:.0f}s.", flush=True)
        return None

    h = heranca(msg, pl["resumo_anterior"])
    ratio = SequenceMatcher(None, pl["resumo_anterior"], msg).ratio()
    faltando = [par[0] for par in SECOES if not any(v in msg for v in par)]
    arquivos = secao_arquivos(msg)
    (destino / f"saida_{nome_celula}_{indice}.md").write_text(msg, encoding="utf-8")
    print(f"[{nome_celula}#{indice}] tempo={seg:.0f}s heranca={h*100:.0f}% "
          f"similaridade={ratio:.3f} chars={len(msg)} arquivos={arquivos} "
          f"secoes_faltando={faltando or 'nenhuma'} "
          f"prompt_tok={uso.get('prompt_tokens')} saida_tok={uso.get('completion_tokens')}",
          flush=True)
    return {"celula": nome_celula, "heranca": h, "similaridade": ratio, "chars": len(msg),
            "arquivos": arquivos, "segundos": seg, "faltando": len(faltando),
            "identico": msg.strip() == pl["resumo_anterior"].strip()}


def mediana(valores):
    return statistics.median(valores) if valores else float("nan")


if __name__ == "__main__":
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    destino = Path(sys.argv[1])
    destino.mkdir(parents=True, exist_ok=True)
    modelo = sys.argv[2]
    timeout = int(sys.argv[3])
    amostras = 3
    temperatura = None
    payload_manual = None
    for arg in sys.argv[4:]:
        if arg.startswith("--temp="):
            temperatura = float(arg.split("=", 1)[1])
        elif arg.startswith("--amostras="):
            amostras = int(arg.split("=", 1)[1])
        elif arg.startswith("--payload="):
            payload_manual = Path(arg.split("=", 1)[1])
        elif arg.isdigit():
            amostras = int(arg)
        else:
            raise SystemExit(f"argumento desconhecido: {arg}\n{__doc__}")

    ctx = contexto_servidor()
    print(f"contexto do servidor: {ctx if ctx else 'NAO INFORMADO (checagem de teto desligada)'} tok",
          flush=True)

    if payload_manual:
        caminhos = [payload_manual]
    else:
        caminhos = monta_payloads(destino, quantos=1)

    resultados = []
    for caminho in caminhos:
        pl = json.loads(caminho.read_text(encoding="utf-8"))
        if not pl.get("resumo_anterior"):
            print(f"PULADO {caminho.name}: sem `resumo_anterior` — as celulas A e B nao existem "
                  f"para este payload.", flush=True)
            continue
        print(f"\n########## {caminho.name}  sessao={pl['sessao'][:18]}  "
              f"entrada_real={pl['tokens_entrada_reais']} tok ##########", flush=True)
        # ORDEM INTERCALADA (A B C, A B C, ...) e nao A A A, B B B: a maquina esquenta e a
        # disputa de CPU varia ao longo de horas, entao rodar uma celula inteira de uma vez
        # mede tambem o momento do dia. Mesmo cuidado do bracket A B B A das baterias de
        # 10/09 no llama-launcher.sh.
        for i in range(1, amostras + 1):
            for nome, monta in CELULAS:
                r = roda(pl, nome, monta, modelo, timeout, temperatura, ctx, destino, i)
                if r:
                    resultados.append(r)

    if not resultados:
        raise SystemExit("\nNenhuma amostra valida. Nada a concluir.")

    print("\n===== MEDIANAS POR CELULA =====", flush=True)
    print(f"{'celula':16} {'n':>2} {'heranca':>8} {'similar':>8} {'chars':>7} {'arquivos':>9} "
          f"{'seg':>6} {'identicos':>10}")
    por_celula = {}
    for nome, _ in CELULAS:
        amostrados = [r for r in resultados if r["celula"] == nome]
        if not amostrados:
            continue
        por_celula[nome] = amostrados
        print(f"{nome:16} {len(amostrados):>2} "
              f"{mediana([r['heranca'] for r in amostrados])*100:>7.0f}% "
              f"{mediana([r['similaridade'] for r in amostrados]):>8.3f} "
              f"{mediana([r['chars'] for r in amostrados]):>7.0f} "
              f"{mediana([r['arquivos'] for r in amostrados]):>9.0f} "
              f"{mediana([r['segundos'] for r in amostrados]):>6.0f} "
              f"{sum(1 for r in amostrados if r['identico']):>10}", flush=True)

    # VEREDITO deliberadamente FRACO: com 3 amostras por celula isto e indicio, nao prova.
    # O fatorial de 11/09 registrou a mesma ressalva sobre n=3 e ela continua valendo — o que
    # esta bateria decide e se vale gastar uma bateria maior, nao qual prompt entra.
    a = por_celula.get("A_producao")
    c = por_celula.get("C_sem_anterior")
    if a and c:
        ha, hc = mediana([r["heranca"] for r in a]), mediana([r["heranca"] for r in c])
        aa, ac = mediana([r["arquivos"] for r in a]), mediana([r["arquivos"] for r in c])
        print(f"\nINDICIO: heranca A={ha*100:.0f}% contra C={hc*100:.0f}%; "
              f"secao Arquivos A={aa:.0f} contra C={ac:.0f} chars.", flush=True)
        if ha - hc >= 0.2:
            print("A posicao/presenca do <prior-summary> EXPLICA parte da copia. Proximo passo: "
                  "bateria maior nas celulas A e B, e so entao mexer no pedido pelo "
                  "`experimental.session.compacting` (`output.prompt` substitui o prompt inteiro).",
                  flush=True)
        else:
            print("A copia NAO se explica pela posicao do <prior-summary> nestas amostras. "
                  "O suspeito passa a ser a FREQUENCIA de compactacao ou o modelo do posto — "
                  "nao gaste bateria em prompt de novo.", flush=True)
