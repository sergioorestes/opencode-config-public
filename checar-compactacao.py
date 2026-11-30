#!/usr/bin/env python3
"""Verifica a saúde das compactações do OpenCode lendo o opencode.db.

Somente leitura. Reescrito em 2026-09-09 depois que a versão anterior sumiu da
máquina, deixando o critério de reversão de `agent.compaction.model` sem forma
de ser aplicado.

Cinco classes de falha são procuradas, e a segunda existe porque a primeira deixa passar
cópia disfarçada:

1. Resumo VAZIO. O tag com GPU derrubava o runner CUDA do Ollama nesta função e
   o OpenCode gravava `summary: true` sem texto nenhum, perdendo contexto em
   silêncio.
2. Resumo COPIADO. Dois resumos consecutivos da mesma sessão com sha1 igual, ou
   com similaridade >= 0.98 pelo SequenceMatcher. Também reporta a catraca antes
   da cópia: herança de pelo menos 90% das linhas do resumo anterior. O sha1
   sozinho é fraco: houve par com 0.990 de similaridade cujo diff inteiro era
   uma linha cosmética.
3. Resumo TRUNCADO (2026-09-10). Saída que encosta no `limit.output` do modelo
   foi cortada no meio pelo `max_tokens`. Passava invisível porque tem texto —
   não é vazio nem cópia —, e em 60 dias eram 100% dos resumos de um posto e 14%
   de outro. Ver `tetos_de_saida`.
4. Resumo CURTO DEMAIS (2026-09-11). Saída muito abaixo de qualquer comprimento
   plausível, SEM encostar em teto nenhum — o ponto cego que as três classes
   acima deixavam. Achado ao medir o `ollama/qwen25-coder-15b-cpu` como candidato
   a slot: os 11 resumos dele têm EXATAMENTE 256 tokens, contra p50 2.166 do
   Haiku e 1.048 do 27B, e passavam verdes porque não são vazios, não são cópia e
   o teto declarado dele é 1.024. A causa era entrada truncada em silêncio pelo
   Ollama (18.031 tokens virando 8.448), então o modelo resumia um pedaço da
   sessão. Ver `PISO_DE_RESUMO`.

5. Resumo COM RACIOCÍNIO (2026-09-12). Bloco `<think>` dentro do texto do
   resumo. Passava invisível pelas quatro classes acima — tem texto, não é
   cópia, não encosta em teto e está longe do piso. Medido no `compactor/
   qwen35-9b`: em 14 compactações de 14 dias, DUAS traziam o raciocínio
   inteiro (1.180 e 3.188 chars) e as outras DOZE um `<think></think>` vazio
   que a sessão seguinte herda no `<prior-summary>`. A causa era o
   `--chat-template chatml` do perfil `compactor`, que esconde os marcadores
   de pensamento do modelo e deixa `-rea off`/`--reasoning-budget 0` sem o
   que cortar; o conserto foi servir o template do próprio modelo. Esta
   classe existe para que uma reversão disso volte a ser visível.

6. Resumo EM INGLÊS (2026-10-01). Título `## Objective` do template do
   OpenCode no lugar de `## Objetivo`. O resumo substitui o histórico no topo do
   contexto, então resumo em inglês empurra a sessão inteira para o inglês. Medido
   no `compactor/qwen35-9b-q4km`: 17 de 107 resumos desde 23/09, quase sempre o
   primeiro da sessão; a causa era a exigência do `resumo-com-conteudo.ts`, em
   inglês e por último no prompt. Ver `IDIOMA_CORRIGIDO_EM`.

A guarda em tempo real é auditada, não presumida: o relatório cruza as compactações
elegíveis do banco com `guarda-copia-resumo.log` e lista as que o hook não observou.
Ausência do hook não reprova o modelo; o banco é a fonte autoritativa do veredito.

Saída: relatório por sessão e um veredito. Código de saída 1 apenas quando a
falha está num modelo de compactação EM USO HOJE, para que o histórico de
configurações antigas não mantenha o script vermelho para sempre. "Em uso hoje"
é PLURAL desde 2026-09-10: o slot é o `agent.compaction.model` do
`opencode.jsonc` MAIS o que o `bin/opencode` injeta por `OPENCODE_CONFIG_CONTENT`
(hoje `compactor/qwen35-9b` para as sessões do 27B). Ver `modelos_de_compactacao`.

Duas classes são REPORTADAS mas não pontuam, e as duas foram bugs de placar aqui:
vazio com `error` de API ou aborto (infraestrutura, não modelo) e vazio que é a
ÚLTIMA mensagem da sessão (encerramento no meio da compactação, não perda).

Uso:  python3 checar-compactacao.py [dias]        (padrão: 7)
"""

import json
import re
import sqlite3
import sys
import time
from datetime import datetime
from difflib import SequenceMatcher
from hashlib import sha1
from pathlib import Path

DB = Path.home() / ".local/share/opencode/opencode.db"
CONFIG = Path.home() / ".config/opencode/opencode.jsonc"
WRAPPER = Path.home() / ".config/opencode/bin/opencode"
PLUGIN_LAUNCHER = Path.home() / ".config/opencode/plugin/llama-launcher.ts"
LOG_GUARDA = Path.home() / ".local/share/opencode-plugins/guarda-copia-resumo.log"
LOG_DELTA = Path.home() / ".local/share/opencode-plugins/resumo-delta.log"
RATIO_LIMITE = 0.98
HERANCA_LIMITE = 0.90
JANELA_GUARDA_MS = 120_000
# PISO_DE_RESUMO — abaixo disto o resumo não é curto, é outra coisa. O número saiu da
# distribuição real de TODOS os postos que já compactaram nesta máquina, medida em
# 2026-09-11 sobre o banco inteiro (resumos abaixo do piso / total do posto):
#
#   llamacpp/qwen3.8-27b .......   0/58      compactor/qwen35-9b .......   0/13
#   ollama/qwen36-opencode .....   0/54      ollama/qwen3-coder30 ......   0/14
#   anthropic/claude-haiku-4-5 .   1/223     ollama/qwen25-coder-15b ...  11/11
#   ollama/qwen2.5-coder-1.5b ..  20/66
#
# 400 separa o modo de falha do ruído: pega 100% do 15b e 30% do 1.5b — os dois já
# reprovados por outras medições — e encosta em 1 dos 223 do Haiku, que é outlier de
# sessão curta e vale ser olhado. Subir para 500 arrastaria o 27B junto; descer para 300
# deixaria passar 12 dos 20 do 1.5b.
#
# NÃO TROQUE POR RAZÃO CONTRA A ENTRADA, por mais natural que pareça: nos postos do
# Ollama o campo de entrada do banco já vem DEPOIS do truncamento silencioso, então
# 256 sobre 1.293 parece saudável e é justamente o caso doente. Piso absoluto é o único
# critério que não depende do número que a própria falha corrompe.
PISO_DE_RESUMO = 400

# Marca de pensamento no texto do resumo. Casa tanto o bloco fechado (com ou sem conteúdo)
# quanto um `<think>` que ficou aberto porque a geração estourou o teto no meio do trace —
# esse caso é o mais caro e seria justamente o que um padrão exigindo `</think>` perderia.
PADRAO_RACIOCINIO = re.compile(r"<think>(.*?)(?:</think>|$)", re.S)

# DATA DO CONSERTO do posto `compactor`, em ms. Resumo com marca de raciocínio ANTERIOR a
# isto é história: foi gerado pelo arranjo com `--chat-template chatml`, que já não existe.
# Sem este corte o script ficaria vermelho por mais de uma semana denunciando uma
# configuração que ninguém pode mais mudar — o mesmo "vermelho para sempre" que a separação
# entre modelo atual e configuração antiga existe para evitar. Depois desta data a marca
# volta a reprovar, que é o ponto da classe.
RACIOCINIO_CORRIGIDO_EM = int(time.mktime(time.strptime("2026-09-12", "%Y-%m-%d")) * 1000)

# Título do template do OpenCode em inglês numa linha própria: o resumo inteiro saiu em
# inglês. Procurado em qualquer linha, e não só no começo, porque um `<think></think>` vazado
# na frente (classe 5) não pode esconder a classe 6.
PADRAO_INGLES = re.compile(r"^## Objective\s*$", re.M)

# DATA DO CONSERTO do idioma (commit anterior do repo do config): a exigência do
# `resumo-com-conteudo.ts`, em inglês e por último no prompt, vencia a instrução de idioma.
# Resumo em inglês ANTERIOR a isto é reportado e não pontua, pela mesma razão do corte acima.
IDIOMA_CORRIGIDO_EM = int(time.mktime(time.strptime("2026-10-01 18:05", "%Y-%m-%d %H:%M")) * 1000)


PALAVRAS_EN = frozenset("the and to of is are with for from that this was were be not been has have".split())
PALAVRAS_PT = frozenset("de do da dos das que para não com os as em um uma no na nos nas foi são está".split())


def resumo_em_ingles(texto):
    """True quando o título é `## Objective` e o CORPO tem mais palavras-função em inglês que em português."""
    if PADRAO_INGLES.search(texto) is None:
        return False
    # cabeçalhos em inglês são exigência do template da v2 (2026-11): decide o texto, não o título
    corpo = re.sub(r"`[^`]*`", " ", "\n".join(l for l in texto.splitlines() if not l.lstrip().startswith("#")))
    palavras = re.findall(r"[a-zà-ú]+", corpo.lower())
    return sum(p in PALAVRAS_EN for p in palavras) > sum(p in PALAVRAS_PT for p in palavras)


def _sem_resposta(tokens):
    """True quando o registro de tokens e o objeto INICIALIZADO, nunca preenchido por
    resposta da API. Ver o comentario em `sem_resposta` na montagem do item."""
    if "total" in tokens:
        return False
    cache = tokens.get("cache") or {}
    return not (tokens.get("input") or tokens.get("output")
                or cache.get("read") or cache.get("write"))


def _linhas(texto):
    """Linhas não vazias normalizadas, igual ao plugin de alerta em tempo real."""
    return [linha.strip() for linha in texto.splitlines() if linha.strip()]


def heranca_por_linha(novo, anterior):
    """Fração das linhas do resumo novo que já existiam no anterior."""
    atuais = _linhas(novo)
    if not atuais:
        return 0.0
    antigas = set(_linhas(anterior))
    return sum(linha in antigas for linha in atuais) / len(atuais)


def eventos_da_guarda(sessoes_conhecidas):
    """Lê eventos persistidos pela guarda; log ausente significa cobertura desconhecida."""
    eventos = {}
    if not LOG_GUARDA.exists():
        return eventos
    padrao = re.compile(
        r"^(?P<data>\S+) \[guarda-copia-resumo\] (?P<sessao>ses_[^:]+): (?P<resto>.*)$"
    )
    metadados = re.compile(r"^message=(?P<message>\S+) model=(?P<modelo>\S+) ")
    try:
        linhas_log = LOG_GUARDA.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as erro:
        print(f"aviso: não consegui ler {LOG_GUARDA}: {erro}")
        return eventos
    for linha in linhas_log:
        casa = padrao.match(linha)
        if not casa or casa["sessao"] not in sessoes_conhecidas:
            continue
        try:
            data = datetime.fromisoformat(casa["data"].replace("Z", "+00:00"))
            instante = int(data.timestamp() * 1000)
        except ValueError:
            continue
        meta = metadados.match(casa["resto"])
        message_id = meta["message"] if meta and meta["message"] != "desconhecido" else None
        modelo = meta["modelo"] if meta and meta["modelo"] != "desconhecido" else None
        eventos.setdefault(casa["sessao"], []).append(
            {"instante": instante, "message_id": message_id, "modelo": modelo}
        )
    return eventos


def mesclados_do_delta():
    """`message_id` -> herança do delta (0 a 1) dos resumos que o `resumo-delta.ts` mesclou.

    O texto gravado desses resumos é o delta do 9B mais as seções que ele omitiu, copiadas do
    anterior: herança por linha, similaridade e tamanho do texto gravado não medem o modelo. O
    log do plugin é a marca, e cobre também o `/compact` manual, onde a guarda não roda.
    """
    if not LOG_DELTA.exists():
        return {}
    padrao = re.compile(
        r"^\S+ \[resumo-delta\] ses_\S+: message=(?P<message>\S+) herança_delta=(?P<pct>[\d.]+)%"
    )
    try:
        linhas_log = LOG_DELTA.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as erro:
        print(f"aviso: não consegui ler {LOG_DELTA}: {erro}")
        return {}
    return {
        casa["message"]: float(casa["pct"]) / 100
        for casa in map(padrao.match, linhas_log)
        if casa
    }


def cobertura_da_guarda(por_sessao, eventos=None):
    """Cruza o banco autoritativo com o hook, sem fazer da telemetria uma reprovação.

    Eventos novos casam pelo id exato da mensagem. A janela de tempo só preserva a
    compatibilidade com linhas antigas do log, que não registravam esse id.
    """
    if eventos is None:
        eventos = eventos_da_guarda(set(por_sessao))
    todos_eventos = [evento["instante"] for lista in eventos.values() for evento in lista]
    if not todos_eventos:
        return 0, 0, []
    inicio = min(todos_eventos)
    elegiveis = []
    for sid, lista in por_sessao.items():
        anteriores_com_texto = 0
        for item in lista:
            if not item["texto"].strip():
                continue
            instante = (item.get("tempo") or {}).get("completed") or item["criado"]
            if anteriores_com_texto and instante >= inicio:
                elegiveis.append((sid, instante, item))
            anteriores_com_texto += 1

    usados = set()
    ausentes = []
    for sid, instante, item in elegiveis:
        eventos_da_sessao = eventos.get(sid, ())
        por_id = [
            indice
            for indice, evento in enumerate(eventos_da_sessao)
            if (sid, indice) not in usados and evento["message_id"] == item["id"]
        ]
        if por_id:
            usados.add((sid, por_id[0]))
            continue
        legados = [
            (abs(evento["instante"] - instante), indice)
            for indice, evento in enumerate(eventos_da_sessao)
            if (sid, indice) not in usados
            and evento["message_id"] is None
            and abs(evento["instante"] - instante) <= JANELA_GUARDA_MS
        ]
        if not legados:
            ausentes.append((sid, instante, item["modelo"], item["id"]))
            continue
        _, indice = min(legados)
        usados.add((sid, indice))
    return len(elegiveis) - len(ausentes), len(elegiveis), ausentes


def strip_jsonc(texto):
    """Remove comentários // e /* */ respeitando o conteúdo das strings."""
    saida = []
    i = 0
    em_string = False
    escapado = False
    while i < len(texto):
        c = texto[i]
        proximo = texto[i + 1] if i + 1 < len(texto) else ""
        if em_string:
            saida.append(c)
            if escapado:
                escapado = False
            elif c == "\\":
                escapado = True
            elif c == '"':
                em_string = False
            i += 1
            continue
        if c == '"':
            em_string = True
            saida.append(c)
            i += 1
            continue
        if c == "/" and proximo == "/":
            while i < len(texto) and texto[i] != "\n":
                i += 1
            continue
        if c == "/" and proximo == "*":
            i += 2
            while i < len(texto) and not (texto[i] == "*" and texto[i + 1 : i + 2] == "/"):
                i += 1
            i += 2
            continue
        saida.append(c)
        i += 1
    return "".join(saida)


def politica_do_plugin():
    """Modelo da sessão -> modelo que de fato produz o resumo, lido do `plugin/llama-launcher.ts`.

    Na v2 não existe `agent.compaction.model`, e os fragmentos `_CFG_COMPACTA_*` do wrapper são
    objetos vazios (guia do llama.cpp, seção 8.4): quem escolhe é o plugin, e a linha de
    compactação do banco grava o modelo DA SESSÃO, não o compactador. Medido em 2026-11-13:
    as duas compactações reais diziam `openai/gpt-5.6-sol`, e o resumo foi do Luna. Sem esta
    tradução, toda compactação v2 era atribuída ao modelo errado e marcada `histórico`, e o
    veredito nunca reprovava.

    Mesma regra do `modelos_de_compactacao`: os literais do plugin são a fonte, não uma cópia.
    Lê as constantes `{ providerID, id }`, os `if (... providerID === "x" && ... id === "y")
    return CONST` do `modeloCompactadorV2` e o par local PROVIDER/MODELO -> PROVIDER_COMP/MODELO_COMP.
    """
    import re

    try:
        fonte = PLUGIN_LAUNCHER.read_text(encoding="utf-8")
    except Exception as erro:
        print(f"aviso: não consegui ler {PLUGIN_LAUNCHER}: {erro}")
        return {}
    consts = {
        nome: f"{prov}/{mid}"
        for nome, prov, mid in re.findall(
            r'const (\w+) = \{ providerID: "([^"]+)", id: "([^"]+)"', fonte
        )
    }
    texto = dict(re.findall(r'^const (\w+) = "([^"]*)"', fonte, re.M))
    politica = {}
    for prov, mid, alvo in re.findall(
        r'providerID === "([^"]+)" && model\.id === "([^"]+)"\) return (\w+)', fonte
    ):
        if alvo in consts:
            politica[f"{prov}/{mid}"] = consts[alvo]
    if all(k in texto for k in ("PROVIDER", "MODELO", "PROVIDER_COMP", "MODELO_COMP")):
        politica[f"{texto['PROVIDER']}/{texto['MODELO']}"] = f"{texto['PROVIDER_COMP']}/{texto['MODELO_COMP']}"
    if not politica:
        print(f"aviso: nenhuma regra de compactação reconhecida em {PLUGIN_LAUNCHER}")
    return politica


def modelos_de_compactacao():
    """Devolve TODOS os modelos que hoje podem ocupar o slot de compactação.

    Era `modelo_de_compactacao`, no singular, e o singular estava ERRADO desde que o
    `_COMPACTA_NO_9B` entrou no `bin/opencode` (2026-09-09). O `opencode.jsonc` declara
    `agent.compaction.model` como `anthropic/claude-haiku-4-5`, e é isso que esta função
    devolvia — mas para as sessões do 27B quem manda é o `OPENCODE_CONFIG_CONTENT` que o
    wrapper injeta, com `compactor/qwen35-9b`. O efeito no placar era inverter a pergunta
    que o script existe para responder: toda compactação do modelo que está DE FATO rodando
    saía marcada `histórico`, e a única coisa que podia ser marcada `ATUAL` era o Haiku.
    Medido em 2026-09-10: as 4 compactações do `compactor/qwen35-9b` não entraram no placar
    do modelo atual, e as 14 "falhas atuais" eram todas do Haiku.

    OS LITERAIS DO WRAPPER SÃO A FONTE, não uma cópia da regra de roteamento. Reproduzir
    aqui o `case` do `bin/opencode` criaria dois lugares para manter, e eles divergiriam —
    o bloco (5b) do `conferir-config.sh` já resolveu isso do mesmo jeito, varrendo as
    atribuições de `OPENCODE_CONFIG_CONTENT` com `json.loads`. O comentário daquele wrapper
    diz, literal, que os literais são inteiros e não montados por variável JUSTAMENTE para
    que essa varredura funcione. Se um literal novo aparecer lá, ele entra aqui sozinho.
    """
    import re

    modelos = set()
    try:
        bruto = strip_jsonc(CONFIG.read_text(encoding="utf-8"))
        bruto = re.sub(r",(\s*[}\]])", r"\1", bruto)
        cfg = json.loads(bruto)
        declarado = (cfg.get("agent", {}).get("compaction") or {}).get("model")
        if declarado:
            modelos.add(declarado)
    except Exception as erro:
        print(f"aviso: não consegui ler {CONFIG}: {erro}")

    # Sem o wrapper o script continua funcionando com o que o config declara — é o caso de
    # uma máquina que não usa `bin/opencode`, e ali o singular nunca esteve errado.
    if WRAPPER.exists():
        try:
            texto = WRAPPER.read_text(encoding="utf-8")
        except Exception as erro:
            print(f"aviso: não consegui ler {WRAPPER}: {erro}")
            texto = ""
        for literal in re.findall(r"OPENCODE_CONFIG_CONTENT='([^']*)'", texto):
            try:
                injetado = json.loads(literal)
            except json.JSONDecodeError:
                continue
            modelo = (injetado.get("agent", {}).get("compaction") or {}).get("model")
            if modelo:
                modelos.add(modelo)
    # v2: o plugin é quem escolhe (ver `politica_do_plugin`).
    modelos.update(politica_do_plugin().values())
    return modelos


def tetos_de_saida():
    """Devolve {"provider/modelo": limit.output} dos modelos declarados no config.

    EXISTE PORQUE RESUMO TRUNCADO PASSAVA INVISÍVEL (2026-09-10). O OpenCode manda
    `limit.output` como `max_tokens`, e resumo que encosta nesse teto foi CORTADO no meio —
    perda de contexto tão real quanto o resumo vazio, mas com texto, então nenhuma das
    checagens anteriores o via: não é vazio, não é cópia. Em 60 dias do `opencode.db` a
    saída de dois postos empilha em número redondo, que é a assinatura de teto batido:

        ollama/qwen2.5-coder-1.5b-cpu   n=66   9 saídas em exatamente 1024   (14%)
        ollama/qwen25-coder-15b-cpu     n=11  11 saídas em exatamente  256  (100%)
        compactor/qwen35-9b             n= 6   máximo 2432 de 8192            (0%)

    HONESTIDADE SOBRE ESSES DOIS: 1024 e 256 são tetos INFERIDOS do empilhamento, não lidos
    do config — o primeiro id nem existe mais nele, e o segundo hoje declara 1024. Ou seja,
    esta checagem NÃO reencontra aquele dano: ela julga contra o config de hoje, de propósito,
    como todo o resto do script. Ela é seguro para frente — dispara no dia em que alguém
    baixar um `limit.output` ou trocar o slot por um modelo de teto apertado, que é
    exatamente o risco da troca pelo `1.5b` sugerida em 2026-09-10.

    SÓ VALE PARA MODELO DECLARADO À MÃO. Modelo de catálogo (anthropic) traz o teto do
    models.dev, que não está aqui; para esses a checagem é PULADA em vez de chutar, e o
    silêncio é honesto — chutar teto produziria acusação falsa de truncamento.
    """
    import re

    try:
        bruto = strip_jsonc(CONFIG.read_text(encoding="utf-8"))
        bruto = re.sub(r",(\s*[}\]])", r"\1", bruto)
        cfg = json.loads(bruto)
    except Exception:
        return {}
    tetos = {}
    for prov, pd in (cfg.get("provider") or {}).items():
        for mid, md in (pd.get("models") or {}).items():
            teto = ((md or {}).get("limit") or {}).get("output")
            if teto:
                tetos[f"{prov}/{mid}"] = teto
    return tetos


def turnos(conexao, desde_ms):
    """Instantes dos turnos de assistente que NÃO são compactação, por sessão.

    Existe porque o critério de falha SEMPRE dizia "com turno novo no meio" e o código nunca
    conferiu isso (2026-09-10). Sem a checagem, duas compactações consecutivas SEM nada entre
    elas — retry, aborto reenviado, sessão que não avançou — entravam no placar como cópia do
    modelo, que é um diagnóstico diferente e manda trocar de modelo por um problema que trocar
    de modelo não resolve. É a mesma classe de erro que o campo `error` já tinha corrigido para
    os vazios de infraestrutura.

    NA JANELA EM QUE ISTO FOI ESCRITO O VEREDITO NÃO MUDA: os 22 pares de sha repetido do
    `llamacpp/qwen3.8-27b` tinham 4 turnos ou mais entre si (mediana 9, intervalo mediano de
    634 s). Ou seja, aquele laço é real e o modelo reemitiu o mesmo resumo depois de trabalho
    de verdade. A checagem entra para o placar não depender de a próxima janela ter a mesma
    sorte.
    """
    por_sessao = {}
    consulta = (
        "select session_id, time_created, data from message "
        "where time_created >= ? order by time_created asc"
    )
    for sid, criado, dados in conexao.execute(consulta, (desde_ms,)):
        registro = json.loads(dados)
        if registro.get("role") != "assistant":
            continue
        if registro.get("summary") is True and registro.get("mode") == "compaction":
            continue
        por_sessao.setdefault(sid, []).append(criado)
    return por_sessao


def resumos(conexao, desde_ms):
    """Resumos de compactação por sessão, em ordem cronológica."""
    por_sessao = {}
    consulta = (
        "select id, session_id, time_created, data from message "
        "where time_created >= ? order by time_created asc"
    )
    for mid, sid, criado, dados in conexao.execute(consulta, (desde_ms,)):
        registro = json.loads(dados)
        # `summary: true` marca o resumo; `mode: compaction` confirma que ele veio do
        # caminho de compactação e não de outra escrita de assistente.
        if registro.get("summary") is not True or registro.get("mode") != "compaction":
            continue
        texto = ""
        partes = conexao.execute(
            "select data from part where message_id = ? order by time_created asc", (mid,)
        )
        for (parte,) in partes:
            pj = json.loads(parte)
            if pj.get("type") == "text":
                texto += pj.get("text") or ""
        modelo = f"{registro.get('providerID')}/{registro.get('modelID')}"
        # `erro` entra porque `parts = 0` e tokens zerados NÃO distinguem "sessão abandonada"
        # de "pedido que falhou" — os dois gravam o mesmo registro. Só este campo distingue, e
        # em 2026-09-09 uma conclusão foi publicada sem lê-lo: 5 vazios do Haiku que eu tinha
        # atribuído a abandono traziam `Claude token refresh is rate-limited` e um
        # `OAuth authentication is currently not allowed`, ou seja INFRAESTRUTURA.
        erro = registro.get("error") or {}
        erro_msg = str((erro.get("data") or {}).get("message") or erro.get("message") or "")
        por_sessao.setdefault(sid, []).append(
            {
                "id": mid,
                "criado": criado,
                "modelo": modelo,
                "texto": texto,
                "erro": (erro.get("name"), erro_msg.replace("\n", " ")[:90]) if erro else None,
                "tempo": registro.get("time") or {},
                # Para a checagem de TRUNCAMENTO: o OpenCode passa `limit.output` como
                # `max_tokens`, então resumo que encosta nele saiu cortado no meio.
                "saida": (registro.get("tokens") or {}).get("output") or 0,
                # REQUISICAO QUE NUNCA COMPLETOU, medido em 2026-09-11. As 70 compactacoes
                # do Haiku COM texto em 7 dias trazem a chave `total` e `cache.write` na casa
                # dos milhares; as 15 VAZIAS trazem o objeto inicializado — sem `total` e com
                # tudo zerado, `cache.write` inclusive. `cache.write` zero e a prova: se o
                # prompt tivesse chegado a API ele teria sido cobrado. Nenhum chegou. Sem isto
                # o script atribui ao MODELO um vazio que e de infraestrutura, com o agravante
                # de que o campo `error` fica nulo nesses casos e nao ha o que reportar.
                "sem_resposta": _sem_resposta(registro.get("tokens") or {}),
                "sha": sha1(texto.encode("utf-8")).hexdigest()[:12],
            }
        )
    return por_sessao


def esquema_v2(conexao):
    """True quando o banco é o do OpenCode v2 (2.2.7+), sem as tabelas `message`/`part`.

    Medido em 2026-11-13, na reinstalação: o `opencode.db` criado pelo 2.2.7 tem só
    `session_v2`, `session_message` e `session_part`. A compactação virou uma linha de
    `session_message` com `type = 'compaction'`, o resumo inteiro no campo `summary` (não há
    mais partes de texto), o modelo em `model.{providerID,id}` e um `status`
    (`pending`/`running`/`completed`/`failed`/`error` nas strings do binário). Ela não grava
    mais `tokens` nem `error`. Banco antigo restaurado de backup continua lido pelo caminho v1.
    """
    tabelas = {n for (n,) in conexao.execute("select name from sqlite_master where type = 'table'")}
    return "message" not in tabelas and "session_message" in tabelas


def turnos_v2(conexao, desde_ms):
    """`turnos` para o esquema v2: na v2 a compactação já é um tipo próprio, então todo
    `assistant` é turno de trabalho."""
    por_sessao = {}
    consulta = (
        "select session_id, time_created from session_message "
        "where type = 'assistant' and time_created >= ? order by time_created asc, seq asc"
    )
    for sid, criado in conexao.execute(consulta, (desde_ms,)):
        por_sessao.setdefault(sid, []).append(criado)
    return por_sessao


def resumos_v2(conexao, desde_ms):
    """`resumos` para o esquema v2, com os mesmos campos do item da v1.

    O que se perde na v2, e por isso fica neutro em vez de inventado:
    - `saida` = 0: sem `tokens`, as checagens de TRUNCAMENTO e de resumo CURTO não disparam;
    - `sem_resposta` = False: sem `tokens` não há como separar "nunca completou" de vazio.
      O que a v2 oferece no lugar é o `status`: `failed`/`error` vira `erro` (vazio de
      infraestrutura, não do modelo), e `pending`/`running` fica fora do placar, porque
      ainda não terminou.
    """
    politica = politica_do_plugin()
    por_sessao = {}
    consulta = (
        "select id, session_id, time_created, time_updated, data from session_message "
        "where type = 'compaction' and time_created >= ? order by time_created asc, seq asc"
    )
    for mid, sid, criado, atualizado, dados in conexao.execute(consulta, (desde_ms,)):
        registro = json.loads(dados)
        status = registro.get("status")
        if status in ("pending", "running"):
            continue
        texto = registro.get("summary") or ""
        if not isinstance(texto, str):
            texto = ""
        modelo_reg = registro.get("model") or {}
        # A linha grava o modelo da SESSÃO; o placar precisa do compactador efetivo.
        modelo_sessao = f"{modelo_reg.get('providerID')}/{modelo_reg.get('id')}"
        modelo = politica.get(modelo_sessao, modelo_sessao)
        erro = None
        if status != "completed":
            bruto = registro.get("error")
            msg = (bruto.get("message") if isinstance(bruto, dict) else bruto) or f"status {status}"
            erro = (f"status:{status}", str(msg).replace("\n", " ")[:90])
        tempo = dict(registro.get("time") or {})
        tempo.setdefault("created", criado)
        if status == "completed":
            tempo.setdefault("completed", atualizado)
        por_sessao.setdefault(sid, []).append(
            {
                "id": mid,
                "criado": criado,
                "modelo": modelo,
                "texto": texto,
                "erro": erro,
                "tempo": tempo,
                "saida": 0,
                "sem_resposta": False,
                "sha": sha1(texto.encode("utf-8")).hexdigest()[:12],
            }
        )
    return por_sessao


def main():
    dias = int(sys.argv[1]) if len(sys.argv) > 1 else 7
    if not DB.exists():
        print(f"opencode.db não encontrado em {DB}")
        return 2

    atuais = modelos_de_compactacao()
    tetos = tetos_de_saida()
    print(
        "modelos de compactação em uso hoje: "
        + (", ".join(sorted(atuais)) if atuais else "NENHUM (usa o modelo do turno pai)")
    )
    print(
        "tetos de saída conhecidos: "
        + (", ".join(f"{m}={t}" for m, t in sorted(tetos.items())) if tetos else "NENHUM")
    )
    print(f"janela: últimos {dias} dia(s)\n")

    desde = int((time.time() - dias * 86400) * 1000)
    conexao = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    if esquema_v2(conexao):
        print("banco: esquema v2 (session_message); sem tokens, as checagens de truncamento e de resumo curto ficam inertes\n")
        por_sessao = resumos_v2(conexao, desde)
        turnos_por_sessao = turnos_v2(conexao, desde)
    else:
        por_sessao = resumos(conexao, desde)
        turnos_por_sessao = turnos(conexao, desde)
    heranca_delta = mesclados_do_delta()

    total = sum(len(v) for v in por_sessao.values())
    falhas_atuais = 0
    falhas_historicas = 0
    # Vazio com `error` de API ou aborto NÃO é falha do modelo: é credencial estrangulada,
    # organização sem OAuth, ou sessão interrompida. Contá-lo contra o slot faz o veredito
    # mandar trocar de modelo por um problema que trocar de modelo não resolve — foi o que
    # este script fazia até 2026-09-09, quando 3 `token refresh is rate-limited` entraram no
    # placar do Haiku.
    infra = 0
    # Vazio que é a ÚLTIMA mensagem da sessão TAMBÉM não é falha do modelo, e até 2026-09-10
    # ele entrava no placar assim mesmo: o ramo que monta a descrição já dizia "provável
    # encerramento, não perda" e a contagem logo abaixo somava `falhas_atuais += 1` do mesmo
    # jeito. Era a maioria do veredito — 11 das 14 "falhas atuais" da janela de 7 dias
    # medida naquele dia. O script ficava vermelho para sempre por sessão fechada no meio da
    # compactação, que é exatamente o erro que o campo `error` já tinha corrigido para os
    # vazios de infraestrutura. Continua REPORTADO, com marca própria; só não pontua.
    encerramentos = 0
    # Vazio cujo registro de tokens nunca foi preenchido por resposta. Não é do modelo, pelo
    # mesmo motivo que `infra`; separado dele porque ali existe um `error` para citar e aqui
    # não existe nada — o campo vem nulo e a falha é silenciosa.
    sem_resposta = 0
    # Truncado NÃO é falha do modelo — é teto de config baixo demais. Conta separado pelo
    # mesmo motivo que `infra`: mandar trocar de modelo não conserta. REPROVA, porém, com
    # veredito PRÓPRIO lá embaixo: é perda de contexto de verdade, e silenciosa.
    truncados = 0
    curtos = 0
    # Bloco `<think>` no resumo. NÃO é falha do modelo: é o chat template do posto deixando o
    # pensamento vazar para o texto. Conta separado pelo mesmo motivo que `truncados` — o
    # conserto é a configuração do servidor, e mandar trocar de modelo não resolve nada.
    raciocinios = 0
    # Resumo em inglês. Conserto de configuração (o prompt de compactação), como `raciocinios`.
    ingleses = 0
    ingleses_antigos = 0
    copias_literais = 0
    copias_similares = 0
    catracas = 0
    # Marca de raciocínio gerada ANTES do conserto do template. Reportada para quem estiver
    # lendo o histórico, nunca somada ao placar — ver `RACIOCINIO_CORRIGIDO_EM`.
    antes_do_conserto = 0
    # Pares consecutivos iguais SEM turno entre eles. Não contam contra o modelo (ver o
    # docstring de `turnos`), mas ficam visíveis porque indicam pedido de compactação repetido.
    sem_turno = []

    for sid, lista in sorted(por_sessao.items(), key=lambda kv: kv[1][0]["criado"]):
        problemas = []
        for item in lista:
            # TRUNCAMENTO vem antes do teste de vazio porque resumo cortado TEM texto — ele
            # nunca cairia nos ramos abaixo. Teto desconhecido (modelo de catálogo) pula.
            teto = tetos.get(item["modelo"])
            if teto and item["saida"] >= teto:
                problemas.append(
                    (
                        item["modelo"],
                        f"resumo TRUNCADO em max_tokens ({item['saida']} de {teto}) — "
                        f"cortado no meio, o conserto é `limit.output`, não trocar de modelo",
                        "truncado",
                    )
                )
            # CURTO DEMAIS vem depois do truncamento e antes do vazio, e a ordem importa:
            # `saida > 0` exclui o vazio, que é a classe 1 e tem diagnóstico próprio; e um
            # resumo que encostou no teto já foi reportado acima, então não é curto. Resumo
            # mesclado do delta fica fora: `saida` conta só o que o 9B gerou, e um delta de
            # Próximo Passo tem ~130 tokens por desenho.
            elif (
                item["saida"]
                and item["saida"] < PISO_DE_RESUMO
                and item["id"] not in heranca_delta
            ):
                problemas.append(
                    (
                        item["modelo"],
                        f"resumo CURTO DEMAIS ({item['saida']} tokens, piso {PISO_DE_RESUMO}) — "
                        f"tem texto e não encosta em teto, então as outras classes não o veem; "
                        f"suspeite de entrada truncada antes de suspeitar do modelo",
                        "curto",
                    )
                )
            # RACIOCÍNIO é `if` próprio, não `elif`: o resumo com `<think>` tem texto e
            # pode ao mesmo tempo estar truncado ou curto, e cada diagnóstico manda para um
            # conserto diferente. Encadear esconderia um dos dois.
            marca = PADRAO_RACIOCINIO.search(item["texto"])
            if marca:
                miolo = marca.group(1).strip()
                if miolo:
                    descricao = (
                        f"resumo COM RACIOCÍNIO VAZADO ({len(miolo)} chars dentro de "
                        f"`<think>`) — o conserto é o chat template do posto, não trocar "
                        f"de modelo; ver `compactor_args()` no llama-launcher.sh"
                    )
                else:
                    descricao = (
                        "resumo com marca `<think></think>` VAZIA — lixo que a próxima "
                        "sessão herda no `<prior-summary>`, e sinal de que o posto voltou "
                        "a servir um template sem os marcadores de pensamento do modelo"
                    )
                if item["criado"] < RACIOCINIO_CORRIGIDO_EM:
                    descricao += " [antes do conserto de 2026-09-12, não pontua]"
                    problemas.append((item["modelo"], descricao, "raciocinio_antigo"))
                else:
                    problemas.append((item["modelo"], descricao, "raciocinio"))
            # IDIOMA também é `if` próprio: um resumo em inglês pode ter ao mesmo tempo marca
            # de raciocínio ou estar curto, e cada diagnóstico manda para um conserto diferente.
            if resumo_em_ingles(item["texto"]):
                descricao = (
                    "resumo EM INGLÊS (`## Objective`) — a sessão herda o idioma do resumo; "
                    "confira a ordem e o idioma do que os plugins acrescentam ao prompt de "
                    "compactação antes de suspeitar do modelo"
                )
                if item["criado"] < IDIOMA_CORRIGIDO_EM:
                    descricao += " [antes do conserto de 2026-10-01, não pontua]"
                    problemas.append((item["modelo"], descricao, "idioma_antigo"))
                else:
                    problemas.append((item["modelo"], descricao, "idioma"))
            if not item["texto"].strip():
                if item["erro"]:
                    nome_err, msg = item["erro"]
                    problemas.append((item["modelo"], f"resumo VAZIO por {nome_err}: {msg}", "infra"))
                else:
                    # VAZIO SEM ERRO é a classe que sobrou depois de separar infraestrutura, e
                    # ela merece dizer se houve RECUPERAÇÃO. Medido em 15 dias (2026-09-09):
                    # 7 casos com turno depois, dos quais só 2 foram salvos por uma compactação
                    # seguinte com texto; nos outros 5 a seguinte veio vazia também. São perda
                    # real de contexto, e uma delas gastou 22,6 min para produzir nada.
                    # Sem esta distinção o operador não sabe se o sistema se curou sozinho.
                    dur = ""
                    tm = item.get("tempo") or {}
                    if tm.get("completed") and tm.get("created"):
                        dur = f", {int((tm['completed']-tm['created'])/1000)}s gastos"
                    # TRÊS desfechos, e confundi-los distorce o placar nos dois sentidos.
                    # Vazio que é a ÚLTIMA mensagem da sessão não é perda: é sessão encerrada
                    # no meio da compactação, e não havia turno seguinte para perder contexto.
                    # Vazio com turno depois é que importa, e aí a pergunta é se alguma
                    # compactação posterior salvou. Medido em 15 dias (2026-09-09): 7 com turno
                    # depois, 2 recuperados e 5 não — e um deles gastou 22,6 min para nada.
                    if item is lista[-1]:
                        problemas.append((item["modelo"], f"resumo VAZIO sem erro, ÚLTIMA da sessão (provável encerramento, não perda{dur})", "encerramento"))
                    # REQUISIÇÃO QUE NUNCA COMPLETOU vem ANTES do par recuperado/perda, e só
                    # depois do teste de encerramento — quem fecha a sessão no meio também
                    # deixa o registro sem resposta, e aquela marca diz mais. O que sobra aqui
                    # é perda de contexto REAL com turno depois, mas de INFRAESTRUTURA: nenhum
                    # prompt foi cobrado, então mandar trocar de modelo não conserta nada. Ver
                    # `_sem_resposta` e o comentário na montagem do item. Medido em 2026-09-11:
                    # os 3 casos que o veredito atribuía ao Haiku em 7 dias são todos desta
                    # classe, e se agrupam no tempo (4 em 18 min no dia 07, 3 em 11 min no 08),
                    # que é assinatura de indisponibilidade transitória, não de modelo.
                    elif item["sem_resposta"]:
                        recuperado = [x for x in lista if x["criado"] > item["criado"] and x["texto"].strip()]
                        extra = " (RECUPERADO por compactação posterior)" if recuperado else " e SEM recuperação"
                        problemas.append((item["modelo"], f"resumo VAZIO: a requisição NUNCA COMPLETOU — tokens zerados, nenhum prompt cobrado{extra}{dur}", "sem_resposta"))
                    elif [x for x in lista if x["criado"] > item["criado"] and x["texto"].strip()]:
                        problemas.append((item["modelo"], f"resumo VAZIO sem erro (RECUPERADO por compactação posterior{dur})", "recuperado"))
                    else:
                        problemas.append((item["modelo"], f"resumo VAZIO sem erro e SEM recuperação — PERDA DE CONTEXTO{dur}", "perda"))
        for anterior, atual_item in zip(lista, lista[1:]):
            # Dois vazios seguidos têm o mesmo sha por construção; já foram contados
            # acima como vazios, e repetir aqui inflaria o placar.
            if not anterior["texto"].strip() and not atual_item["texto"].strip():
                continue
            # A REGRA É "com turno novo no meio", e agora ela é conferida. Sem turno entre
            # os dois resumos não houve o que resumir de novo: resumo igual é o esperado, não
            # cópia. Continua sendo REPORTADO, com rótulo próprio, porque dois pedidos de
            # compactação sem trabalho entre eles é sintoma — só não é sintoma do MODELO.
            entre = sum(
                1
                for t in turnos_por_sessao.get(sid, ())
                if anterior["criado"] < t < atual_item["criado"]
            )
            # Resumo mesclado do delta: vale a herança do delta, que o plugin registrou, e o
            # limiar é 100% — a mesma regra da guarda em tempo real, onde está o porquê.
            delta = heranca_delta.get(atual_item["id"])
            taxa_heranca, limite = (
                (delta, 1.0) if delta is not None
                else (heranca_por_linha(atual_item["texto"], anterior["texto"]), HERANCA_LIMITE)
            )
            if taxa_heranca >= limite:
                problemas.append(
                    (
                        atual_item["modelo"],
                        f"herança por linha {taxa_heranca:.1%} >= {limite:.0%} "
                        f"{'no delta ' if delta is not None else ''}({entre} turno(s) no meio)",
                        "catraca",
                    )
                )
            if anterior["sha"] == atual_item["sha"]:
                if entre == 0:
                    sem_turno.append(
                        f"{sid}: resumo idêntico SEM turno entre as duas compactações "
                        f"({atual_item['sha']}) — não é falha do modelo"
                    )
                else:
                    problemas.append(
                        (
                            atual_item["modelo"],
                            f"sha REPETIDO ({atual_item['sha']}, {entre} turno(s) no meio)",
                            "copia_literal",
                        )
                    )
                continue
            # Similaridade de texto também é alta por construção no mesclado; a cópia dele já
            # foi pega acima pelo sha, porque delta sem mudança devolve o anterior byte a byte.
            if delta is not None:
                continue
            razao = SequenceMatcher(None, anterior["texto"], atual_item["texto"]).ratio()
            if razao >= RATIO_LIMITE:
                if entre == 0:
                    sem_turno.append(
                        f"{sid}: similaridade {razao:.3f} SEM turno entre as duas "
                        f"compactações — não é falha do modelo"
                    )
                else:
                    problemas.append(
                        (
                            atual_item["modelo"],
                            f"similaridade {razao:.3f} >= {RATIO_LIMITE} "
                            f"({entre} turno(s) no meio)",
                            "copia_similar",
                        )
                    )
        if not problemas:
            continue
        modelos = sorted({item["modelo"] for item in lista})
        print(f"{sid}  {len(lista)} resumo(s)  [{', '.join(modelos)}]")
        for modelo, descricao, classe in problemas:
            marca = "ATUAL" if modelo in atuais else "histórico"
            print(f"   - {descricao}  ({marca})")
            if classe == "infra":
                infra += 1
            elif classe == "sem_resposta":
                sem_resposta += 1
            elif classe == "encerramento":
                encerramentos += 1
            elif classe == "curto":
                # Mesmo tratamento do truncamento: posto que saiu de uso é história e não
                # pode manter o script vermelho para sempre.
                if modelo in atuais:
                    curtos += 1
                else:
                    falhas_historicas += 1
            elif classe == "raciocinio_antigo":
                antes_do_conserto += 1
            elif classe == "idioma_antigo":
                ingleses_antigos += 1
            elif classe == "idioma":
                if modelo in atuais:
                    ingleses += 1
                else:
                    falhas_historicas += 1
            elif classe == "raciocinio":
                # Mesma regra das outras classes de configuração: posto fora de uso é
                # história e não pode manter o script vermelho para sempre.
                if modelo in atuais:
                    raciocinios += 1
                else:
                    falhas_historicas += 1
            elif classe == "truncado":
                # Truncamento de modelo que NÃO está mais em uso é história, como qualquer
                # outra falha antiga — não pode manter o script vermelho para sempre.
                if modelo in atuais:
                    truncados += 1
                else:
                    falhas_historicas += 1
            elif classe == "catraca":
                catracas += 1
            elif classe == "copia_literal":
                copias_literais += 1
                if modelo in atuais:
                    falhas_atuais += 1
                else:
                    falhas_historicas += 1
            elif classe == "copia_similar":
                copias_similares += 1
                if modelo in atuais:
                    falhas_atuais += 1
                else:
                    falhas_historicas += 1
            elif modelo in atuais:
                falhas_atuais += 1
            else:
                falhas_historicas += 1
        print()

    print(f"sessões com compactação: {len(por_sessao)}   resumos: {total}")
    print(f"falhas no modelo atual: {falhas_atuais}   em configurações antigas: {falhas_historicas}")
    print(
        f"cópias literais: {copias_literais}   quase-cópias (similaridade >= {RATIO_LIMITE}): "
        f"{copias_similares}   catracas (herança por linha >= {HERANCA_LIMITE:.0%}): {catracas}"
    )
    observadas, elegiveis, ausentes = cobertura_da_guarda(por_sessao)
    if elegiveis:
        print(
            f"cobertura da guarda em tempo real: {observadas}/{elegiveis} compactações elegíveis "
            f"observadas ({len(ausentes)} sem evento em ±{JANELA_GUARDA_MS // 1000}s)"
        )
        for sid, instante, modelo, message_id in ausentes:
            data = datetime.fromtimestamp(instante / 1000).astimezone().isoformat(timespec="seconds")
            print(f"   - NÃO OBSERVADA: {sid}/{message_id} em {data} [{modelo}]")
    else:
        print(
            "cobertura da guarda em tempo real: INDETERMINADA "
            f"(sem eventos correlacionáveis em {LOG_GUARDA})"
        )
    if infra:
        print(f"vazios por ERRO de API/aborto (não são do modelo): {infra}")
    if sem_resposta:
        print(f"vazios cuja REQUISIÇÃO NUNCA COMPLETOU (infraestrutura, não o modelo): {sem_resposta}")
    if encerramentos:
        print(f"vazios que são a ÚLTIMA da sessão (encerramento, não perda): {encerramentos}")
    if truncados:
        print(f"resumos TRUNCADOS em max_tokens (conserto é `limit.output`): {truncados}")
    if curtos:
        print(f"resumos CURTOS DEMAIS (abaixo de {PISO_DE_RESUMO} tokens): {curtos}")
    if raciocinios:
        print(f"resumos COM MARCA DE RACIOCÍNIO (conserto é o chat template): {raciocinios}")
    if antes_do_conserto:
        print(f"resumos com marca de raciocínio ANTERIORES ao conserto de 2026-09-12 "
              f"(não pontuam): {antes_do_conserto}")
    if ingleses:
        print(f"resumos EM INGLÊS (conserto é o prompt de compactação): {ingleses}")
    if ingleses_antigos:
        print(f"resumos em inglês ANTERIORES ao conserto de 2026-10-01 (não pontuam): "
              f"{ingleses_antigos}")
    if sem_turno:
        print(f"repetições SEM turno no meio (não são do modelo): {len(sem_turno)}")
        for linha in sem_turno:
            print(f"   - {linha}")
    if falhas_atuais:
        print("\nVEREDITO: o modelo de compactação ATUAL está copiando ou perdendo resumo.")
        return 1
    # VEREDITO SEPARADO de propósito: truncamento é perda de contexto real e reprova, mas o
    # conserto é `limit.output`, não trocar de modelo. Emitir a frase acima aqui mandaria o
    # operador para o lado errado — o mesmo erro de diagnóstico que este script já cometeu
    # com os vazios de infraestrutura e com os encerramentos de sessão.
    if truncados:
        print("\nVEREDITO: o teto de saída está cortando resumo no meio. Suba `limit.output`.")
        return 1
    # VEREDITO SEPARADO pelo mesmo motivo do truncamento: resumo curto demais reprova, mas
    # o primeiro suspeito é a ENTRADA, não o modelo. Mandar trocar de modelo aqui repetiria
    # o erro de diagnóstico que este script já cometeu três vezes.
    if curtos:
        print(f"\nVEREDITO: resumo curto demais (piso {PISO_DE_RESUMO}). Confira se a entrada "
              "está sendo truncada antes de culpar o modelo — no Ollama, `num_ctx` e o "
              "`limit.input` do posto.")
        return 1
    # VEREDITO SEPARADO, pela mesma razão do truncamento e do curto demais: o texto do resumo
    # está contaminado, mas quem conserta é o servidor do posto. Fica por último entre os que
    # reprovam porque é o de menor perda — o conteúdo do resumo continua lá.
    if raciocinios:
        print("\nVEREDITO: o resumo está saindo com marca de raciocínio. Confira o chat "
              "template do posto (`--chat-template-file` em `compactor_args()`) antes de "
              "suspeitar do modelo.")
        return 1
    # VEREDITO SEPARADO, e o último entre os que reprovam: o conteúdo do resumo está lá, mas
    # no idioma errado, e a sessão seguinte o herda. Quem conserta é o prompt, não o modelo.
    if ingleses:
        print("\nVEREDITO: o resumo está saindo em inglês. Confira o que os plugins acrescentam "
              "ao prompt de compactação (`output.context`) — o último texto pesa mais que a "
              "instrução de idioma.")
        return 1
    print("\nVEREDITO: nenhuma falha atribuível ao modelo de compactação atual.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
