"""Bench de compactacao: manda payloads REAIS do opencode.db ao modelo local.

Prompts copiados LITERALMENTE do opencode.exe (SessionCompaction):
  SISTEMA   -> a string `re`
  TEMPLATE  -> a string `sf`
  MERGE     -> a string `ZX`
"""
import json, sys, time, urllib.request
from difflib import SequenceMatcher
from pathlib import Path

# O endpoint e configuravel porque o candidato nem sempre e servido pelo Ollama: uma
# instancia PROPRIA de llama-server escapa do escalonador dele, que mantem um runner so
# quando nao ha GPU utilizavel. `BENCH_BASE` aponta para o /v1/chat/completions alvo.
import os

# === `BENCH_BASE` VIROU OBRIGATORIA — 2026-09-11 =================================
# O default silencioso era `http://localhost:11434`, ou seja o OLLAMA, que e o UNICO
# endpoint desta maquina que corta prompt sem erro. Rodar o bench esquecendo a variavel
# media QUALIDADE sobre entrada truncada, e este script existe justamente para decidir
# qual modelo aguenta compactar: um veredito assim reprova o modelo por uma entrada que
# ele nunca recebeu. Medido em 2026-09-11: 4 eventos em 7 dias no journal do ollama, o
# pior mandando 18.031 tokens e o modelo vendo 4.352 (76% descartado).
#
# A `guarda_truncamento` abaixo DETECTA o corte depois do fato. Isto evita o fato: o
# default apontava para a armadilha, entao nao ha default.
#
# A CHECAGEM NAO MORA AQUI, e sim no `pedir()`, porque o `so_p50.py` (e qualquer outro
# consumidor) importa deste modulo no nivel de topo — abortar no import quebraria quem so
# queria `SISTEMA`, `monta_usuario` ou `SECOES`. E usa `SystemExit`, que o `except
# Exception` do laco principal NAO captura: sem isso a falha viraria uma linha
# "FALHOU apos timeout/erro" por payload, que e o disfarce errado para um erro de operador.
_BASE_PADRAO_PROIBIDO = "http://localhost:11434/v1/chat/completions"
BASE = os.environ.get("BENCH_BASE") or _BASE_PADRAO_PROIBIDO
BASE_EXPLICITA = bool(os.environ.get("BENCH_BASE"))

SISTEMA = """You are a context summarization agent. You are given a conversation between a user and an agent. Your goal is to produce a structured summary matching the format specified so another coding agent can continue the work.

Always follow the exact output structure requested by the user prompt. Keep every section, preserve exact file paths and identifiers when known, and prefer terse bullets over paragraphs.

Do not continue the conversation. Do not respond to any questions in the conversation. Only output the structured summary in the exact format requested by the user prompt. Respond in the same language as the conversation."""

TEMPLATE = """Output exactly the Markdown structure shown inside <template> and keep the section order unchanged. Do not include the <template> tags in your response.
<template>
## Objective
- [one or two brief sentences describing what the user is trying to accomplish]

## Important Details
- [constraints/preferences, decisions and why, important facts/assumptions, exact context needed to continue, or "(none)"]

## Work State
### Completed
- [finished work, verified facts, or changes made; otherwise "(none)"]

### Active
- [current work, partial changes, or investigation state; otherwise "(none)"]

### Blocked
- [blockers, failing commands, or unknowns; otherwise "(none)"]

## Next Move
1. [immediate concrete action, or "(none)"]
2. [next action if known, or "(none)"]

## Relevant Files
- [file or directory path: why it matters, or "(none)"]
</template>

Rules:
- Keep every section, even when empty.
- Use terse bullets, not prose paragraphs.
- Preserve exact file paths, symbols, commands, error strings, URLs, and identifiers when known.
- Do not mention the summary process or that context was compacted."""

MERGE = """The <prior-summary> summarizes everything that happened before the <conversation>. Construct a new summary that combines both. The <prior-summary> is discarded after this: anything you do not carry into the new summary is lost.

When combining:
- Carry forward objectives, constraints, user directives, decisions, and parallel workstreams from the <prior-summary> even when the <conversation> does not mention them. Drop only what is finished and no longer needed.
- The <conversation> is more recent than the <prior-summary>. Where they conflict, the conversation wins: state the corrected fact and drop the old claim.
- Add new progress, decisions, constraints, and context from the conversation.
- Move completed work from "Active" to "Completed".
- If a blocker has been resolved, update the summary to reflect that while keeping any details still needed to continue the work.
- Update "Objective" and "Next Move" to reflect the current work state."""


# === GUARDA DE TRUNCAMENTO — 2026-09-11 ==========================================
# O `BASE` acima cai no OLLAMA por default, e o Ollama corta prompt que nao cabe no
# `num_ctx` SEM erro: a chamada volta 200, com resposta plausivel, sobre uma entrada que o
# modelo nunca viu inteira. O aviso existe so no `journalctl -u ollama`, que ninguem olha
# durante a bancada.
#
# MEDIDO em 2026-09-11, quatro eventos em 7 dias no journal, todos do blob de 986 MB (o
# 1.5B). O pior mandou 18.031 tokens e o modelo viu 4.352 — 76% descartado. Dois deles, as
# 01:09 e 01:13 de 10/09, tem prompt IDENTICO de 18.031 com limites 4352 e depois 8448: e a
# assinatura de rodar a mesma carga duas vezes mexendo no `num_ctx` no meio, ou seja
# BANCADA, nao producao.
#
# POR QUE ISTO IMPORTA AQUI E NAO EM OUTRO LUGAR: este script existe para decidir QUAL
# modelo aguenta compactar. Um veredito tirado de uma rodada truncada reprova o modelo por
# uma entrada que ele nunca recebeu. O dado ja estava na tela — o `prompt_tokens` impresso
# abaixo vinha menor — mas sem comparacao com o esperado ninguem repara.
#
# A MARGEM E FOLGADA DE PROPOSITO: `aprox` e uma estimativa por chars/4, que erra facil 15%
# para mais ou para menos conforme o idioma e a quantidade de codigo no payload. 0.7 nao
# dispara por erro de estimativa e dispara com sobra nos cortes reais, que sao de 54% a 76%.
#
# SEM `prompt_tokens` na resposta a guarda AVISA em vez de aprovar: servidor que nao informa
# uso nao pode ser conferido, e silencio nao e prova de que coube.
FRACAO_MINIMA = 0.7

# RAZAO_MAX_SAIDA — acima disto o resumo nao e um resumo, e uma parafrase longa.
#
# QUINTA CLASSE DE FALHA (2026-09-11), irma da "curto demais" do checar-compactacao.py e
# pelo mesmo motivo: existe um modo de falha que passa VERDE em todas as classes antigas.
# O candidato entrega as seis secoes, nao copia o resumo anterior, nao encosta em teto
# nenhum — e escreve o DOBRO da referencia. Para um compactador isso e o trabalho ao
# contrario: ele gasta justamente o contexto que deveria poupar, e a falha so aparecia
# para quem reparasse na linha `tamanho:` impressa logo abaixo.
#
# O numero saiu da bancada de 2026-09-11, medido nos ARQUIVOS salvos em saida_*.md — que
# sao o artefato que alguem inspeciona — e nao na linha `saida_chars` impressa na hora:
#
#   anthropic/claude-haiku-4-5 (referencia)   1,00x por definicao
#   qwen3.8-27b                               1,01x (p50)  0,94x (p90)
#   qwen35-9b                                 0,88x (p50)  1,51x (p90)
#
# 1.4 fica entre o pior "bom" medido (1,01x) e o unico "ruim" (1,51x). A base e ESTREITA,
# e vale dizer: UMA amostra reprovada, nao um conjunto. Se um candidato futuro cair entre
# 1,1x e 1,4x, o numero merece ser revisto com mais dados em vez de defendido.
#
# CUIDADO ao recalibrar: naquela run o p50 do 9B imprimiu `saida_chars=10181` e gravou um
# arquivo de 4373 chars, com `completion_tokens=2759`. Os dois numeros nao foram
# reconciliados. O p90 bateu exato (12023), entao o caminho de escrita funciona. Enquanto
# isso nao for explicado, calibre pelo ARQUIVO: ele e o que se pode reler e conferir.
RAZAO_MAX_SAIDA = 1.4

# Quanto do contexto o prompt precisa ocupar para ser considerado "encostado no teto".
FRACAO_TETO = 0.9
# Folga para o chat template: `/tokenize` mede a concatenacao crua, e o prompt real
# leva alguns tokens a mais de marcadores de papel. Undercount empurraria o pre-voo a
# aprovar um payload que nao cabe, entao a folga entra do lado seguro.
MARGEM_TEMPLATE = 64


# === O ESPERADO VEM DO SERVIDOR, NAO DE chars/4 — 2026-09-11 ====================
# A guarda abaixo comparava o `prompt_tokens` devolvido contra `aprox`, uma estimativa
# por chars/4. Isso protege quando `aprox` esta certo ou alto demais, e NAO protege
# quando `aprox` erra para baixo — que foi o caso medido no 9B em 2026-09-11:
#
#   payload p50 -> 38.199 chars -> aprox 9.549 tok -> o servidor contou 20.818
#
# Densidade real de 1,84 char/tok, 2,2x pior que o chute. Com `aprox` subestimado o
# piso `aprox * 0.7` vira 6.684 tokens: QUALQUER corte passa por bom. O p90 do mesmo
# payload da ~52.900 tokens contra um `-c 40960`, ou seja nao cabe, e se o servidor
# truncasse em silencio a guarda aprovaria 40.960 contra um piso de 16.992.
#
# Os dois endpoints sao do llama-server e nao existem no Ollama. A ausencia deles NAO
# derruba o bench: rebaixa a checagem para a heuristica antiga e diz isso em voz alta.
RAIZ = BASE.split("/v1/")[0] if "/v1/" in BASE else BASE.rsplit("/", 1)[0]


def _json_curto(caminho, corpo=None, timeout=60):
    try:
        dados = json.dumps(corpo).encode("utf-8") if corpo is not None else None
        req = urllib.request.Request(RAIZ + caminho, data=dados,
            headers={"Content-Type": "application/json", "Authorization": "Bearer ollama"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read())
    except Exception:
        return None


def contexto_servidor():
    """Tokens de contexto do slot, ou None se o servidor nao informa."""
    p = _json_curto("/props", timeout=20)
    if not isinstance(p, dict):
        return None
    n = (p.get("default_generation_settings") or {}).get("n_ctx") or p.get("n_ctx")
    return int(n) if isinstance(n, (int, float)) and n > 0 else None


def tokenizar(texto):
    """Contagem REAL de tokens pelo tokenizer do modelo, ou None se indisponivel.
    Mede a concatenacao crua — ver MARGEM_TEMPLATE."""
    r = _json_curto("/tokenize", {"content": texto})
    if not isinstance(r, dict):
        return None
    toks = r.get("tokens")
    return len(toks) if isinstance(toks, list) else None


def guarda_truncamento(nome, esperado, uso, ctx=None, exato=False):
    """`esperado` e a contagem REAL quando `exato`, senao o chute chars/4.
    `ctx` e o contexto do servidor, quando conhecido."""
    prompt_tokens = uso.get("prompt_tokens")
    if prompt_tokens is None:
        print(f"AVISO [{nome}]: a resposta nao trouxe `prompt_tokens`; NAO foi possivel "
              f"conferir truncamento. Trate o resultado como nao verificado.", flush=True)
        return True

    # SINAL 1 — o prompt encostou no teto do contexto e sabidamente nao cabia. Essa e a
    # assinatura do corte silencioso: o servidor descarta o excedente e processa
    # exatamente o que cabe. Independe da razao abaixo DE PROPOSITO, porque e justamente
    # quando `esperado` esta subestimado que a razao aprova o corte.
    #
    # NAO exige saber que o payload nao cabia. Essa era a versao errada desta guarda: com
    # `esperado` vindo de chars/4 e subestimado, `esperado > ctx` e falso justamente nos
    # casos que importam. Quando a contagem NAO e exata, encostar no teto ja basta —
    # silencio nao e prova de que coube, que e a mesma regra do ramo sem `prompt_tokens`.
    # Com contagem exata a razao do SINAL 2 resolve, entao ali so o excesso declarado vale.
    encostou = bool(ctx) and prompt_tokens >= ctx * FRACAO_TETO
    if encostou and (esperado > ctx or not exato):
        if exato:
            diag = (f"O payload tem {esperado} tok e o servidor so tem {ctx} de contexto")
        else:
            diag = (f"O payload nao pode ser medido (estimativa chars/4: ~{esperado} tok) e o "
                    f"prompt encostou no teto de {ctx}")
        print(f"FALHOU [{nome}]: PROMPT NO TETO DO CONTEXTO. {diag}; contou {prompt_tokens}. "
              f"Ou o excedente foi descartado sem erro na API, ou nao sobrou contexto para a "
              f"resposta. O resultado deste payload NAO vale e foi descartado.", flush=True)
        print(f"   BASE={BASE}", flush=True)
        print(f"   Suba o contexto do servidor (`-c` do llama-server) para pelo menos "
              f"{max(esperado, ctx) + MARGEM_TEMPLATE} e rode de novo.", flush=True)
        return False

    # SINAL 2 — razao contra o esperado. Vale sozinho quando o servidor nao informa o
    # contexto; com `exato` a comparacao deixa de ser heuristica.
    if prompt_tokens >= esperado * FRACAO_MINIMA:
        return True
    pct = 100 - int(prompt_tokens / esperado * 100)
    print(f"FALHOU [{nome}]: PROMPT TRUNCADO. Mandei {'' if exato else '~'}{esperado} tok e "
          f"o servidor contou {prompt_tokens} — ~{pct}% descartado, sem erro na API. "
          f"O resultado deste payload NAO vale e foi descartado.", flush=True)
    print(f"   BASE={BASE}", flush=True)
    print(f"   Se for o Ollama, o corte e silencioso: suba o `num_ctx` do tag ou aponte "
          f"`BENCH_BASE` para um llama-server com `-c` suficiente. Confira com "
          f"`journalctl -u ollama | grep 'truncating input prompt'`.", flush=True)
    return False


def guarda_tamanho(nome, msg, referencia, modelo_referencia=None):
    """Devolve a razao quando o resumo passa do teto (reprovado), senao None.

    Separada e pura para ser testavel sem subir modelo: e a mesma razao de ser das
    outras guardas — o criterio precisa poder ser conferido sozinho."""
    ref = len(referencia or "")
    if ref <= 0:
        return None
    razao = len(msg) / ref
    if razao <= RAZAO_MAX_SAIDA:
        return None
    print(f"REPROVADO [{nome}]: RESUMO LONGO DEMAIS. {len(msg)} chars contra {ref} da "
          f"referencia ({modelo_referencia}) = {razao:.2f}x, teto {RAZAO_MAX_SAIDA}x. "
          f"Passou nas outras classes — tem as secoes, nao copiou e nao encostou em "
          f"teto — e mesmo assim nao compacta.", flush=True)
    return razao


def pedir(modelo, sistema, usuario, timeout, temperatura=None):
    # `temperatura=None` DEIXA o sampler do tag valer. Existe porque os tags derivados
    # deste repo carregam a calibracao recomendada pelo fornecedor no proprio Modelfile,
    # e mandar `temperature` na requisicao a sobrescreve em silencio.
    carga = {
        "model": modelo,
        "messages": [{"role": "system", "content": sistema},
                     {"role": "user", "content": usuario}],
        "stream": False,
    }
    if temperatura is not None:
        carga["temperature"] = temperatura
    if not BASE_EXPLICITA:
        raise SystemExit(
            "FALHOU: `BENCH_BASE` nao foi definida.\n"
            "  Este script NAO tem mais default, de proposito: o antigo apontava para o\n"
            f"  ollama ({_BASE_PADRAO_PROIBIDO}), que corta prompt em silencio e faria a\n"
            "  medicao de qualidade rodar sobre entrada truncada.\n"
            "  Aponte explicitamente para o alvo, por exemplo:\n"
            "    BENCH_BASE=http://127.0.0.1:8010/v1/chat/completions python3 bench.py ...\n"
            "  Se o alvo for mesmo o ollama, passe a URL dele e confira o `num_ctx` do tag."
        )
    corpo = json.dumps(carga).encode("utf-8")
    req = urllib.request.Request(BASE, data=corpo,
        headers={"Content-Type": "application/json", "Authorization": "Bearer ollama"})
    inicio = time.time()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        dados = json.loads(r.read())
    return time.time()-inicio, dados


def monta_usuario(pl):
    partes = []
    if pl.get("resumo_anterior"):
        partes.append(f"<prior-summary>\n{pl['resumo_anterior']}\n</prior-summary>")
    partes.append(f"<conversation>\n{pl['conversa']}\n</conversation>")
    if pl.get("resumo_anterior"):
        partes.append(MERGE)
    partes.append(TEMPLATE)
    return "\n\n".join(partes)


# As secoes valem em INGLES ou em PORTUGUES, e isso nao e tolerancia: o system prompt
# do agente de sumarizacao (`re`, extraido do binario) manda "Respond in the same
# language as the conversation", e as sessoes desta maquina sao em portugues. Medido no
# opencode.db em 2026-09-09: o `anthropic/claude-haiku-4-5`, que e o modelo em producao,
# traduziu os cabecalhos em 221 de 221 resumos -- nenhum manteve o template em ingles.
# Exigir o ingles reprovaria justamente o comportamento de referencia.
SECOES = [
    ("## Objective", "## Objetivo"),
    ("## Important Details", "## Detalhes Importantes"),
    ("## Work State", "## Estado do Trabalho"),
    ("### Completed", "### Concluído"),
    ("### Active", "### Em andamento"),
    ("### Blocked", "### Bloqueado"),
    ("## Next Move", "## Próximo Passo"),
    ("## Relevant Files", "## Arquivos Relevantes"),
]

if __name__ == "__main__":
    d = Path(sys.argv[1]); modelo = sys.argv[2]; timeout = int(sys.argv[3])
    temperatura = float(sys.argv[4]) if len(sys.argv) > 4 else None
    ctx = contexto_servidor()
    print(f"contexto do servidor: {ctx if ctx else 'NAO INFORMADO (checagem de teto desligada)'} tok",
          flush=True)
    reprovados: list[tuple[str, float]] = []
    for nome in ("p50", "p90"):
        pl = json.loads((d/f"payload_{nome}.json").read_text(encoding="utf-8"))
        usuario = monta_usuario(pl)
        aprox = len(SISTEMA+usuario)//4
        real = tokenizar(SISTEMA + "\n" + usuario)
        exato = real is not None
        esperado = real if exato else aprox
        medida = f"payload={real} tok (tokenizer do modelo)" if exato else f"payload~{aprox} tok (chars/4)"
        print(f"\n===== {nome}  sessao={pl['sessao']}  entrada_real={pl['tokens_entrada_reais']} tok  "
              f"{medida}  merge={'sim' if pl.get('resumo_anterior') else 'nao'} =====", flush=True)
        # PRE-VOO. Um payload que nao cabe nao vira medicao: ou o servidor corta em
        # silencio e o numero e mentira, ou recusa depois de a fila ja ter sido paga.
        # Barrar aqui custa uma chamada de /tokenize em vez de dezenas de minutos.
        if ctx and esperado + MARGEM_TEMPLATE > ctx:
            print(f"PULADO [{nome}]: NAO CABE NO CONTEXTO. {esperado} tok de payload "
                  f"(+{MARGEM_TEMPLATE} de folga do template) contra {ctx} de contexto. "
                  f"Nao mandei — o resultado seria sobre entrada truncada.", flush=True)
            print(f"   Suba o `-c` do servidor para pelo menos {esperado + MARGEM_TEMPLATE} "
                  f"e rode de novo.", flush=True)
            continue
        try:
            seg, dados = pedir(modelo, SISTEMA, usuario, timeout, temperatura)
        except Exception as e:
            print(f"FALHOU apos timeout/erro: {type(e).__name__}: {e}", flush=True)
            continue
        msg = (dados["choices"][0]["message"].get("content") or "")
        uso = dados.get("usage") or {}
        if not guarda_truncamento(nome, esperado, uso, ctx, exato):
            continue
        faltando = [par[0] for par in SECOES if not any(v in msg for v in par)]
        ratio_ant = (SequenceMatcher(None, pl["resumo_anterior"], msg).ratio()
                     if pl.get("resumo_anterior") else None)
        ratio_ref = SequenceMatcher(None, pl["referencia"], msg).ratio() if pl.get("referencia") else None
        print(f"tempo={seg:.1f}s  prompt_tokens={uso.get('prompt_tokens')} "
              f"completion_tokens={uso.get('completion_tokens')}  saida_chars={len(msg)}", flush=True)
        print(f"secoes faltando: {faltando or 'nenhuma'}", flush=True)
        print(f"similaridade com o resumo ANTERIOR: {ratio_ant if ratio_ant is None else round(ratio_ant,3)} "
              f"(>=0.98 = copiou)", flush=True)
        print(f"tamanho: anterior={len(pl['resumo_anterior'] or '')} ref({pl['modelo_referencia']})="
              f"{len(pl['referencia'])} novo={len(msg)}", flush=True)
        print(f"similaridade com a referencia: {ratio_ref if ratio_ref is None else round(ratio_ref,3)}", flush=True)
        (d/f"saida_{nome}.md").write_text(msg, encoding="utf-8")
        print(f"saida salva em saida_{nome}.md", flush=True)
        # VEREDITO SEPARADO do diagnostico, como no truncamento: aqui a resposta chegou
        # inteira e o arquivo vale para inspecao — quem reprova e o candidato, nao a
        # medicao. Por isso salva primeiro e julga depois.
        razao = guarda_tamanho(nome, msg, pl.get("referencia") or "", pl.get("modelo_referencia"))
        if razao is not None:
            reprovados.append((nome, razao))

    # Codigo de saida para quem roda a bancada em script: sem isto o veredito existe
    # so no texto e um laco automatizado segue como se estivesse tudo bem.
    if reprovados:
        print("\nVEREDITO: REPROVADO em " + ", ".join(f"{n} ({r:.2f}x)" for n, r in reprovados),
              flush=True)
        sys.exit(2)
    print("\nVEREDITO: dentro do teto de tamanho em todas as amostras.", flush=True)
