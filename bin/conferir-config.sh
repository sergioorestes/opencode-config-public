#!/usr/bin/env bash
# Guarda estrutural deste repositório, no espírito do `ecs/conferir-*.sh` de um repo de trabalho.
# Roda no pre-commit (`.git/hooks/pre-commit` chama este arquivo) e à mão.
#
#   conferir-config.sh              confere ESTE repo + a resolução dentro de cada projeto
#   conferir-config.sh --em <dir>   confere só a resolução de dentro de <dir>
#
#   conferir-config.sh --instalar-hooks   (re)escreve o pre-commit aqui e em cada aderente
#
# REINSTALAR OS HOOKS depois de um clone novo (hook não é versionado pelo git):
#   ~/.config/opencode/bin/conferir-config.sh --instalar-hooks
# Era uma receita em prosa com `printf`, e ela já saiu errada uma vez (escape duplicado, que
# produzia um hook quebrado). Pular uma vez, quando o commit for justamente o conserto:
# `git commit --no-verify`.
#
# POR QUE EXISTE (2026-09-01). São ~215 KB de JSONC editado na mão, mais cinco plugins em
# TypeScript, de que TODA sessão de OpenCode desta máquina depende — e não havia guarda
# nenhuma: nem hook, nem CI. Um erro aqui só aparece no próximo start, e os quatro modos de
# falha que este arquivo confere já aconteceram de verdade:
#
#   (1) JSONC quebrado ou fora do schema — derruba toda sessão da máquina.
#   (2) Slot de modelo apontando para o que não existe. Em 2026-08-28 o
#       `agent.compaction.model` estava `"qwen25-coder-15b-cpu"` (sem prefixo de provider, e
#       ainda por cima o campo `id` em vez da CHAVE do mapa de models): a compactação NUNCA
#       rodou, `Model not found: qwen25-coder-15b-cpu/.`, e o sintoma que apareceu foram
#       QUATRO estouros de contexto numa tarde — o último elo, não o primeiro. Silencioso.
#   (3) Degrau inalcançável no `guarda-laco-tool.ts`. O aviso do `tool.execute.after` só sai
#       quando a chamada EXECUTA, e a recusa do `before` impede a de número `TRAVA + 1`;
#       logo `AVISA > TRAVA` é código morto e a recusa chega sem advertência nenhuma. Foi o
#       que quase entrou em 2026-09-01, ao baixar o teto de 8 para 2.
#   (4) Plugin que não compila — o OpenCode carrega sozinho todo `.ts` de `plugin/`, e um
#       erro de sintaxe lá também só aparece no start.
#
# POR QUE O `--em`, e por que ele NÃO é redundante com o modo padrão (2026-09-01): o
# Dois repos de trabalho têm `opencode.jsonc` PRÓPRIO, e o loader resolve
# global -> OPENCODE_CONFIG -> projeto. Um erro no arquivo do projeto derruba as sessões
# DAQUELE repo e NÃO aparece rodando o script aqui, porque o config de projeto só entra na
# resolução quando o cwd está dentro dele. `--em` roda a resolução de lá.
#
# NOS DOIS PRIMEIROS O ARQUIVO É GITIGNORED (`opencode.jsonc` e `AGENTS.md`; linhas 89/85 do
# `.gitignore` de um repo de trabalho, 455/451 de outro), o que muda o que o hook de PROJETO significa:
# como git nunca vê esses arquivos, nenhum commit pode quebrá-los nem consertá-los. O hook ali
# não é portão sobre a mudança — é conferência periódica pendurada num momento frequente. É
# pouco, e é mais do que zero: sem histórico git, um typo naquele arquivo não tem de onde ser
# revertido.
#
# Um repo de trabalho (entrou em 2026-09-01) é o único em que o hook DAQUI é portão de verdade:
# o `opencode.jsonc` dele é versionado no repositório da config (com symlink
# no projeto), então toda mudança naquele arquivo passa por um commit daqui e é conferida
# ANTES de valer. Nos outros a conferência é periódica pelo motivo do parágrafo acima. O hook
# instalado dentro de um repo de trabalho continua sendo o periódico de sempre — nenhum commit de lá
# alcança um arquivo que o `.gitignore` de lá ignora.
#
# Um terceiro repo de trabalho (entrou em 2026-09-01) é o caso INVERSO, e vale conhecer:
# ele não tem `opencode.jsonc` de projeto, e o `AGENTS.md` dele NÃO é ignorado — é arquivo
# rastreável de um repo com origin e PRs. Ali o `--em` confere só a resolução global vista de dentro, que é a
# checagem mais fraca das três; fica porque o dia em que aquele repo ganhar config próprio a
# guarda já existe, e porque um `AGENTS.md` que quebrasse o schema seria pego.
#
# NÃO CONFERE COMPORTAMENTO, e isso é de propósito: as medições que sustentam as decisões
# deste repo (prefixo por agente, truncamento do Ollama, cadência do marcapasso) precisam de
# modelo no fio e não cabem num hook. Aqui só entra o que é verificável em segundos e cujo
# erro é MUDO — o hook existe para o silêncio, não para a opinião.
#
# CUSTO medido em 2026-09-01: `debug config` 1,2 s e `models` 1,6 s, ou seja ~3 s por
# resolução conferida. O modo padrão faz SEIS (este repo e os cinco de `REPOS_CONFERIDOS`);
# o `--em` de um hook de projeto faz uma. Esta conta anda com a lista — eram quatro quando
# ela tinha três projetos, e ficou desatualizada calada quando um repo de trabalho entrou.
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OC="$HOME/.bun/bin/opencode"
falhas=0

# QUAL CONFIG O `debug config` RESOLVE (2026-09-30). O OpenCode lê `$XDG_CONFIG_HOME/opencode`,
# e não o `$REPO`: rodado de um worktree — que é o que o hook de pre-commit faz, com o
# `show-toplevel` do worktree —, este script conferia os ARQUIVOS do worktree contra a config
# resolvida da ATIVA. Fora da config ativa, e sem XDG vindo de quem chamou, o `debug config`
# passa a resolver o próprio `$REPO`, por um link num diretório temporário.
# O ISOLAMENTO É PARCIAL, medido no mesmo dia: o `opencode.jsonc` resolvido é o do `$REPO`
# (54.879 bytes contra 58.201 da ativa), mas os plugins de `plugin/` que a instância CARREGA
# continuam sendo os de ~/.config/opencode — o `failed to load plugin` do `guarda-ciclo` da
# ativa apareceu em toda rodada deste script feita num worktree já corrigido.
_XDG_REPO=""
if [ "$REPO" != "$HOME/.config/opencode" ] && [ -z "${XDG_CONFIG_HOME:-}" ]; then
  _XDG_REPO=$(mktemp -d)
  ln -s "$REPO" "$_XDG_REPO/opencode"
fi

# A GUARDA NÃO PODE MUDAR O QUE CONFERE (2026-09-30). O `debug config` sobe uma instância, e a
# instância reescreve a versão do `@opencode-ai/plugin` no `package.json` do diretório de config
# para a do binário — num commit, isso sujava a árvore logo depois de conferi-la, e desfez um
# bump deliberado uma vez. Os dois arquivos voltam ao que eram ao sair, qualquer que seja a saída.
_PKG_ANTES=$(cat "$REPO/package.json" 2>/dev/null || true)
_LOCK_ANTES=$(cat "$REPO/bun.lock" 2>/dev/null || true)
_restaurar() {
  [ -n "$_PKG_ANTES" ] && [ "$(cat "$REPO/package.json" 2>/dev/null)" != "$_PKG_ANTES" ] \
    && printf '%s\n' "$_PKG_ANTES" > "$REPO/package.json"
  [ -n "$_LOCK_ANTES" ] && [ "$(cat "$REPO/bun.lock" 2>/dev/null)" != "$_LOCK_ANTES" ] \
    && printf '%s\n' "$_LOCK_ANTES" > "$REPO/bun.lock"
  [ -n "$_XDG_REPO" ] && rm -rf "$_XDG_REPO"
  return 0
}
trap _restaurar EXIT

# Piso de janela do slot de compactação. Ver o bloco em `conferir_resolucao`: é a janela dos
# primários e cobre a maior compactação já medida (27.679 tokens). Mexeu aqui? Releia lá.
CTX_MINIMO_COMPACTACAO=32768

# A lista vem de `bin/repos-aderentes.sh`, FONTE ÚNICA lida também pelo wrapper — mas o que
# ESTE script usa é `REPOS_CONFERIDOS`, não `REPOS_ADERENTES`. Os dois conjuntos não são
# iguais: aderente RECEBE o config compartilhado do trabalho, conferido TEM config de projeto
# editado à mão e ganha hook. Um repo de trabalho é o caso que os separa — repo Python que deve ser
# conferido e não deve receber regra de método em C#. O critério de cada um está lá.
# Repo ausente do disco é PULADO, não é erro: nem toda máquina tem todos os clones.
LISTA="$REPO/bin/repos-aderentes.sh"
if [ -r "$LISTA" ]; then
  # shellcheck source=repos-aderentes.sh
  . "$LISTA"
else
  echo "conferir-config: FALHOU — $LISTA não existe ou não é legível" >&2
  exit 1
fi
PROJETOS=(${REPOS_CONFERIDOS[@]+"${REPOS_CONFERIDOS[@]}"})

erro() { echo "conferir-config: FALHOU — $*" >&2; falhas=$((falhas + 1)); }
ok()   { echo "conferir-config: ok — $*"; }

# v2 descarta entrada `mcp` sem `type`: $1 global e $2 compartilhado definem, os demais são conferidos (2026-10-20)
conferir_mcp_dos_arquivos() {
  local saida conferidos achados linha
  if ! saida="$(python3 - "$REPO/checar-compactacao.py" "$@" <<'PY'
import importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location("checar_compactacao", sys.argv[1])
checar = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checar)
sem_enabled = lambda e: {k: v for k, v in e.items() if k != "enabled"}
definicoes = {}
conferidos = 0
for posicao, caminho in enumerate(sys.argv[2:]):
    if not os.path.exists(caminho):
        continue
    try:
        cfg = json.loads(checar.strip_jsonc(open(caminho, encoding="utf-8").read()))
    except ValueError as e:
        print(f"{caminho} não parseia ({e}) — a guarda de MCP não o enxerga")
        continue
    conferidos += 1
    for nome, entrada in (cfg.get("mcp") or {}).items():
        if not isinstance(entrada, dict):
            continue
        if "type" not in entrada:
            print(f"{caminho}: `mcp.{nome}` sem `type` — o v2 descarta a entrada; repita a definição inteira")
        elif posicao < 2:
            definicoes[nome] = entrada
        elif nome in definicoes and sem_enabled(entrada) != sem_enabled(definicoes[nome]):
            print(f"{caminho}: `mcp.{nome}` difere da definição global/compartilhada fora o `enabled`")
print(f"#{conferidos}")
PY
)"; then
    erro "mcp: a guarda de entrada sem \`type\` quebrou ao rodar — nenhum opencode.jsonc foi conferido"
    return
  fi
  conferidos="${saida##*#}"
  achados="${saida%#*}"
  if [ -n "${achados//[[:space:]]/}" ]; then
    while IFS= read -r linha; do
      [ -n "$linha" ] && erro "mcp: $linha"
    done <<< "$achados"
  elif [ "${conferidos:-0}" -gt 0 ] 2>/dev/null; then
    ok "mcp: $conferidos opencode.jsonc conferido(s), toda entrada \`mcp\` traz \`type\` e bate com a definição"
  else
    erro "mcp: nenhum opencode.jsonc conferido — a guarda de entrada sem \`type\` não rodou"
  fi
}

# O `debug config` da v2 lista FONTES, não devolve mais o documento resolvido da v1.
# As guardas de plugins precisam da lista deliberadamente escrita neste repositório, então
# leem o JSONC cru e aceitam a chave v2 `plugins` (com fallback para worktrees antigos).
CONFIG_PLUGINS_DO_REPO=$(python3 - "$REPO/opencode.jsonc" <<'PY'
import json, re, sys
texto = open(sys.argv[1], encoding="utf-8").read()
cfg = json.loads("\n".join(l for l in texto.splitlines() if not re.match(r"^\s*//", l)))
# v2 carrega as duas chaves; `plugin` é onde o `opencode-quota init` grava
print(json.dumps(cfg.get("plugins", []) + cfg.get("plugin", [])))
PY
) || CONFIG_PLUGINS_DO_REPO=""

# Janela (`context`) de um slot `provider/chave`, ou vazio se não der para saber. DUAS
# FONTES porque os slots vêm de dois lugares: modelo declarado à mão (ollama, llamacpp)
# traz `limit.context` no próprio config, que chega em $2; modelo de CATÁLOGO (anthropic)
# não, e o número mora no cache do models.dev.
janela_do_slot() {
  printf '%s' "$2" | SLOT="$1" CACHE="$HOME/.cache/opencode/models.json" python3 -c '
import sys, json, os
slot = os.environ["SLOT"]
if "/" not in slot:
    sys.exit(0)
d = json.load(sys.stdin)
prov, chave = slot.split("/", 1)
ctx = (((d.get("provider", {}).get(prov, {}).get("models", {}).get(chave, {})).get("limit") or {})).get("context")
if not ctx:
    try:
        cat = json.load(open(os.environ["CACHE"]))
        ctx = cat[prov]["models"][chave]["limit"]["context"]
    except Exception:
        ctx = None
print(ctx or "")
'
}

# O slot de compactação é servido pela MESMA máquina que serve os agentes? Devolve a
# baseURL quando sim, string vazia quando não. Provider sem `options.baseURL` (o
# `anthropic`, por exemplo) nunca é co-residente.
baseurl_local_do_slot() {
  printf '%s' "$2" | SLOT="$1" python3 -c '
import sys, json, os, re
slot = os.environ["SLOT"]
if "/" not in slot:
    sys.exit(0)
d = json.load(sys.stdin)
prov = slot.split("/", 1)[0]
url = ((d.get("provider", {}).get(prov, {}).get("options") or {})).get("baseURL") or ""
print(url if re.search(r"//(localhost|127\\.0\\.0\\.1|\\[::1\\])[:/]", url) else "")
'
}

# === A JANELA DO SLOT DE COMPACTAÇÃO (2026-09-01) =====================================
# O slot de compactação já foi parar num modelo de janela pequena TRÊS vezes — 28/08 (cola
# perdida num conserto de prefixo), o um commit anterior, depois revertido, e de novo em
# 01/09, quando rodou 31 compactações no `qwen2.5-coder-1.5b-cpu` contra 10 no Haiku. A
# checagem de existência diz `ok` nas três: o modelo EXISTE em `opencode models`.
#
# O ESTRAGO É MUDO, que é o critério deste script: o Ollama não recusa prompt maior que a
# janela, ele TRUNCA pela cabeça (`num_ctx 4096` -> `prompt_eval_count 2050`) e o OpenCode
# grava o resumo sem uma linha de erro. Sobra na janela o resumo ANTERIOR mais a instrução
# de reescrevê-lo, sem conversa nenhuma — o modelo devolve o prior, ou inventa. Só aparece
# em `journalctl -u ollama | grep truncating`, que ninguém olha durante o trabalho.
#
# O PISO É POR CAUSA, NÃO POR FORNECEDOR: 32.768 é a janela dos agentes primários e cobre a
# maior compactação real já medida (27.679 tokens de entrada, em 01/09; a série vai de 4.356
# a 27.679). Amarrar em `anthropic/*` proibiria a experiência que a nota do slot deixa em
# aberto — e continua proibido amarrar assim, veja o parágrafo seguinte.
#
# === O `qwen3-coder30-cpu` FOI MEDIDO, EM 2026-09-09, E REPROVOU POR OUTRA CAUSA ========
# Este bloco dizia "um local com janela de verdade — o `qwen3-coder30-cpu`, se for medido um
# dia — passa". Foi medido, e a janela nem chegou a ser o problema: os 44k que se citavam
# contra ele são o GATILHO, não o pedido, que tem p50 de 7.775 e p99 de 25.286 tokens em 350
# compactações reais do `opencode.db` — 349 delas CABERIAM. O que reprova é CO-RESIDÊNCIA.
#
# A compactação não é escolhida: ela dispara sozinha, no meio da sessão, quando a máquina já
# está com o modelo DAQUELA sessão carregado. E os PESADOS não cabem juntos nesta máquina de
# 31 GiB. Com o `llama-server` de pé (22 GB residentes, unit `enabled`):
#   * o tag de GPU (`qwen3-coder30-opencode`) NÃO CARREGA — `offloaded 0/49 layers to GPU` e
#     ainda assim `cudaMalloc failed` no buffer de compute de 560,41 MiB, HTTP 500 no
#     `/v1/chat/completions` depois de 55 s. Zero camadas na GPU e ainda refém dela.
#   * o tag `-cpu` carrega (`CPU_REPACK model buffer size = 13432.50 MiB`) e leva o swap de
#     1,7 GiB a 15 de 15 GiB, esgotado, com 2m04s para um pedido de 674 tokens.
# Ou seja: o slot de compactação não pode ser servido pela MESMA máquina que serve os
# agentes. É por isso que a checagem abaixo pergunta pela `baseURL` e não pelo nome do
# provider — um modelo local em OUTRA máquina passa, e um `anthropic/*` que um dia fosse
# servido por localhost reprovaria. A regra é a causa medida, não o fornecedor.
#
# E ELA PRECISAVA EXISTIR: às 13:26 de 2026-09-09 o slot foi trocado para
# `ollama/qwen3-coder30-cpu` numa sessão paralela e o commit passou VERDE — o bloco (5f) só
# espelha os dois modelos do wrapper, e este bloco só conferia janela, que o `-cpu` tem
# (32.768). Apontar a compactação para o pior modelo medido para a função era, até aqui,
# uma mudança de UMA LINHA que nenhuma guarda via.
#
# Janela desconhecida AVISA e não reprova — derrubar o commit por um cache ausente trocaria
# um erro mudo por um falso positivo barulhento.
#
# CHAMADA DE DOIS LUGARES desde 2026-09-02, e é por isso que virou função: o slot pode vir
# do config resolvido OU do literal que o `bin/opencode` injeta por `OPENCODE_CONFIG_CONTENT`.
# $1 rótulo, $2 onde (para a mensagem), $3 slot, $4 config resolvida.
conferir_janela_compactacao() {
  local rotulo="$1" onde="$2" slot="$3" ctx url_local
  url_local=$(baseurl_local_do_slot "$slot" "$4")
  # EXCEÇÃO NOMEADA, e só uma (2026-09-09). O provider `compactor` existe unicamente para
  # este posto e a decisão dele é MEDIDA, não conveniente — o que esta guarda pega é a troca
  # ACIDENTAL, e essa não é. O que o separa dos outros locais, ponto a ponto:
  #   * é SOB DEMANDA. Não fica residente: sobe pelo `POST /start/compactor` do launcher
  #     quando o agente `compaction` aparece, e é derrubado depois. 44% das sessões do 27B
  #     nunca compactam (52 de 119 em 30 dias), então o custo em repouso é zero.
  #   * NÃO DESPEJA. Roda em processo próprio (:8010), fora do escalonador do Ollama, então
  #     o `OLLAMA_MAX_LOADED_MODELS` não o alcança. Medido: os três — 27B na GPU, 9b em CPU e
  #     o `small_model` no Ollama — conviveram com 16,3 GB livres e zero despejo. É o
  #     contrário do que acontecia servindo o mesmo modelo pelo Ollama, onde um pedido alheio
  #     esperou 11m37s na fila e desistiu com `499`.
  #   * está MEDIDO ponta a ponta: 8 de 8 seções do template, merge saudável (similaridade
  #     0,66-0,71, longe do 0,98 de cópia) e 8,3 min no p50 real de 11.325 tokens.
  # O CUSTO ACEITO, para quem for reverter saber o que está desfazendo: 8,3 min contra 21,9 s
  # do Haiku. A troca só se paga em sessão que escolheu não gastar assinatura.
  # Para os DEMAIS locais a guarda continua valendo inteira — `ollama/*` e `llamacpp/*` no
  # slot seguem reprovando, e é isso que ela foi escrita para pegar.
  case "$slot" in compactor/*) url_local="" ;; esac
  if [ -n "$url_local" ]; then
    erro "$rotulo: $onde = \`$slot\` é servido por \`$url_local\`, a MESMA máquina que serve os agentes, e a compactação dispara sozinha no meio da sessão. Local PESADO não cabe junto: o tag de 18,5 GB levou o swap a 15 de 15 GiB e gastou 2m04s para 674 tokens (2026-09-09). Local LEVE cabe — o provider \`compactor\` (6,6 GB, sob demanda, servidor próprio) é a exceção NOMEADA e medida. Se o seu caso for esse, declare a exceção como aquela foi; não afrouxe esta regra."
  fi
  ctx=$(janela_do_slot "$slot" "$4")
  if [ -z "$ctx" ]; then
    echo "conferir-config: AVISO — $rotulo: janela de \`$slot\` desconhecida; não dá para conferir o slot de compactação" >&2
  elif [ "$ctx" -lt "$CTX_MINIMO_COMPACTACAO" ]; then
    erro "$rotulo: $onde = \`$slot\` tem janela de $ctx tokens, abaixo do piso de $CTX_MINIMO_COMPACTACAO — compactação truncada devolve o resumo anterior ou inventa, em silêncio"
  else
    ok "$rotulo: o slot de compactação tem janela ($slot, $ctx)"
  fi
}

# Resolve o config DE DENTRO de $1 e confere que todo slot de modelo existe. É o par de
# checagens que depende do cwd — as três de (3) a (5) são sobre arquivos deste repo.
conferir_resolucao() {
  local dir="$1" rotulo="$2" anterior="$PWD"
  cd "$dir" 2>/dev/null || { erro "$rotulo: não consegui entrar em $dir"; return; }

  # ── NÃO TROQUE ESTE ARQUIVO TEMPORÁRIO POR `$(... )` DIRETO — MEDIDO EM 2026-09-04 ──
  # O OpenCode v1 truncava `debug config` quando stdout era pipe. A v2 transformou esse
  # comando em lista de fontes; a configuração normalizada agora vem de `/api/config` e é
  # convertida pelo helper versionado, mantendo o formato consumido pelas guardas abaixo.
  # O cuidado com arquivo fica porque a resposta ainda pode ultrapassar um buffer de pipe.
  # Historicamente, `opencode debug config` truncava o próprio stdout em UM buffer quando era
  # pipe: ele escreve e sai sem esperar o leitor drenar. Medido num repo de trabalho, com o
  # config de 66.473 bytes:
  #     para ARQUIVO ... 66473 bytes (completo)
  #     para PIPE ...... 65536 bytes (= a capacidade padrão do pipe no Linux, exata)
  # Enquanto a resolução coube em 64 KiB isto era invisível; o agente `ts-coder`, somado no
  # mesmo dia, passou dos 60.151 para 66.473 e o defeito apareceu. Esse agente foi removido em
  # 2026-09-05 e a folga voltou, mas a checagem FICA: o teto é do `opencode`, não dele.
  #
  # E O MODO DE FALHA ERA SILENCIOSO, que é o que torna isto grave: o JSON truncado
  # explodia no `janela_do_slot`, o `except` de lá caía no cache `models.json`, e o checker
  # seguia imprimindo `ok` para TODOS os slots — aprovando sem ter lido a config. O sintoma
  # visível era só um traceback de `JSONDecodeError` no stderr, entre linhas de `ok`.
  # `cat` de um arquivo para o `$( )` não trunca: ele bloqueia e drena.
  local resolvida tmp_resolvida tmp_fontes
  tmp_resolvida=$(mktemp)
  tmp_fontes=$(mktemp)
  # `OPENCODE_CONFIG_CONTENT` SAI DO AMBIENTE AQUI — 2026-10-14. O que este bloco resolve é a
  # config DO REPOSITÓRIO (é o que o nome `RESOLVIDA_DO_REPO` promete, e é contra ela que o
  # bloco (5f) confere as listas do wrapper). Mas o `bin/opencode` EXPORTA essa variável
  # (linhas 487 e 498) para aplicar o modelo do alias ao agente primário, e o `api
  # GET /api/config` a mescla por cima da resolução. Rodado de dentro de uma sessão
  # `oc-claude-work`, o checker via `agent.dotnet.model = anthropic/claude-opus-5` no lugar do
  # `llamacpp/qwen3.8-27b` que o `opencode.jsonc` declara, e o (5f) acusava DUAS divergências
  # nos dois sentidos — falha que sumia ao rodar o mesmo script fora da TUI. O pre-commit roda
  # fora da sessão e nunca viu isso; quem rodasse o script à mão, de dentro, levava o falso
  # positivo. Desexportar aqui faz as duas invocações concordarem.
  if [ -n "$_XDG_REPO" ]; then
    env -u OPENCODE_CONFIG_CONTENT XDG_CONFIG_HOME="$_XDG_REPO" "$OC" api --standalone GET /api/config >"$tmp_fontes" 2>/dev/null
  else
    env -u OPENCODE_CONFIG_CONTENT "$OC" api --standalone GET /api/config >"$tmp_fontes" 2>/dev/null
  fi
  if ! python3 "$REPO/bin/config-resolvida-v2.py" <"$tmp_fontes" >"$tmp_resolvida" 2>/dev/null; then
    : >"$tmp_resolvida"
  fi
  resolvida=$(cat "$tmp_resolvida"); rm -f "$tmp_resolvida" "$tmp_fontes"
  if [ -z "$resolvida" ]; then
    erro "$rotulo: \`opencode debug config\` não resolveu (JSONC inválido ou fora do schema)"
    cd "$anterior" || true
    return
  fi
  ok "$rotulo: o config resolve"
  # O bloco (5) confere o literal do wrapper contra ESTA resolução: é ela que declara os
  # providers locais, e o `OPENCODE_CONFIG_CONTENT` do wrapper é mesclado por cima dela.
  [ "$rotulo" = "config" ] && RESOLVIDA_DO_REPO="$resolvida"

  # `opencode models` lista `provider/chave` — a MESMA forma que os slots exigem. Comparar
  # contra ela pega os dois erros de 2026-08-28 de uma vez: falta de prefixo e uso do campo
  # `id` no lugar da chave do mapa. Rodado de DENTRO do diretório porque o config de projeto
  # pode declarar provider ou modelo próprio.
  local disponiveis slots antes=$falhas
  disponiveis=$("$OC" models 2>/dev/null)
  [ "$rotulo" = "config" ] && MODELOS_DO_REPO="$disponiveis"
  if [ -z "$disponiveis" ]; then
    erro "$rotulo: \`opencode models\` não devolveu nada — não dá para conferir os slots"
    cd "$anterior" || true
    return
  fi

  slots=$(printf '%s' "$resolvida" | DISPONIVEIS="$disponiveis" python3 -c '
import sys, os, json
d = json.load(sys.stdin)
disponiveis = set(os.environ.get("DISPONIVEIS", "").splitlines())

def variants_do_config(valor_base):
    # valor_base = "provider/chave"; devolve ids das variants declaradas em config
    if "/" not in valor_base:
        return set()
    prov, chave = valor_base.split("/", 1)
    provs = d.get("provider") or d.get("providers") or {}
    mod = provs.get(prov, {}).get("models", {}).get(chave)
    if not isinstance(mod, dict):
        return set()
    vs = mod.get("variants")
    if isinstance(vs, list):
        return {v.get("id") for v in vs if isinstance(v, dict) and v.get("id")}
    if isinstance(vs, dict):
        return set(vs.keys())
    return set()

def verifica(onde, valor):
    base = valor.split("#", 1)[0]
    if base not in disponiveis:
        print("ERRO\t%s\t%s\tbase" % (onde, valor))
        return
    if "#" in valor:
        variant = valor.split("#", 1)[1]
        if variant not in variants_do_config(base):
            print("ERRO\t%s\t%s\tvariant" % (onde, valor))

for chave in ("model", "small_model"):
    if d.get(chave):
        verifica(chave, d[chave])
for nome, a in sorted(d.get("agent", {}).items()):
    if a.get("model"):
        verifica("agent.%s.model" % nome, a["model"])
')
  while IFS=$'\t' read -r _tag onde valor motivo; do
    [ "$_tag" = ERRO ] || continue
    if [ "$motivo" = variant ]; then
      erro "$rotulo: $onde = \"$valor\" usa um \`#variant\` não declarado em \`provider.<prov>.models.<chave>.variants\`"
    else
      erro "$rotulo: $onde = \"$valor\" não existe em \`opencode models\` (o valor é \`provider/CHAVE do mapa de models\`, não o campo \`id\`)"
    fi
  done <<< "$slots"
  [ "$falhas" -eq "$antes" ] && ok "$rotulo: todos os slots de modelo resolvem"

  # A janela do slot de compactação — o porquê está na função, lá em cima.
  local slot_compact
  slot_compact=$(printf '%s' "$resolvida" | python3 -c '
import sys, json
print(((json.load(sys.stdin).get("agent", {}).get("compaction") or {}).get("model") or ""))
')
  [ -n "$slot_compact" ] && conferir_janela_compactacao "$rotulo" "agent.compaction.model" "$slot_compact" "$resolvida"

  cd "$anterior" || true
}

# --- modo `--instalar-hooks`: escreve o hook neste repo e em cada aderente -------------
# O STUB VIVE AQUI, e é por isso que este modo existe (2026-09-01): hook não é versionado
# pelo git, então cada repo tinha a sua cópia escrita à mão a partir de uma receita no
# cabeçalho. Quatro cópias de seis linhas é quatro lugares para divergir, e a receita em
# prosa já saiu errada uma vez (escape duplicado, que produzia um hook quebrado).
# SOBRESCREVE hook existente, mas só depois de conferir que é um dos nossos: hook de outra
# origem é PRESERVADO e reportado, porque um repo pode ter um pre-commit que ninguém aqui
# escreveu e perdê-lo em silêncio seria pior do que não instalar.
if [ "${1:-}" = "--instalar-hooks" ]; then
  instalar() {
    local raiz="$1" corpo="$2" alvo="$1/.git/hooks/pre-commit"
    if [ ! -d "$raiz/.git" ]; then
      echo "conferir-config: pulado — $raiz não é um repositório git"
      return
    fi
    if [ -e "$alvo" ] && ! grep -q "conferir-config.sh" "$alvo" 2>/dev/null; then
      echo "conferir-config: PRESERVADO — $alvo existe e não é nosso; instale à mão se quiser"
      return
    fi
    printf '%s\n' "$corpo" > "$alvo" && chmod +x "$alvo" && echo "conferir-config: hook instalado em $raiz"
  }

  instalar "$REPO" '#!/usr/bin/env bash
# Escrito por `bin/conferir-config.sh --instalar-hooks`. Não edite aqui: hook não é
# versionado, e a próxima instalação sobrescreve.
exec "$(git rev-parse --show-toplevel)/bin/conferir-config.sh" --pre-commit'

  for dir in ${PROJETOS[@]+"${PROJETOS[@]}"}; do
    [ -d "$dir" ] || { echo "conferir-config: pulado — $dir não existe nesta máquina"; continue; }
    instalar "$dir" '#!/usr/bin/env bash
# Escrito por `~/.config/opencode/bin/conferir-config.sh --instalar-hooks`. Confere que o
# config do OpenCode RESOLVE de dentro deste repositório; o porquê está no cabeçalho daquele
# script. Não edite aqui: hook não é versionado, e a próxima instalação sobrescreve.
# Pular uma vez: git commit --no-verify
exec "$HOME/.config/opencode/bin/conferir-config.sh" --em "$(git rev-parse --show-toplevel)"'
  done
  exit 0
fi

# --- modo `--pre-commit`: o que vai ser COMMITADO é o que foi conferido? --------------
# Este script lê os arquivos do DISCO. No pre-commit isso quer dizer que ele confere a
# ÁRVORE DE TRABALHO, não o índice — e as duas divergem em todo commit parcial
# (`git add -p`, `git apply --cached`, `git commit <caminho>`) e sempre que sobra edição
# não-staged num arquivo que está sendo commitado. Nesses casos o verde é sobre um estado
# que não é o que entra no histórico, e alguém restaurando numa máquina nova recebe o
# estado que ninguém conferiu.
#
# CONFERIR O ÍNDICE DE VERDADE NÃO DÁ, e foi MEDIDO em 2026-09-02, não suposto: as duas
# alavancas que existiriam para resolver um config alternativo, `OPENCODE_CONFIG` e
# `OPENCODE_CONFIG_DIR`, são ADITIVAS — apontadas para outro arquivo, o
# `~/.config/opencode/opencode.jsonc` real continua carregado (9 agentes viram 12, e a
# lista de `plugin` volta inteira do arquivo real). Só sairia validando com o arquivo real
# fora do lugar, e mover o config do usuário durante um commit é pior que o problema.
#
# Então aqui a divergência não é consertada, é DITA — e reprova. Commit parcial deliberado
# passa com `CONFERIR_PARCIAL=1 git commit ...`, que é explícito e fica no histórico do
# shell de quem o fez.
if [ "${1:-}" = "--pre-commit" ]; then
  divergentes=$(git -C "$REPO" diff --name-only -- \
    opencode.jsonc bin plugin 2>/dev/null)
  if [ -n "$divergentes" ] && [ -z "${CONFERIR_PARCIAL:-}" ]; then
    echo "conferir-config: FALHOU — o índice difere da árvore nestes arquivos, que são os que" >&2
    echo "                 esta guarda lê; o que foi conferido não é o que vai ser commitado:" >&2
    printf '                   %s\n' $divergentes >&2
    echo "                 Deliberado? repita com CONFERIR_PARCIAL=1 git commit ..." >&2
    exit 1
  fi
  shift
fi

# --- modo `--em <dir>`: só a resolução daquele diretório ------------------------------
if [ "${1:-}" = "--em" ]; then
  if [ -z "${2:-}" ]; then
    echo "conferir-config: --em exige um diretório" >&2
    exit 2
  fi
  conferir_resolucao "$2" "$(basename "$2")"
  conferir_mcp_dos_arquivos "$REPO/opencode.jsonc" ${OPENCODE_CONFIG_COMPARTILHADA:+"$OPENCODE_CONFIG_COMPARTILHADA"} "$2/opencode.jsonc"
  if [ "$falhas" -gt 0 ]; then
    echo "conferir-config: $falhas falha(s) — commit abortado." >&2
    exit 1
  fi
  echo "conferir-config: tudo certo."
  exit 0
fi

# --- modo padrão: este repo, por inteiro ----------------------------------------------
conferir_resolucao "$REPO" "config"

# (3) invariante dos degraus do guarda-laço
guarda="$REPO/plugin/guarda-laco-tool.ts"
if [ -r "$guarda" ]; then
  avisa=$(grep -oP '^const AVISA = \K[0-9]+' "$guarda")
  trava=$(grep -oP '^const TRAVA = \K[0-9]+' "$guarda")
  if [ -z "$avisa" ] || [ -z "$trava" ]; then
    erro "guarda-laco-tool.ts: não achei \`const AVISA\`/\`const TRAVA\` (o formato mudou?)"
  elif [ "$avisa" -gt "$trava" ]; then
    erro "guarda-laco-tool.ts: AVISA ($avisa) > TRAVA ($trava) — o aviso vira código morto, porque a chamada que o alcançaria é recusada antes de executar"
  else
    ok "guarda-laço: AVISA=$avisa <= TRAVA=$trava"
  fi
fi

# (4) todo plugin compila. O OpenCode carrega sozinho todo `.ts` de `plugin/`; `.bak-*` não
# é `.ts` e fica de fora.
for f in "$REPO"/plugin/*.ts; do
  [ -e "$f" ] || continue
  if ! "$HOME/.bun/bin/bun" build "$f" --target=bun --outfile=/dev/null >/dev/null 2>&1; then
    erro "$(basename "$f") não compila (\`bun build\`)"
  fi
done
[ -d "$REPO/plugin" ] && ok "plugins compilam"

# (4d) OS PLUGINS PASSAM NO TYPE-CHECK, e não só no `bun build` (2026-09-03). Medido: o
# `bun build --target=bun` APAGA tipo sem conferir. Trocando `event:` por `eventoErrado:` no
# `avisos-claude-auth.ts` — um gancho que o OpenCode nunca vai chamar — o build sai
# `Bundled 2 modules` e a checagem (4) diz "plugins compilam" com o plugin morto dentro. Os
# ganchos são tipados (`Hooks` do `@opencode-ai/plugin`: `event`, `config`, `tool`, `auth`),
# então nome errado É erro de tipo — só não havia nada rodando type-check nesta máquina.
# As duas checagens ficam LADO A LADO de propósito: o `bun build` pega erro de sintaxe mesmo
# sem `node_modules`, e é o que sobra quando as dependências não estão instaladas.
# Dependência ausente é FALHA e não silêncio: sem os tipos, este bloco não confere nada, e um
# bloco que cala é o modo de falha que o (5b) já pagou uma vez.
if [ -f "$REPO/tsconfig.json" ]; then
  if [ ! -d "$REPO/node_modules/typescript" ]; then
    erro "type-check dos plugins não rodou: falta \`node_modules\` — rode \`bun install\` neste repositório (a receita do README já traz a linha)"
  else
    # O TSC LOCAL, e não `bunx tsc` — corrigido em 2026-09-17. O `bunx` RESOLVE o pacote a
    # cada chamada e escreve o progresso do instalador no stderr (`Resolving dependencies`,
    # `Resolved, downloaded and extracted [2]`, `Saved lockfile`). Como o laço abaixo tratava
    # CADA linha da saída como diagnóstico, essas três viravam três `FALHOU` e abortavam o
    # commit sem defeito nenhum embaixo — e guarda que dispara à toa ensina o `--no-verify`,
    # que é como uma guarda para de valer no dia em que ela tiver razão. O binário local já é
    # PRÉ-REQUISITO deste bloco (o ramo de cima falha sem `node_modules/typescript`), então
    # usá-lo não acrescenta dependência: tira uma resolução de rede do caminho do commit.
    saida_tsc=$("$HOME/.bun/bin/bun" "$REPO/node_modules/typescript/bin/tsc" \
      --noEmit --project "$REPO/tsconfig.json" 2>&1) && status_tsc=0 || status_tsc=$?
    # Segundo cinto: só conta como erro a linha que TEM forma de diagnóstico do tsc
    # (`error TS<n>`), que cobre tanto erro de código quanto erro de configuração (TS5083 e
    # companhia). Ruído que sobrar fica FORA da contagem, mas não é engolido — ver o ramo do
    # status abaixo.
    diagnosticos=$(printf '%s\n' "$saida_tsc" | grep -E 'error TS[0-9]+' || true)
    if [ -n "$diagnosticos" ]; then
      while IFS= read -r linha; do
        [ -z "$linha" ] && continue
        erro "type-check: $linha"
      done <<< "$diagnosticos"
    elif [ "$status_tsc" -ne 0 ]; then
      # Falhou sem diagnóstico reconhecível: NÃO passa batido, mas vira UMA falha com a saída
      # crua em vez de uma por linha. É o caso em que o filtro acima erraria por excesso.
      erro "type-check: tsc saiu $status_tsc sem diagnóstico reconhecível — saída: $(printf '%s' "$saida_tsc" | tr '\n' ' ' | cut -c1-300)"
    else
      ok "plugins passam no type-check (tsc --noEmit)"
    fi
  fi
fi

# (4f) As métricas de compactação têm teste unitário porque um falso casamento da guarda
# mascara justamente a compactação que ela deixou de observar. Usa só a stdlib do Python:
# o pre-commit não deve depender do ambiente virtual de projeto nenhum.
if [ -d "$REPO/tests" ]; then
  saida_testes=$(PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover \
    -s "$REPO/tests" -p 'test_*.py' 2>&1) && status_testes=0 || status_testes=$?
  if [ "$status_testes" -ne 0 ]; then
    erro "testes Python saíram $status_testes — saída: $(printf '%s' "$saida_testes" | tr '\n' ' ' | cut -c1-500)"
  else
    ok "métricas de compactação passam nos testes unitários"
  fi
fi

# (4h) O compactador divide CPU e banda de memória com o 27B. O perfil 10/20 é o mais
# rápido quando o 27B está ocioso, mas derruba sua geração de 6,35 para 0,78 tok/s quando
# os dois calculam; 4/4 preserva 5,06 tok/s. O teste executa a função real extraída do
# launcher com respostas de `/slots` ocupada, ociosa e indisponível, além do override.
if [ -r "$REPO/tests/llama-launcher.test.sh" ]; then
  saida_launcher=$(cd "$REPO" && bash tests/llama-launcher.test.sh 2>&1) \
    && status_launcher=0 || status_launcher=$?
  if [ "$status_launcher" -ne 0 ]; then
    erro "launcher: tests/llama-launcher.test.sh saiu $status_launcher — saída: $(printf '%s' "$saida_launcher" | tr '\n' ' ' | cut -c1-500)"
  else
    ok "launcher seleciona threads do compactador conforme a atividade do 27B"
  fi
fi

# (4g) Os guardas de laço dependem do FORMATO de texto do OpenCode — o truncamento
# (`Full output saved to: .../tool_<id>`) e as mensagens de resumo. Em 2026-09-21 um `<id>` novo
# por chamada bastou para o `guarda-laco` deixar passar 46 repetições calado. O teste prende
# esse formato. `HOME` temporário porque o Bun resolve o diretório de log na subida e os
# plugins gravariam nos logs reais. Sem `bun` é ERRO, não pulo: guarda que some calada é o
# defeito que este bloco existe para pegar.
if [ -r "$REPO/tests/guardas.test.ts" ]; then
  bun_bin=$(command -v bun || true)
  [ -z "$bun_bin" ] && [ -x "$HOME/.bun/bin/bun" ] && bun_bin="$HOME/.bun/bin/bun"
  if [ -z "$bun_bin" ]; then
    erro "guardas: \`bun\` não encontrado — tests/guardas.test.ts não rodou"
  else
    home_teste=$(mktemp -d /tmp/guardas-test-XXXX)
    saida_guardas=$(cd "$REPO" && HOME="$home_teste" "$bun_bin" test tests/guardas.test.ts 2>&1) \
      && status_guardas=0 || status_guardas=$?
    rm -rf "$home_teste"
    if [ "$status_guardas" -ne 0 ]; then
      erro "guardas: tests/guardas.test.ts saiu $status_guardas — saída: $(printf '%s' "$saida_guardas" | tr '\n' ' ' | cut -c1-500)"
    else
      ok "guardas de laço passam no teste de regressão (tests/guardas.test.ts)"
    fi
  fi
fi

if [ -r "$REPO/tests/pr-da-branch.test.ts" ]; then
  bun_bin=${bun_bin:-$(command -v bun || true)}
  [ -z "$bun_bin" ] && [ -x "$HOME/.bun/bin/bun" ] && bun_bin="$HOME/.bun/bin/bun"
  if [ -z "$bun_bin" ]; then
    erro "plugins v2: \`bun\` não encontrado — regressões não rodaram"
  else
    saida_plugins_v2=$(cd "$REPO" && "$bun_bin" test \
      tests/pr-da-branch.test.ts 2>&1) \
      && status_plugins_v2=0 || status_plugins_v2=$?
    if [ "$status_plugins_v2" -ne 0 ]; then
      erro "plugins v2: testes saíram $status_plugins_v2 — saída: $(printf '%s' "$saida_plugins_v2" | tr '\n' ' ' | cut -c1-500)"
    else
      ok "plugins v2 passam nos testes de carregamento e comportamento"
    fi
  fi
fi

# (4b) todo plugin LOCAL declarado existe no disco. A checagem de cima compila o que está
# em `plugin/`, que o OpenCode carrega sozinho — mas o array `plugin` também aceita
# `file://` apontando para fora dali, e essa entrada não passava por nenhuma checagem:
# `opencode debug config` imprime o caminho sem abrir o arquivo. Se um plugin declarado for
# movido ou renomeado, o OpenCode falha na SUBIDA e nada avisa antes.
# É a falha que um commit anterior descreve — config apontando para caminho que o versionamento não
# conhece. Entrada de npm não é conferida aqui: quem resolve aquilo é o registro, não o disco.
if [ -n "${CONFIG_PLUGINS_DO_REPO:-}" ]; then
  antes_plugins=$falhas
  while read -r caminho; do
    [ -z "$caminho" ] && continue
    [ -e "$caminho" ] || erro "plugin declarado não existe no disco: $caminho"
  done <<< "$(printf '%s' "$CONFIG_PLUGINS_DO_REPO" | REPO="$REPO" python3 -c '
import sys, json, os
from urllib.parse import urlparse, unquote
for entrada in json.load(sys.stdin):
    if isinstance(entrada, str) and entrada.startswith("file://"):
        print(unquote(urlparse(entrada).path))
    elif isinstance(entrada, str) and entrada.startswith("./"):
        print(os.path.join(os.environ["REPO"], entrada[2:]))
')"
  [ "$falhas" -eq "$antes_plugins" ] && ok "plugins locais declarados existem"
fi

# O `cli.json` é uma fonte separada da configuração de servidor. Foi assim que a migração
# v2 moveu `pr-da-branch.tsx` para `archive/`, deixou o caminho antigo apenas no `tui.json`
# legado e passou com todas as guardas: nenhuma delas abria os caminhos locais do TUI.
if [ -r "$REPO/cli.json" ]; then
  antes_plugins_tui=$falhas
  while read -r caminho; do
    [ -z "$caminho" ] && continue
    [ -e "$caminho" ] || erro "plugin declarado no cli.json não existe no disco: $caminho"
  done <<< "$(REPO="$REPO" python3 - "$REPO/cli.json" <<'PYTUI_LOCAL'
import json, os, sys
from urllib.parse import urlparse, unquote
for entrada in json.load(open(sys.argv[1], encoding="utf-8")).get("plugins", []):
    if isinstance(entrada, str) and entrada.startswith("file://"):
        print(unquote(urlparse(entrada).path))
    elif isinstance(entrada, str) and entrada.startswith("./"):
        print(os.path.join(os.environ["REPO"], entrada[2:]))
PYTUI_LOCAL
)"
  [ "$falhas" -eq "$antes_plugins_tui" ] && ok "plugins locais declarados no cli.json existem"
fi

# (4e) NENHUM `.ts` RODA POR ACIDENTE — 2026-09-17. O sentido inverso da (4b). O OpenCode carrega
# sozinho TODO `.ts` de `plugin/` (`lib/aviso.ts`), então tirar um plugin da lista `plugin` do
# `opencode.jsonc` NÃO o desliga. Foi assim que o `tamanho-resumo.ts`, reprovado e "desligado" em
# 2026-09-11 (a própria bateria dele mediu saída 2,4x maior), rodou em toda compactação até 17/09
# sem ninguém saber — e contaminou a comparação bancada x produção da investigação da catraca.
#
# Todo `.ts` em `plugin/` tem de estar declarado no array `plugin` OU na lista de carga
# automática INTENCIONAL (em `bin/plugins-fora-da-lista.py`), cada um com o motivo. Plugin desligado mora em `plugin-desligado/`.
#
# `plugins/` (NO PLURAL) TAMBÉM CARREGA SOZINHA, medido no mesmo dia: o `plugins/cbm-augment.ts` roda
# sem estar no array `plugin` — a config resolvida o lista. Por isso a checagem cobre o nível de cima das DUAS pastas.
#
# QUAIS ARQUIVOS CARREGAM, MEDIDO com sondas no-op e `opencode debug config` em 17/09:
#   plugin/x.js ............ CARREGA   (a primeira versão desta guarda só olhava `.ts` aqui)
#   plugins/x.js ........... CARREGA
#   plugins/sub/x.ts ....... NÃO carrega — subpasta fica fora da checagem por isso
# Não medido: `.mjs`, `.cjs`, `.tsx`. Se aparecer um desses no nível de cima, sonde antes de confiar.
# A REGRA MORA EM `bin/plugins-fora-da-lista.py` desde 2026-10-01, junto com a lista de carga
# automática intencional e o motivo de cada um. O mesmo script roda de hora em hora pelo
# `avisa-plugin-quebrado.sh`, porque o `codebase-memory-mcp install`/`update` regrava o
# `plugins/cbm-augment.ts` (ver 5i) e o OpenCode o carrega antes de qualquer commit.
if [ -n "${CONFIG_PLUGINS_DO_REPO:-}" ]; then
  antes_pasta=$falhas
  # Captura antes de iterar: com `<<< $(...)` direto, um erro do script (jsonc que não parseia)
  # viraria saída vazia, e a checagem passaria calada.
  if ! fora_da_lista=$(python3 "$REPO/bin/plugins-fora-da-lista.py" "$REPO" 2>&1); then
    erro "bin/plugins-fora-da-lista.py falhou: $(printf '%s' "$fora_da_lista" | tail -1)"
    fora_da_lista=""
  fi
  while read -r rel; do
    [ -z "$rel" ] && continue
    erro "$rel roda (o OpenCode carrega sozinho o nível de cima de plugin/ e plugins/) mas não está declarado no opencode.jsonc nem na lista de carga automática intencional (bin/plugins-fora-da-lista.py). Se é para rodar, declare; se é para estar desligado, mova para plugin-desligado/."
  done <<< "$fora_da_lista"
  [ "$falhas" -eq "$antes_pasta" ] && ok "plugins: todo arquivo de plugin/ e plugins/ está declarado ou na carga automática intencional"
fi

# (4c) todo plugin de NPM declarado traz versão explícita. A regra já foi paga uma vez: um
# plugin em `@latest` quebrou por atualização automática e teve de ser removido, levando
# junto os agentes dele (a versão antiga de `opencode.jsonc`, linhas 40-46). O comentário que
# registrava isso morreu na compressão de 2026-09-02, e nesse meio-tempo dois dos três
# continuaram flutuando — inclusive o `opencode-claude-auth`, que carrega o OAuth e cuja
# quebra não degrada a sessão, impede o login. Regra que só existe em prosa não sobrevive.
if [ -n "${CONFIG_PLUGINS_DO_REPO:-}" ]; then
  antes_pin=$falhas
  while read -r spec; do
    [ -z "$spec" ] && continue
    erro "plugin de npm sem versão fixa: \`$spec\` — pine (\`nome@1.2.3\`); \`@latest\` já custou um plugin inteiro"
  done <<< "$(printf '%s' "$CONFIG_PLUGINS_DO_REPO" | python3 -c '
import sys, json, re
for e in json.load(sys.stdin):
    if not isinstance(e, str) or e.startswith(("./", "/", "file://")):
        continue
    # tira o escopo (`@slkiser/...`) antes de procurar o `@` da versão
    resto = e[1:] if e.startswith("@") else e
    versao = resto.split("@", 1)[1] if "@" in resto else ""
    if not re.match(r"^[0-9]+\.", versao):
        print(e)
')"
  # O `cli.json` TAMBÉM pode declarar plugin de TUI. Na v2, pacote que já expõe servidor e
  # TUI fica apenas no `opencode.jsonc`; repetir aqui carregaria duas vezes.
  # ficou fora desta checagem porque não passa pelo `debug config`, e por isso o
  # `@slkiser/opencode-quota` flutuava ali enquanto o `opencode.jsonc` o pinava: uma versão nova
  # na cópia sem sufixo apagaria o patch de perfil só no lado que o operador vê.
  if [ -r "$REPO/cli.json" ]; then
    while read -r spec; do
      [ -z "$spec" ] && continue
      erro "plugin de npm sem versão fixa no cli.json: \`$spec\` — pine (\`nome@1.2.3\`)"
    done <<< "$(python3 - "$REPO/cli.json" <<'PYTUI'
import json, re, sys
for e in json.load(open(sys.argv[1], encoding="utf-8")).get("plugins", []):
    if not isinstance(e, str) or e.startswith(("./", "/", "file://")):
        continue
    resto = e[1:] if e.startswith("@") else e
    versao = resto.split("@", 1)[1] if "@" in resto else ""
    if not re.match(r"^[0-9]+\.", versao):
        print(e)
PYTUI
)"
  fi
  [ "$falhas" -eq "$antes_pin" ] && ok "plugins de npm estão pinados (opencode.jsonc e cli.json)"
fi

# (5) o que o WRAPPER injeta (2026-09-02). Dois literais moram no `bin/opencode` e nenhuma
# das checagens de cima os alcança, porque nenhum dos dois está no `opencode.jsonc`.
#
# (5a) O MODELO DO ALIAS, em `--model`. É a mesma classe de falha de um commit anterior — literal
# de modelo que deixa de resolver —, com raio maior: lá morria a compactação, aqui morre o
# LANÇAMENTO de todo `opencode --work`. Hoje o literal escapa por coincidência, porque a
# mesma string está em `agent.plan.model` e a checagem de slots pega por lá; no dia em que o
# `plan` mudar de modelo, ninguém confere mais este.
#
# (5b) O slot de compactação. O `agent.compaction.model`
# saiu do `opencode.jsonc` para o `bin/opencode` no dia em que a compactação passou a SEGUIR
# o modelo da sessão (campo ausente => modelo da sessão, lido no binário 1.18.26). O efeito
# colateral foi que a checagem de cima parou de ter o que ler e CALOU — não reprovou, sumiu
# da saída —, e a regressão que ela pega três vezes voltou a ser invisível. Aqui o literal é
# lido do próprio wrapper e medido contra o mesmo piso.
# Literal ausente NÃO é erro: sem slot, a compactação usa o modelo da sessão, e não existe o
# modelo pequeno escondido que este bloco procura.
wrapper="$REPO/bin/opencode"
if [ -r "$wrapper" ] && [ -n "${MODELOS_DO_REPO:-}" ]; then
  modelo_alias=$(grep -oP '^_MODELO_DO_ALIAS="\K[^"]+' "$wrapper" || true)
  if [ -n "$modelo_alias" ]; then
    if [ "$modelo_alias" = "claude-agent/opus" ]; then
      ok "wrapper: aliases Claude iniciam no Opus 5.6"
    else
      erro "wrapper: aliases Claude deveriam iniciar em \`claude-agent/opus\`, mas usam \`$modelo_alias\`"
    fi
    if printf '%s\n' "$MODELOS_DO_REPO" | grep -qxF "$modelo_alias"; then
      ok "wrapper: o modelo do alias existe ($modelo_alias)"
    else
      erro "wrapper: bin/opencode: _MODELO_DO_ALIAS = \`$modelo_alias\` não existe em \`opencode models\` — todo \`opencode --work\` morre no lançamento"
    fi
  elif grep -q '_MODELO_DO_ALIAS' "$wrapper"; then
    erro "wrapper: bin/opencode usa \`_MODELO_DO_ALIAS\` mas não achei a atribuição \`^_MODELO_DO_ALIAS=\"...\"\` (o formato mudou?)"
  fi

  if python3 - "$wrapper" <<'PY'
import json
import subprocess
import sys

texto = open(sys.argv[1], encoding="utf-8").read()
marcador = "raw, model, agent = sys.argv[1:]"
posicao = texto.find(marcador)
inicio = texto.rfind("OPENCODE_CONFIG_CONTENT=$(python3 -c '\n", 0, posicao)
fim = texto.find("\n' \"${OPENCODE_CONFIG_CONTENT:-}\"", posicao)
if posicao < 0 or inicio < 0 or fim < 0:
    raise SystemExit(1)
script = texto[inicio + len("OPENCODE_CONFIG_CONTENT=$(python3 -c '\n") : fim]
processo = subprocess.run(
    [sys.executable, "-c", script, "{}", "openai/gpt-6.2-sol#medium", ""],
    check=True,
    capture_output=True,
    text=True,
)
cfg = json.loads(processo.stdout)
build = cfg.get("agent", {}).get("build", {})
raise SystemExit(
    0
    if cfg.get("model") == "openai/gpt-6.2-sol"
    and build.get("model") == "openai/gpt-6.2-sol"
    and build.get("variant") == "medium"
    else 1
)
PY
  then
    ok "wrapper: TUI v2 separa model e variant de provider/model#variant"
  else
    erro "wrapper: TUI v2 deve traduzir openai/gpt-6.2-sol#medium para model Sol e variant medium"
  fi

  if python3 - "$wrapper" <<'PY'
import json
import subprocess
import sys

texto = open(sys.argv[1], encoding="utf-8").read()
marcador = "raw, model, agent = sys.argv[1:]"
posicao = texto.find(marcador)
inicio = texto.rfind("OPENCODE_CONFIG_CONTENT=$(python3 -c '\n", 0, posicao)
fim = texto.find("\n' \"${OPENCODE_CONFIG_CONTENT:-}\"", posicao)
if posicao < 0 or inicio < 0 or fim < 0:
    raise SystemExit(1)
script = texto[inicio + len("OPENCODE_CONFIG_CONTENT=$(python3 -c '\n") : fim]

def traduz(modelo, agente):
    saida = subprocess.run([sys.executable, "-c", script, "{}", modelo, agente],
                           check=True, capture_output=True, text=True).stdout
    return json.loads(saida)

vias = {
    "dotnet": (".NET 10 / C# 14", ("csharp14",)),
    "python": ("Python 3.12+", ("python312", "python314")),
    "typescript": ("TypeScript 5.7 a 5.9", ()),
}
premissas_do_qwen = ("llama-server", "MEDIDO em você", "FOI medido", "seu teto", "medido que você", "termina no C# 12")
for agente, (alvo, comandos) in vias.items():
    for modelo in ("claude-agent/opus", "openai/gpt-6.2-sol#medium"):
        cfg = traduz(modelo, agente)
        prompt = cfg["agent"][agente].get("prompt", "")
        if alvo not in prompt or any(p in prompt for p in premissas_do_qwen):
            print(agente, modelo, "prompt"); raise SystemExit(1)
        for comando in comandos:
            template = cfg.get("command", {}).get(comando, {}).get("template", "")
            if not template or any(p in template for p in premissas_do_qwen):
                print(agente, modelo, comando); raise SystemExit(1)
    for modelo_local in ("llamacpp/qwen3.8-27b", "llamacpp/qwen3.8-27b#exec", "compactor/qwen35-9b-q4km"):
        local = traduz(modelo_local, agente)
        if "prompt" in local["agent"][agente] or "command" in local:
            print(agente, modelo_local); raise SystemExit(1)
PY
  then
    ok "wrapper: dotnet/python/typescript em Opus/Sol recebem prompt e comandos pagos; no Qwen local, os originais"
  else
    erro "wrapper: dotnet/python/typescript em modelo pago devem receber prompts/*-pago.md, e o local não"
  fi

  # overlay `{}` da via dotnet local virava `{"mcp":{…},}` e o TUI v2 saía com exit 2 (2026-10-20)
  home_e2e=$(mktemp -d /tmp/wrapper-e2e-XXXX)
  mkdir -p "$home_e2e/.bun/bin"
  ln -s "$HOME/.config" "$home_e2e/.config"
  ln -s "$HOME/.local" "$home_e2e/.local"
  cat > "$home_e2e/.bun/bin/opencode" <<'SH'
#!/bin/bash
[ "$1" = --version ] && { echo "opencode v2.0.0"; exit 0; }
printf '%s' "$OPENCODE_CONFIG_CONTENT" > "$HOME/cfg.json"
SH
  chmod +x "$home_e2e/.bun/bin/opencode"
  # Uma sessão paga exporta OPENCODE_CONFIG_CONTENT para os filhos. Este bloco testa o lançamento
  # LOCAL, portanto precisa remover o overlay herdado; do contrário valida o prompt pago e acusa
  # falsamente que a via dotnet local contém `prompt`.
  if (cd "$home_e2e" && env -u OPENCODE_CONFIG_CONTENT HOME="$home_e2e" XDG_STATE_HOME="$home_e2e/state" bash "$wrapper" --standalone --agent dotnet >/dev/null 2>&1) \
    && python3 -c '
import json, sys
c = json.load(open(sys.argv[1]))
ok = c.get("default_agent") == "dotnet" and c["mcp"]["context7"].get("type") and c["mcp"]["context7"]["enabled"] is False and "prompt" not in c.get("agent", {}).get("dotnet", {})
sys.exit(0 if ok else 1)
' "$home_e2e/cfg.json" 2>/dev/null; then
    ok "wrapper: \`opencode --agent dotnet\` local sobe com overlay JSON válido"
  else
    erro "wrapper: \`opencode --agent dotnet\` local não sobe — overlay inválido ou exit != 0"
  fi
  # v2 descarta entrada `mcp` sem `type`: confere o overlay emitido, não o texto do wrapper (2026-10-20)
  for _via in python typescript plan; do
    rm -f "$home_e2e/cfg.json"
    if (cd "$home_e2e" && env -u OPENCODE_CONFIG_CONTENT HOME="$home_e2e" XDG_STATE_HOME="$home_e2e/state" bash "$wrapper" --standalone --agent "$_via" >/dev/null 2>&1) \
      && python3 -c '
import json, sys
m = json.load(open(sys.argv[1]))["mcp"]
c7, ms = m["context7"], m.get("mslearn", {})
ok = c7.get("type") and c7["enabled"] is True
if sys.argv[2] != "plan":
    ok = ok and ms.get("type") and ms["enabled"] is False
sys.exit(0 if ok else 1)
' "$home_e2e/cfg.json" "$_via" 2>/dev/null; then
      ok "wrapper: \`opencode --agent $_via\` liga context7 (e desliga mslearn, fora do plan) com entrada MCP inteira"
    else
      erro "wrapper: \`opencode --agent $_via\` deve ligar context7 (e desligar mslearn, fora do plan) com entrada MCP inteira (sem \`type\` o v2 descarta)"
    fi
  done
  unset _via
  rm -rf "$home_e2e"
  # literal `_CFG_*` com `mcp` repete a entrada do global/compartilhado menos `enabled` — v2 descarta a sem `type`
  if _mcp_div="$(python3 - "$REPO/checar-compactacao.py" "$wrapper" "$REPO/opencode.jsonc" ${OPENCODE_CONFIG_COMPARTILHADA:+"$OPENCODE_CONFIG_COMPARTILHADA"} <<'PY'
import importlib.util, json, re, sys
spec = importlib.util.spec_from_file_location("checar_compactacao", sys.argv[1])
checar = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checar)
alvo = open(sys.argv[2], encoding="utf-8").read()
mcp_global = {}
for caminho in sys.argv[3:]:
    mcp_global.update(json.loads(checar.strip_jsonc(open(caminho, encoding="utf-8").read())).get("mcp") or {})
sem_enabled = lambda e: {k: v for k, v in e.items() if k != "enabled"}
for literal, bruto in re.findall(r"^(_CFG_[A-Z0-9_]+)='(\{.*?\})'$", alvo, re.M):
    try:
        mcp = json.loads(bruto).get("mcp") or {}
    except ValueError:
        continue
    for nome, entrada in mcp.items():
        if "type" not in entrada or sem_enabled(entrada) != sem_enabled(mcp_global.get(nome) or {}):
            print(f"{literal}:{nome}")
PY
)"; then
    if [ -n "$_mcp_div" ]; then
      for _lit in $_mcp_div; do
        erro "wrapper: \`$_lit\` no bin/opencode difere da entrada MCP do opencode.jsonc (fora o \`enabled\`) — sem \`type\` o v2 descarta"
      done
    else
      ok "wrapper: entradas MCP dos literais \`_CFG_*\` batem com o opencode.jsonc"
    fi
  else
    erro "wrapper: a conferência das entradas MCP dos literais \`_CFG_*\` quebrou ao rodar — nada foi conferido"
  fi
  unset _mcp_div _lit
  # A TRINCA DO `--gpt` (2026-09-17): o build vem de `_MODELO_DO_ALIAS_GPT` e o plan/slot de
  # `model` dentro dos fragmentos `_CFG_*`. Modelo renomeado pelo provider quebraria o
  # `--gpt` no lançamento com o commit passando verde; por isso todo `model` de agente nos
  # fragmentos é conferido aqui, não só o do slot de compactação (que o (5b) mede).
  # OS FRAGMENTOS `_CFG_*` (2026-09-30) substituíram os 16 literais de OPENCODE_CONFIG_CONTENT.
  # Os blocos abaixo leem só eles; se o padrão mudar e nenhum casar, tudo passaria sem conferir
  # — foi o que aconteceu no meio desta troca, com a guarda verde e as checagens de slot mudas.
  if ! grep -qE "^_CFG_[A-Z0-9_]+='\{" "$wrapper"; then
    erro "wrapper: nenhum fragmento \`_CFG_*='{...}'\` no bin/opencode — as checagens de modelo, template e slot não teriam o que ler (o formato mudou?)"
  fi
  modelo_gpt=$(grep -oP '^_MODELO_DO_ALIAS_GPT="\K[^"]+' "$wrapper" || true)
  while read -r modelo_lit; do
    [ -z "$modelo_lit" ] && continue
    # `provider/model#variant` é forma válida do `--model`, e o `bin/opencode` separa o sufixo
    # antes de chamar o binário. O `opencode models` só lista o modelo base e não diz quais
    # variantes existem, então a variante em si fica sem conferir aqui.
    if [[ "$modelo_lit" != *"#" ]] && printf '%s\n' "$MODELOS_DO_REPO" | grep -qxF "${modelo_lit%%#*}"; then
      ok "wrapper: modelo injetado existe ($modelo_lit)"
    else
      erro "wrapper: bin/opencode injeta \`$modelo_lit\`, que não existe em \`opencode models\` — o lançamento que o usa morre"
    fi
  done <<< "$( { [ -n "$modelo_gpt" ] && printf '%s\n' "$modelo_gpt"; python3 - "$wrapper" <<'PY'
import json, re, sys
alvo = open(sys.argv[1], encoding="utf-8").read()
for bruto in re.findall(r"^_CFG_[A-Z0-9_]+='(\{.*?\})'$", alvo, re.M):
    try:
        agentes = json.loads(bruto).get("agent") or {}
    except ValueError:
        continue
    for cfg in agentes.values():
        if isinstance(cfg, dict) and cfg.get("model"):
            print(cfg["model"])
PY
} | sort -u )"
fi

# O `/escalar` DO `--gpt` REPETE O TEMPLATE (2026-09-17). Cada camada da config é validada
# sozinha e `command.*.template` é obrigatório, então o literal que leva o `/escalar` para a
# Sol tem de carregar o texto inteiro. Cópia é segundo lugar para manter em sincronia: aqui
# ela é conferida contra o template do config resolvido, e divergência reprova.
if [ -r "$wrapper" ] && [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  _divergencia_cmd="$(RESOLVIDA="$RESOLVIDA_DO_REPO" python3 - "$wrapper" <<'PY'
import json, os, re, sys
alvo = open(sys.argv[1], encoding="utf-8").read()
comandos = json.loads(os.environ["RESOLVIDA"]).get("command") or {}
for bruto in re.findall(r"^_CFG_[A-Z0-9_]+='(\{.*?\})'$", alvo, re.M):
    try:
        injetados = json.loads(bruto).get("command") or {}
    except ValueError:
        continue
    for nome, cfg in injetados.items():
        if (cfg or {}).get("template") != (comandos.get(nome) or {}).get("template"):
            print(nome)
PY
)"
  if [ -n "$_divergencia_cmd" ]; then
    for _cmd in $(printf '%s\n' "$_divergencia_cmd" | sort -u); do
      erro "wrapper: o template de \`/$_cmd\` num literal do bin/opencode difere do opencode.jsonc — copie o novo texto para o \`_CFG_GPT\` do bin/opencode"
    done
  else
    ok "wrapper: templates de command injetados batem com o opencode.jsonc"
  fi
fi

if [ -r "$wrapper" ] && [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  while read -r slot; do
    [ -z "$slot" ] && continue
    conferir_janela_compactacao "wrapper" "bin/opencode: agent.compaction.model" "$slot" "$RESOLVIDA_DO_REPO"
  done <<< "$(python3 - "$wrapper" <<'PY'
import json, re, sys
# Só os literais que o script ATRIBUI à variável — assim um exemplo em comentário não conta.
alvo = open(sys.argv[1], encoding="utf-8").read()
for bruto in re.findall(r"^_CFG_[A-Z0-9_]+='(\{.*?\})'$", alvo, re.M):
    try:
        modelo = ((json.loads(bruto).get("agent", {}).get("compaction") or {}).get("model"))
    except ValueError:
        print("conferir-config: AVISO — bin/opencode: literal de "
              "OPENCODE_CONFIG_CONTENT não é JSON válido: %s" % bruto, file=sys.stderr)
        continue
    if modelo:
        print(modelo)
PY
)"
fi

# (5e) O PATCH DE PERFIL DO `opencode-quota` AINDA ESTÁ NO PACOTE — 2026-09-16 ========
# O plugin de cota lia a credencial do `~/.local/share/opencode/auth.json`, que é GLOBAL e
# reescrito a cada 5 min pelo perfil de cada processo — então a barra de uma sessão mostrava a
# cota da conta da outra. O caminho do Claude Code, que seria o certo, era fixo em
# `~/.claude/.credentials.json` e ignorava `CLAUDE_CONFIG_DIR`. O conserto é um patch local
# (`bin/patch-quota-perfil.py`), e o A/B que o justifica, medido no mesmo minuto e no mesmo
# perfil (`~/.claude-personal`):
#     SEM patch .. {"success":false, ... "Anthropic API error 429" ...}   (leu a conta de work)
#     COM patch .. {"success":true,"five_hour":{"percentRemaining":28},"seven_day":{...94}}
#
# ESTA CHECAGEM EXISTE PORQUE O PATCH MORA EM `node_modules` DENTRO DO CACHE: reinstalar ou
# bumpar o pacote o apaga SEM DIZER NADA, e o sintoma de volta é o silencioso de sempre — um
# número plausível, da conta errada. O `--conferir` sai != 0 quando falta, e a mensagem já
# traz o comando de reaplicar. Mesma disciplina do bloco do `claude-auth` logo acima: quando
# a correção vive dentro de pacote de terceiro, a guarda é o que a mantém viva.
# 2026-10-14: v5 lê o login global do `opencode.db`; patches (H)/(I) — guarda tinha saído na migração v2.
_patch_quota="$REPO/bin/patch-quota-perfil.py"
if [ -r "$_patch_quota" ]; then
  if _saida_patch=$(python3 "$_patch_quota" --conferir 2>&1); then
    ok "plugin: o opencode-quota mede a cota da conta do perfil (CLAUDE_CONFIG_DIR) em todas as cópias v4/v5/v6"
  else
    erro "plugin: algum patch do opencode-quota SUMIU (pacote reinstalado?) — a barra volta a mostrar a conta do login global do \`opencode.db\`, não a do perfil. Reaplique: python3 $_patch_quota"
    printf '%s\n' "$_saida_patch" | sed 's/^/    /' >&2
  fi
fi

# (5f) COTA 6.x: TUI SEM PATCH; SIDEBAR LIGADA E MCP/QUOTA RECOLHIDOS — 2026-11-21 =====
# A 6.x põe a linha de status no espaço livre do rodapé (TUI renderizado em 150 e 90 colunas), então o
# patch de `prompt.footer` da 5.0.2 caiu. O recolhimento vem do wrapper, não do `dist/`.
antes_quota_posicao=$falhas
quota_spec=$(printf '%s' "${CONFIG_PLUGINS_DO_REPO:-[]}" | python3 -c '
import sys, json
print(next((e for e in json.load(sys.stdin) if isinstance(e, str) and e.startswith("@slkiser/opencode-quota@")), ""))')
if compgen -G "$HOME/.cache/opencode/npm/${quota_spec:-@slkiser/opencode-quota@sem-pin}/*/node_modules/@slkiser/opencode-quota/dist/tui/index.js" >/dev/null; then
  python3 - "$REPO/opencode-quota/settings.jsonc" <<'PY' || erro "opencode-quota 6.x: \`sidebar.show\` deve ficar true em opencode-quota/settings.jsonc"
import json, re, sys
texto = open(sys.argv[1], encoding="utf-8").read()
cfg = json.loads("\n".join(l for l in texto.splitlines() if not re.match(r"^\s*//", l)))
sys.exit(0 if cfg.get("sidebar", {}).get("show", True) is True else 1)
PY
  for estado in plugin.opencode.sidebar.mcp.view.json plugin.slkiser.opencode-quota.sidebar.json; do
    grep -qF "\"\$_estado_tui/$estado\"" "$wrapper" || \
      erro "wrapper: \`$estado\` não está sendo recolhido no início de cada sessão"
  done
  grep -qF 'criarLog("pr-da-branch")' "$REPO/plugins/pr-da-branch/tui.tsx" && \
    ! grep -qF 'console.' "$REPO/plugins/pr-da-branch/tui.tsx" || \
    erro "pr-da-branch: diagnóstico deve usar lib/aviso.ts, nunca console.*"
  [ "$falhas" -gt "$antes_quota_posicao" ] || ok "quota 6.x: sidebar ligada; seções MCP/Quota recolhidas pelo wrapper"
else
  echo "conferir-config: AVISO — pacote ${quota_spec:-opencode-quota} ainda não foi instalado no cache; TUI da cota não conferida" >&2
fi

# (5i) O REGISTRO DUPLICADO DO `codebase-memory-mcp` VOLTOU? — 2026-09-16 ===========
# Ele volta, e agora se sabe por quê: quem escreve não é "o update do OpenCode", é o PRÓPRIO
# binário. `codebase-memory-mcp install` (e o `update`, que o chama) detecta os clientes
# instalados e grava em cada um; o `--dry-run` de hoje, com `--clients=opencode`, lista
# textualmente `mcp: ~/.config/opencode/opencode.jsonc` junto com AGENTS.md, as três
# `agents/codebase-memory*.md`, a skill e o `plugins/cbm-augment.ts`. Ele subiu de 0.10.8 para
# 0.11.0 em 2026-09-16 01:47 e reescreveu a entrada no mesmo movimento — a quinta vez.
#
# NÃO ADIANTA `uninstall`: ele é GLOBAL. O dry-run mostra que removeria também a entrada, os
# hooks, a skill e os três agentes do Claude Code e do Codex CLI, que são registros que esta
# máquina QUER. Não existe opt-out por cliente que persista entre execuções (`--clients` e
# `--skip-config` valem só para a rodada).
#
# A POSTURA AGORA É AUSÊNCIA REAL: nem o arquivo nem a configuração resolvida podem conter
# a entrada longa. O filtro `"codebase-memory-mcp*": false` segue como defesa caso uma sessão
# use configuração externa, mas não substitui a remoção. O registro válido é somente `cbm`.
#
# A entrada longa deve estar ausente tanto do arquivo quanto da configuração resolvida.
# O instalador do cbm pode recriá-la; nesse caso a checagem reprova até ela ser removida.
if grep -qE '^[[:space:]]*"codebase-memory-mcp"[[:space:]]*:' "$REPO/opencode.jsonc" 2>/dev/null; then
  erro "mcp: \`codebase-memory-mcp\` voltou ao opencode.jsonc; remova a entrada e mantenha apenas \`cbm\`"
elif [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  if RESOLVIDA="$RESOLVIDA_DO_REPO" python3 -c '
import json, os, sys
mcp = (json.loads(os.environ["RESOLVIDA"]).get("mcp") or {})
sys.exit(1 if "codebase-memory-mcp" in mcp else 0)
' 2>/dev/null; then
    ok "mcp: só o registro curto (\`cbm\`); \`codebase-memory-mcp\` está ausente da config resolvida"
  else
    erro "mcp: \`codebase-memory-mcp\` está presente na config resolvida; mantenha apenas \`cbm\`"
  fi
fi

# (5l) AS TOOLS DOS SUBAGENTES DO CBM NO WRAPPER AINDA ESPELHAM O MARKDOWN? — 2026-09-16 ====
# O `bin/opencode` libera `cbm_*` para `codebase-memory`, `-auditor` e `-scout` repetindo, tool
# por tool, a lista de `allow` que o markdown de cada um pede com o nome do registro duplicado
# (`codebase-memory-mcp_*`). Os `.md` são escritos pelo `install`/`update` do binário; se um
# update acrescentar, tirar ou renomear tool, o wrapper fica velho SEM erro nenhum — o subagente
# perde a tool nova (ou ganha uma que o markdown não pede) e ninguém liga uma coisa na outra. É a
# mesma classe da (5f): lista espelhando outra fonte, conferida nos dois sentidos.
_wrapper_cbm="$REPO/bin/opencode"
if [ -r "$_wrapper_cbm" ]; then
  _saida_5l=$(python3 - "$REPO" <<'PY5L'
import re, sys
from pathlib import Path
repo = Path(sys.argv[1])
w = (repo / "bin/opencode").read_text(encoding="utf-8")
listas = {}
for var in ("_CBM_COMPLETO", "_CBM_SCOUT"):
    m = re.search(r'^\s*%s="([^"]*)"' % var, w, re.M)
    if not m:
        print(f"ERRO|não achei `{var}=\"...\"` no bin/opencode (o formato mudou?)")
        sys.exit(0)
    listas[var] = set(m.group(1).split())
usa = {"codebase-memory": "_CBM_COMPLETO", "codebase-memory-auditor": "_CBM_COMPLETO",
       "codebase-memory-scout": "_CBM_SCOUT"}
for agente, var in usa.items():
    md = repo / "agents" / f"{agente}.md"
    if not md.exists():
        print(f"ERRO|agents/{agente}.md sumiu, mas o bin/opencode ainda injeta permissão para ele")
        continue
    texto = md.read_text(encoding="utf-8")
    # SÓ O FRONTMATTER, e os DOIS prefixos — 2026-09-27. (a) O prefixo do nome de tool é o do
    # REGISTRO de MCP, e os markdowns oscilam entre os dois: o instalador grava
    # `codebase-memory-mcp_*` (o registro que ele cria), e aqui eles foram reapontados para
    # `cbm_*` (o registro que esta máquina usa). Casar só um nome faz o guarda reprovar de
    # acordo com quem escreveu o arquivo por último, que é ruído, não defeito. (b) Ler o arquivo
    # INTEIRO passou a inflar a conta, porque na mesma data os prompts também ganharam o prefixo
    # — e o do `-scout` cita `cbm_query_graph`, que o frontmatter dele de propósito não libera.
    # O que o wrapper espelha são as chaves de `permission`, então é só isso que se lê.
    frontmatter = texto.split("---")[1] if texto.startswith("---") else texto
    pede = set(re.findall(r'"(?:codebase-memory-mcp|cbm)_([a-z_]+)"\s*:', frontmatter))
    falta, sobra = sorted(pede - listas[var]), sorted(listas[var] - pede)
    if falta or sobra:
        print(f"ERRO|{agente}: o markdown pede {len(pede)} tool(s) e `{var}` no bin/opencode "
              f"tem {len(listas[var])} — faltam no wrapper: {falta or '-'}; sobram: {sobra or '-'}. "
              f"Refaça com `grep -oE '\"(codebase-memory-mcp|cbm)_[a-z_]*\"' agents/{agente}.md`.")
    else:
        print(f"OK|{agente}: {len(pede)} tool(s), wrapper e markdown batem")
PY5L
)
  while IFS='|' read -r _nivel _msg; do
    [ -z "$_nivel" ] && continue
    if [ "$_nivel" = OK ]; then ok "cbm: $_msg"; else erro "cbm: $_msg"; fi
  done <<< "$_saida_5l"
fi

# (5f) AS LISTAS DE AGENTES DO SLOT DE COMPACTAÇÃO (2026-09-03). O `bin/opencode` decide se
# injeta `agent.compaction.model` olhando QUAL agente primário vai subir, porque o slot é um
# valor global e não dá para condicioná-lo ao modelo em runtime. Isso deixa três listas de
# nomes no wrapper (`_AGENTES_DO_LOCAL`, `_AGENTES_DO_ALIAS`, `_AGENTES_DO_PLAN`) espelhando o
# `agent.*.model` do
# `opencode.jsonc` — e lista espelhando config é exatamente o "segundo lugar para manter em
# sincronia" que o próprio wrapper diz evitar.
#
# O ESTRAGO É MUDO, como o do bloco (5b): agente novo apontado para o 27B local e esquecido
# aqui não gera erro nenhum — gera compactação de 4 min de volta (mediana medida do
# `llamacpp/qwen3.8-27b` contra 21,9 s do Haiku), e ninguém liga uma coisa na outra semanas
# depois. A direção oposta é mais barata mas igualmente silenciosa: agente listado que muda
# de modelo passa a mandar compactação para o Haiku sem que ninguém tenha pedido.
#
# POR ISSO A CHECAGEM É NOS DOIS SENTIDOS, e sobre a config RESOLVIDA, não sobre o arquivo:
# todo agente cujo `model` for um dos dois modelos do wrapper tem de estar na lista daquele
# modelo, e todo nome listado tem de ter aquele `model`. Agente sem `model` próprio herda o
# de topo e não entra em lista nenhuma — não é o que o `--agent` daquele nome vai subir.
if [ -r "$wrapper" ] && [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  # O CONFIG VAI POR ENV, NÃO POR PIPE — 2026-09-03. `python3 -` lê o PROGRAMA do stdin, e o
  # heredoc ganha o redirecionamento: o pipe era descartado e `json.load(sys.stdin)` estourava
  # JSONDecodeError em toda execução. Como o traceback ia para o stderr e `divergencia` voltava
  # VAZIA, o `else` abaixo imprimia `ok` — esta checagem passou meses verde sem nunca rodar, que
  # é o mesmo estrago mudo que o comentário acima diz estar guardando. O resto do arquivo usa
  # `python3 -c` justamente por isso; aqui o heredoc fica (o programa tem aspas simples) e o
  # dado entra por variável de ambiente.
  divergencia="$(RESOLVIDA="$RESOLVIDA_DO_REPO" python3 - "$wrapper" <<'PY'
import json, os, pathlib, re, sys

alvo = open(sys.argv[1], encoding="utf-8").read()
config = json.loads(os.environ["RESOLVIDA"])

# Agentes de `agents/*.md` com `mode: primary|all` e `model: …` não surfaceiam em
# `GET /api/config` (medido em 2026-12-29 com `pentest`; os `codebase-memory*` surfaceiam
# porque são `mode: subagent` sem `model`). Como são declarados em disco com model fixo,
# o par daqui lê o frontmatter deles e trata como se estivessem no `agent.` do config.
AGENTES_DIR = pathlib.Path(sys.argv[1]).resolve().parent.parent / "agents"
agents_md = {}
for md in AGENTES_DIR.glob("*.md") if AGENTES_DIR.is_dir() else []:
    texto = md.read_text(encoding="utf-8")
    m = re.search(r'^---\s*\n(.*?)\n---', texto, re.S)
    if not m:
        continue
    fm = m.group(1)
    mdl = re.search(r'^model:\s*(\S+)', fm, re.M)
    if mdl:
        agents_md[md.stem] = mdl.group(1)

def literal(nome):
    achado = re.search(r'^%s="([^"]*)"' % nome, alvo, re.M)
    return achado.group(1) if achado else None

# `_MODELO_DO_ALIAS` é o mesmo literal que o bloco (5a) confere; aqui ele serve de chave.
# O TERCEIRO PAR ENTROU EM 2026-09-11, quando o `_MODELO_DO_ALIAS` passou a divergir do
# modelo do `plan`. Sem o par próprio o
# `_AGENTES_DO_PLAN` ficaria fora da checagem, que é o mesmo buraco mudo que este bloco existe
# para fechar. Lista vazia é resultado legítimo: ela afirma que nenhum agente usa aquele modelo.
pares = [("_AGENTES_DO_LOCAL_THINK", "_MODELO_LOCAL_THINK"),
         ("_AGENTES_DO_LOCAL_EXEC", "_MODELO_LOCAL_EXEC"),
         ("_AGENTES_DO_ALIAS", "_MODELO_DO_ALIAS"),
         ("_AGENTES_DO_PLAN", "_MODELO_DO_PLAN")]
for nome_lista, nome_modelo in pares:
    lista, modelo = literal(nome_lista), literal(nome_modelo)
    if lista is None or modelo is None:
        print("o wrapper não tem mais `%s` e/ou `%s` (o formato mudou?)" % (nome_lista, nome_modelo))
        continue
    listados = set(lista.split())
    doconfig = {n for n, a in (config.get("agent") or {}).items()
                if isinstance(a, dict) and a.get("model") == modelo}
    doconfig |= {n for n, m in agents_md.items() if m == modelo}
    for faltando in sorted(doconfig - listados):
        print("o agente `%s` usa `%s` e não está em %s do bin/opencode — a sessão dele "
              "volta a compactar em si mesma, sem aviso" % (faltando, modelo, nome_lista))
    for sobrando in sorted(listados - doconfig):
        print("`%s` está em %s do bin/opencode mas o agente `%s` não usa `%s` no config "
              "resolvido" % (sobrando, nome_lista, sobrando, modelo))
PY
)"
  if [ -n "$divergencia" ]; then
    while read -r linha; do
      [ -n "$linha" ] && erro "wrapper: $linha"
    done <<< "$divergencia"
  else
    ok "wrapper: as listas de agentes do slot de compactação batem com o config"
  fi
fi

# (5g) O ESPELHO DO DROP-IN DO OLLAMA NÃO DIVERGIU (2026-09-09). O
# `/etc/systemd/system/ollama.service.d/override.conf` guarda ~8 KB de racional MEDIDO — o KV
# em q8_0, o `KEEP_ALIVE=60m` com o reload de 37,9 s que o justifica, a flash attention
# declarada, e agora a medição do `MAX_LOADED_MODELS` — e vive fora de qualquer repositório.
# Sem cópia, esse conhecimento morre com a máquina, e nenhuma edição dele tem histórico.
#
# O ESPELHO SÓ VALE COM ESTA CHECAGEM, e é a mesma lógica dos outros blocos daqui: cópia que
# diverge em silêncio é pior que cópia nenhuma, porque passa a mentir sobre o que roda. Por
# isso é `cmp` byte a byte, e por isso o espelho NÃO leva cabeçalho próprio — qualquer linha
# a mais o faria divergir para sempre.
#
# AVISA em vez de reprovar, de propósito: o arquivo vivo é de root e este script roda sem
# sudo, então quem commita nem sempre pode sincronizar na hora. Derrubar o commit por isso
# trocaria um desvio anotado por um obstáculo.
#   Para atualizar o espelho:  cp /etc/systemd/system/ollama.service.d/override.conf systemd/ollama-override.conf
#   Para aplicar o espelho:    sudo install -m 644 systemd/ollama-override.conf /etc/systemd/system/ollama.service.d/override.conf && sudo systemctl daemon-reload && sudo systemctl restart ollama
# (5k) O BLOCO GERENCIADO DENTRO DO `AGENTS.md` MUDOU? — 2026-09-16 ================
# O `install --dry-run --clients=opencode` lista, junto com o MCP, `instructions:
# ~/.config/opencode/AGENTS.md`. Ou seja: o arquivo que carrega as regras MEDIDAS
# desta casa é escrito por um binário de terceiro, no mesmo movimento silencioso que
# reescreve a entrada de MCP sete vezes. Hoje ele se limita ao bloco entre
# `<!-- codebase-memory-mcp:start -->` e `:end`, mas nada no contrato garante o escopo na
# próxima versão — e uma linha a mais ali entra em TODO system prompt de TODA sessão.
#
# A CHECAGEM É DE HASH, e só do bloco: o resto do AGENTS.md é editado à mão o tempo todo e
# não pode disparar aviso. Quando o instalador mexer no bloco, o hash muda, o commit para, e
# alguém LÊ o diff antes de aceitar. Para aceitar: rode o comando que a mensagem imprime e
# troque o literal abaixo.
_HASH_BLOCO_CBM="0b87b3c6d92f2439"
if [ -r "$REPO/AGENTS.md" ]; then
  _hash_agora=$(python3 - "$REPO/AGENTS.md" <<'PYHASH'
import hashlib, re, sys
s = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"<!-- codebase-memory-mcp:start -->(.*?)<!-- codebase-memory-mcp:end -->", s, re.S)
print(hashlib.sha256(m.group(1).encode()).hexdigest()[:16] if m else "sem-bloco")
PYHASH
)
  if [ "$_hash_agora" = "$_HASH_BLOCO_CBM" ]; then
    ok "AGENTS.md: o bloco gerenciado pelo cbm está como foi revisado ($_HASH_BLOCO_CBM)"
  elif [ "$_hash_agora" = "sem-bloco" ]; then
    echo "conferir-config: AVISO — o bloco \`codebase-memory-mcp\` sumiu do AGENTS.md. Se foi deliberado, apague a checagem (5k); se não, o próximo \`install\` o traz de volta." >&2
  else
    erro "AGENTS.md: o bloco gerenciado pelo cbm MUDOU ($_HASH_BLOCO_CBM -> $_hash_agora) — quem escreveu foi o \`install\`/\`update\` do binário, não você. Leia o diff (\`git diff AGENTS.md\`) e, se aceitar, troque \`_HASH_BLOCO_CBM\` em bin/conferir-config.sh."
  fi
fi

# (5j) O DROP-IN DO DAEMON DO CBM NÃO DIVERGIU — 2026-09-16. A unidade
# `codebase-memory-daemon.service` é `static` e pertence ao instalador, que a reescreve em
# todo `install`/`update`; o drop-in é o que sobrevive. Ele conserta um defeito MEDIDO: o
# `ExecStart` da unidade aponta para o caminho do nvm, morto desde a convergência para
# ~/.local/bin (commit anterior), e o timer dispara de 5 em 5 min — 68 falhas `status=203/EXEC` em
# 6 horas, todas caladas. Espelho versionado porque drop-in fora de repositório morre com a
# máquina, e `cmp` porque cópia que diverge em silêncio é pior que cópia nenhuma.
_vivo_cbm="$HOME/.config/systemd/user/codebase-memory-daemon.service.d/caminho.conf"
_espelho_cbm="$REPO/systemd/codebase-memory-daemon-caminho.conf"
_diretivas() { grep -vE '^[[:space:]]*(#|$)' "$1" | sed "s|%h|$HOME|g"; }
if [ -r "$_espelho_cbm" ]; then
  if [ ! -r "$_vivo_cbm" ]; then
    echo "conferir-config: AVISO — o drop-in do daemon do cbm não está instalado; o timer volta a falhar 203/EXEC de 5 em 5 min. Instale: install -Dm644 $_espelho_cbm $_vivo_cbm && systemctl --user daemon-reload" >&2
  # O espelho usa `%h` e `~` (o repositório é público e não carrega o HOME desta máquina); o
  # drop-in vivo pode ter `%h` (instalado do espelho) ou o caminho absoluto já expandido. Por
  # isso a comparação é das DIRETIVAS, com `%h` expandido dos dois lados e sem os comentários.
  elif cmp -s <(_diretivas "$_vivo_cbm") <(_diretivas "$_espelho_cbm"); then
    ok "systemd: o drop-in do daemon do cbm bate com o espelho"
  else
    echo "conferir-config: AVISO — $_vivo_cbm DIVERGE de systemd/codebase-memory-daemon-caminho.conf. Diff: diff $_espelho_cbm $_vivo_cbm" >&2
  fi
fi

_vivo_ollama=/etc/systemd/system/ollama.service.d/override.conf
_espelho_ollama="$REPO/systemd/ollama-override.conf"
if [ -r "$_vivo_ollama" ] && [ -r "$_espelho_ollama" ]; then
  if cmp -s "$_vivo_ollama" "$_espelho_ollama"; then
    ok "systemd: o espelho do drop-in do ollama bate com o que roda"
  else
    echo "conferir-config: AVISO — systemd/ollama-override.conf DIVERGE de $_vivo_ollama. O que roda é o de /etc; o espelho está desatualizado (ou o de /etc foi editado à mão). Diff: diff $_espelho_ollama $_vivo_ollama" >&2
  fi
elif [ -r "$_espelho_ollama" ]; then
  echo "conferir-config: AVISO — systemd/ollama-override.conf existe mas $_vivo_ollama não é legível aqui; não dá para conferir divergência." >&2
fi

# (6) a resolução DE DENTRO de cada projeto que recebe o config compartilhado
for dir in "${PROJETOS[@]}"; do
  if [ -d "$dir" ]; then
    conferir_resolucao "$dir" "$(basename "$dir")"
  else
    echo "conferir-config: pulado — $dir não existe nesta máquina"
  fi
done

# cópia do $REPO junto do symlink ativo: em worktree, confere o que vai ser commitado
_arquivos_mcp=("$REPO/opencode.jsonc" ${OPENCODE_CONFIG_COMPARTILHADA:+"$OPENCODE_CONFIG_COMPARTILHADA"} ${CONFIGS_MCP_EXTRA[@]+"${CONFIGS_MCP_EXTRA[@]}"})
for dir in "${PROJETOS[@]}"; do _arquivos_mcp+=("$dir/opencode.jsonc"); done
conferir_mcp_dos_arquivos "${_arquivos_mcp[@]}"
unset _arquivos_mcp

# === (6) A SOMA DE TETO DE CADA MODELO LOCAL (2026-09-04) ==============================
# `context` não limita `input` sozinho: o pior turno é o gatilho de compactação MAIS a maior
# saída de ferramenta MAIS a resposta. Como o gatilho é `input - output`, o `output` entra na
# soma e sai do gatilho — ele se CANCELA —, e o que sobra é `input + maior tool_output`. Essa
# álgebra é fácil de errar na cabeça (foi errada uma vez em 04/09, concluindo que subir o
# `output` estouraria o contexto, quando ele não entra na conta), então fica aqui.
#
# O DEGRAU de bytes→tokens é MEDIDO no `POST :8009/tokenize`: 2.870 tokens por 10.000 bytes de
# `git diff`, o conteúdo mais denso que passa por uma tool. É o pior caso, de propósito.
#
# O QUE ISTO PEGA, e por que existe: em 04/09 o `qwen3.8-27b` subiu para `output: 8192` porque
# 2.048 truncava a escrita de um módulo de 400 linhas — e o mesmo defeito ficou vivo por horas
# no `qwen3-coder30-opencode`, que é o modelo do agente `editor`, cuja função É escrever
# arquivo. Ninguém tinha como ver: não havia checagem que relacionasse `output` com o tamanho
# do que o agente precisa emitir. Esta não resolve isso (o teto de saída é escolha), mas
# garante que mexer nele nunca estoure a janela em silêncio.
# Os postos servidos por llama-server (`compactor`, `llamacpp`) são conferidos contra
# `limit.context`. (O ramo do Ollama, que usava `num_ctx/2 + num_keep/2` lido do tag, saiu em
# 2026-09-30 com o provider.)
if [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  saida_teto=$(printf '%s' "$RESOLVIDA_DO_REPO" | python3 -c '
import sys, json, math
d = json.load(sys.stdin)
cap = ((d.get("tool_output") or {}).get("max_bytes")) or 0
pior = math.ceil(cap * 2870 / 10000)
linhas = []
for prov, pd in (d.get("provider") or {}).items():
    for mid, md in (pd.get("models") or {}).items():
        lim = md.get("limit") or {}
        ctx, inp = lim.get("context"), lim.get("input")
        if not ctx or not inp:
            continue
        teto, rotulo = ctx, "context"
        soma = inp + pior
        estado = "FALHOU" if soma >= teto else "ok"
        linhas.append(f"{estado}|{prov}/{mid}|{soma}|{teto}|{teto - soma}|{rotulo}")
print("\n".join(linhas))
')
  while IFS='|' read -r estado slot soma ctx folga rotulo; do
    [ -z "$estado" ] && continue
    if [ "$estado" = "FALHOU" ]; then
      erro "teto: $slot soma $soma (input + pior tool_output) contra $rotulo $ctx — estoura em $((soma - ctx))"
    else
      ok "teto: $slot cabe ($soma de $ctx, $rotulo, folga $folga)"
    fi
  done <<< "$saida_teto"
fi

# (7) O TETO DE 64 KiB DA CONFIG RESOLVIDA (2026-09-04). O `opencode debug config` TRUNCA o
# próprio stdout em UM buffer de pipe (65.536 bytes no Linux) quando stdout é pipe: escreve e
# sai sem esperar o leitor drenar. Apareceu quando o agente `ts-coder` levou a resolução de
# 60.151 para 66.473 bytes; ele saiu em 2026-09-05, e o mesmo truncamento vale para
# `opencode export` — medido em 2026-09-05, UnicodeDecodeError no byte 65535.
#
# ESTA CHECAGEM EXISTE PORQUE O MODO DE FALHA É SILENCIOSO, e é a lição mais cara do dia: com
# a resolução truncada, o `janela_do_slot` explodia, o `except` dele caía no cache
# `models.json`, e este script seguia imprimindo `ok` para TODOS os slots — aprovando sem ter
# lido a config. O único sintoma era um traceback no stderr entre linhas de `ok`. O
# `conferir_resolucao` passou a capturar por arquivo temporário e não trunca mais, mas
# QUALQUER outro consumidor que faça `opencode debug config | ...` continua recebendo 65.536
# bytes sem aviso nenhum.
#
# O piso é 62 KiB, não 64: margem para a próxima adição caber antes de virar emergência. Para
# baixar: enxugue prompt, ou corte tools de MCP (o `cbm` inteiro custa ~6.119 tokens).
TETO_CONFIG_BYTES=$((62 * 1024))
if [ -n "${RESOLVIDA_DO_REPO:-}" ]; then
  # BYTES, NÃO CARACTERES (2026-09-08). Era `${#RESOLVIDA_DO_REPO}`, que em locale UTF-8
  # conta CARACTERES — e o buffer de pipe que este bloco protege é medido em BYTES. Esta
  # config é PT-BR acentuada e cheia de travessão, então a diferença não é teórica: medido
  # nesta data, 64.158 caracteres contra 65.446 bytes, 1.288 de subnotificação. Com o número
  # velho o script anunciava "a 1.379 do teto" quando a folga real era de 90 bytes — ou seja,
  # ele aprovaria a adição que estoura o pipe, que é exatamente a falha silenciosa descrita
  # no cabeçalho deste bloco.
  bytes_config=$(printf '%s' "$RESOLVIDA_DO_REPO" | wc -c)
  if [ "$bytes_config" -ge 65536 ]; then
    # ESCAPE GRANULAR — 2026-09-12. Esta checagem é a ÚNICA do script sem escape próprio, e
    # isso tinha um efeito perverso: como ela aborta o commit inteiro, quem precisasse
    # commitar QUALQUER coisa enquanto a config estivesse estourada só tinha `--no-verify`,
    # que pula as outras 68 checagens junto com esta. Medido em 2026-09-11: 68 ok, 1 falha, e
    # a falha era o orçamento — estourado por três agentes de OUTRA sessão, ainda untracked.
    # Uma guarda sem escape granular treina o time a usar `--no-verify`, que é o oposto do
    # que ela quer. O escape é explícito, fica no histórico do shell e imprime o número, do
    # mesmo jeito que o `CONFERIR_PARCIAL` já fazia para a divergência de índice.
    if [ -n "${CONFERIR_ORCAMENTO:-}" ]; then
      echo "conferir-config: AVISO — orçamento dispensado por CONFERIR_ORCAMENTO=1: config resolvida com $bytes_config bytes, $((bytes_config - 65536)) acima dos 65.536 do buffer de pipe. Quem consumir \`opencode debug config\` por PIPE recebe saída truncada; \`> arquivo\` devolve a config inteira." >&2
    else
    erro "config resolvida com $bytes_config bytes — JÁ passou dos 65.536 do buffer de pipe; quem consome \`opencode debug config\` por pipe está recebendo saída truncada AGORA. Deliberado? repita com CONFERIR_ORCAMENTO=1 git commit ..."
    fi
  elif [ "$bytes_config" -ge "$TETO_CONFIG_BYTES" ]; then
    echo "conferir-config: AVISO — config resolvida com $bytes_config bytes, a $((65536 - bytes_config)) do teto de 65.536 em que o \`debug config\` trunca no pipe" >&2
  else
    ok "teto da config: $bytes_config bytes (folga $((65536 - bytes_config)) até o limite de pipe)"
  fi
fi

# (7b) NENHUM CONSUMIDOR NOSSO LÊ A CONFIG POR PIPE — 2026-09-16 ===================
# O bloco acima mede o TAMANHO; este mede o que o tamanho só machuca através de: um leitor
# que use PIPE. A distinção importa porque a config está estourada desde 2026-09-11 e o
# tamanho sozinho não diz se alguém está sendo mordido — hoje não está, e é isso que esta
# checagem passa a afirmar em vez de supor.
#
# O TRUNCAMENTO FOI REPRODUZIDO DE NOVO HOJE, num repo de trabalho, para o número não
# envelhecer sem aviso:
#     opencode debug config | wc -c ... 65536 bytes (exatamente o buffer do pipe)
#     opencode debug config > arquivo .. 76831 bytes (a config inteira)
# Ou seja o `debug config` escreve e sai sem esperar o leitor drenar, como o bloco de
# 2026-09-04 já havia medido num repo de trabalho. Não é teoria e não foi consertado a montante.
#
# E O CAMINHO BARATO NÃO EXISTE: mover os prompts longos para arquivo com `{file:./x.md}`
# NÃO encolhe a resolução — medido hoje com um config de teste, o `debug config` devolve o
# CONTEÚDO substituído, não a referência. Quem quiser caber nos 64 KiB tem de cortar texto
# de prompt, e os prompts das três vias são 22 KiB de instrução MEDIDA. Por isso o escape
# `CONFERIR_ORCAMENTO=1` continua sendo a resposta certa para o dia a dia, e esta checagem é
# o que garante que o escape não está escondendo dano real.
_pipes_config=$(grep -rnE '\$\("?\$?[A-Za-z_/.{}]*(opencode|OC)"?[^|]*debug config[^>]*\||(opencode|"\$OC") debug config[^>]*\|' \
  "$REPO"/bin "$REPO"/plugin "$REPO"/plugins "$REPO"/lib 2>/dev/null \
  | grep -vE '\.bak' | grep -vE ':[0-9]+:[[:space:]]*(#|//|\*)' || true)
if [ -n "$_pipes_config" ]; then
  while IFS= read -r _linha; do
    [ -n "$_linha" ] && erro "config por pipe: $_linha — esse leitor recebe 65.536 bytes e o resto some. Redirecione para arquivo e leia o arquivo (ver \`conferir_resolucao\`)."
  done <<< "$_pipes_config"
else
  ok "config: nenhum consumidor nosso lê \`debug config\` por pipe (o único leitor é este script, via arquivo temporário)"
fi

# (8) O ÍNDICE DO GRAFO DE CÓDIGO ESTÁ ATRÁS DA ÁRVORE? (2026-09-04). Os prompts das quatro
# vias locais passaram a mandar consultar o `cbm` ANTES de `glob`/`grep`. Isso torna índice
# defasado PIOR que índice nenhum: devolve caminho que não existe mais, e o agente repassa com
# a confiança de quem consultou ferramenta — que é o modo de falha (inventar caminho) que a
# calibração já mede nestes modelos.
#
# O SINAL É mtime, E ESSA ESCOLHA FOI PAGA. A primeira versão usava `detect_changes` e estava
# errada em dois eixos ao mesmo tempo: (a) o nome do projeto NÃO é `basename $PWD`, é o
# caminho absoluto com `/` virando `-`, então a chamada falhava calada e a checagem nunca
# disparava — o mesmo defeito silencioso que a checagem (7) existe para pegar; (b)
# `detect_changes` compara contra `main` (`base: main`, `direction: inbound`), ou seja mede o
# diff da BRANCH, não defasagem — os 17 arquivos que ela reportava eram o trabalho da feature.
# `index_status` não serve: não expõe timestamp nenhum. mtime do `.db` contra o fonte
# rastreado mais novo é grosseiro, mas é verificável daqui.
#
# AVISA, NUNCA REPROVA: o `codebase-memory-mcp` NÃO é pré-requisito (`agent-isolation.md` é
# explícito: sem ele, lê-se arquivo cru e diz-se isso no relatório), e reindexar é decisão de
# quem está trabalhando. Sem binário ou sem índice, silêncio.
# CAMINHO ABSOLUTO, NÃO O NOME NU (2026-09-10). O binário não está no PATH de um git hook:
# medido naquele dia, `env -i PATH=/usr/local/bin:/usr/bin:/bin command -v
# codebase-memory-mcp` devolve vazio. Com o nome nu, o bloco inteiro era pulado em SILÊNCIO
# quando o commit saísse de fora de um shell interativo — IDE, cron, systemd, outro agente —
# e passava rodando à mão. É a mesma classe do bug que motivou o bloco (10) abaixo. O
# `command -v` fica como segunda tentativa, para a máquina em que o binário estiver noutro
# lugar.
# 2026-09-12 — passou a apontar para `~/.local/bin` (era o shim do nvm). O update das 00:06
# reinstalou o standalone ali e é dele que o daemon sobe; o bloco de conferência de caminhos
# logo abaixo cobra este mesmo string das config dirs do Claude, então ele tem de ser o
# caminho vivo, não o preferido.
CBM_BIN=~/.local/bin/codebase-memory-mcp
[ -x "$CBM_BIN" ] || CBM_BIN=$(command -v codebase-memory-mcp 2>/dev/null || true)
if [ -n "${CBM_BIN:-}" ] && [ -x "$CBM_BIN" ]; then
  # ITERA OS ÍNDICES QUE EXISTEM, não uma lista de repos, e isso também foi pago: a segunda
  # versão varria `PROJETOS[@]` — que são os repos que recebem o config compartilhado
  # (os repos de trabalho) — e o único repo indexado
  # (um repo de trabalho) NÃO está lá. A checagem passou de novo sem efeito. A raiz de cada
  # índice vem do próprio binário (`index_status.root_path`), porque o slug do arquivo é o
  # caminho com `/` virando `-` e a volta é AMBÍGUA quando o nome do diretório tem hífen.
  # ORÇAMENTO GLOBAL (2026-09-10). O laço varre os índices QUE EXISTEM, e eles saltaram de
  # 1 para 26 neste dia. Com o daemon ocupado — uma indexação em voo já basta, medido: o
  # `list_projects` estourou 30 s enquanto o `outro-repo` indexava — o pior caso era
  # 26 x 30 s = 13 min de pre-commit antes de desistir. O `timeout` por chamada desce para
  # 10 s e o laço inteiro para em 60 s, avisando. Perde-se frescor de índice, não correção:
  # este bloco JÁ é AVISA-NUNCA-REPROVA.
  # UMA CHAMADA EM LOTE, NAO UMA POR INDICE (2026-09-10). Medido neste dia: cada
  # `index_status` custa 1,9 a 3,5 s — agrupados em ~2,4 s — e o custo e FIXO, de subir o
  # processo do binario de 293 MB, nao proporcional ao indice. Com 25 indices isso dava ~60 s
  # de overhead puro, que era exatamente o orcamento: o laco o consumia inteiro e cortava os
  # ultimos, e o AVISO de corte comecou a disparar em uso real. O `list_projects` devolve
  # `name` e `root_path` de TODOS numa chamada so — os dois unicos campos que este laco usa —,
  # levando o bloco de ~60 s para ~2,4 s. A raiz continua vindo do binario, nunca derivada do
  # slug (o slug troca `/` por `-` e a volta e ambigua quando o diretorio tem hifen).
  #
  # O `stat` sobre a arvore, que eu havia acusado de caro, NAO e: 4 a 97 ms, e o pior caso e o
  # `outro-repo` com 23.795 arquivos. Medido junto.
  MAPA_CBM=$(timeout 30 "$CBM_BIN" cli --json list_projects 2>/dev/null | grep "^{" | python3 -c "
import sys, json
try:
    ps = json.load(sys.stdin)['structuredContent']['projects']
except Exception:
    raise SystemExit(0)
for p in ps:
    print(p['name'], p['root_path'])
" 2>/dev/null)
  # O orcamento fica como rede: com uma chamada so ele nao deve mais morder, e se morder e
  # porque o daemon esta travado — que e justamente quando avisar importa.
  CBM_ORCAMENTO_S=60
  cbm_ini=$(date +%s)
  cbm_cortado=0
  for indice in "$HOME"/.cache/codebase-memory-mcp/*.db; do
    [ -f "$indice" ] || continue
    if [ $(( $(date +%s) - cbm_ini )) -ge "$CBM_ORCAMENTO_S" ]; then cbm_cortado=1; break; fi
    slug=$(basename "$indice" .db)
    [ "$slug" = "_config" ] && continue
    raiz=$(printf '%s\n' "$MAPA_CBM" | awk -v s="$slug" '$1==s{ $1=""; sub(/^ /,""); print; exit }')
    [ -n "${raiz:-}" ] && [ -d "$raiz" ] || continue
    idx_mtime=$(stat -c %Y "$indice" 2>/dev/null || echo 0)
    novo_fonte=$(cd "$raiz" 2>/dev/null && git ls-files -z 2>/dev/null \
      | xargs -0 stat -c '%Y' 2>/dev/null | sort -rn | head -1)
    if [ -n "${novo_fonte:-}" ] && [ "$novo_fonte" -gt "$idx_mtime" ] 2>/dev/null; then
      echo "conferir-config: AVISO — índice do cbm em $(basename "$raiz") está $(( (novo_fonte - idx_mtime) / 60 )) min atrás da árvore; os prompts locais mandam consultá-lo PRIMEIRO. Reindexe: codebase-memory-mcp cli index_repository --repo-path $raiz --mode moderate" >&2
    else
      ok "índice do cbm em dia ($(basename "$raiz"))"
    fi
  done
  [ "$cbm_cortado" = 1 ] && echo "conferir-config: AVISO — a conferência de frescor do índice do cbm parou nos ${CBM_ORCAMENTO_S}s de orçamento; os índices restantes não foram olhados. Daemon ocupado (indexação em voo?) ou índices demais." >&2
fi


# (9) SAIU em 2026-09-30, com o Ollama: conferia `journalctl -u ollama` atrás de prompt
# truncado. Com o serviço desligado ela daria `ok` para sempre — guarda que não reprova.

# === PLUGIN QUE NÃO CARREGA (2026-09-29) ================================================
# O OpenCode chama como plugin TODA função exportada de `plugin/*.ts`; o `guarda-ciclo.ts`
# exportava o auxiliar `cicloDetectado`, o carregador o chamou com o contexto, quebrou em
# `passos.slice` e o arquivo INTEIRO deixou de carregar: 61 `failed to load plugin` em dez
# horas, a guarda desligada em toda sessão, e esta checagem verde. O teste estático de
# `tests/guardas.test.ts` pega só aquela forma; erro de sintaxe ou exceção na subida seguem
# mudos. O ÚNICO rastro é esta linha no log — carga bem-sucedida não escreve nada.
#
# A regra mora em `bin/falhas-de-carga.py`, que o `avisa-plugin-quebrado.sh` também usa de
# hora em hora — esta checagem só roda no commit, e plugin quebrado por atualização do
# OpenCode, sem commit nenhum, ficaria mudo até lá.
LOG_OPENCODE="$HOME/.local/share/opencode/log/opencode.log"
if [ -r "$LOG_OPENCODE" ]; then
  antes_carga=$falhas
  # O `|| echo` é a guarda da guarda: script ausente ou quebrado REPROVA, em vez de devolver
  # saída vazia — que aqui quer dizer "tudo carregou".
  quebrados=$(python3 "$REPO/bin/falhas-de-carga.py" "$REPO" "$HOME/.config/opencode" "$LOG_OPENCODE" 2>&1) \
    || quebrados="agora|bin/falhas-de-carga.py|saiu com erro: $(printf '%s' "$quebrados" | tail -1)"
  while IFS='|' read -r quando alvo motivo; do
    [ -z "$alvo" ] && continue
    erro "plugin não carregou em $quando: $alvo — $motivo"
  done <<< "$quebrados"
  [ "$falhas" -eq "$antes_carga" ] && ok "plugins: nenhuma falha de carga mais nova que a versão atual de cada plugin"
fi

# === BACKUP `.bak` NÃO VOLTA A SE ACUMULAR (2026-09-30) ================================
# Em 2026-09-29 eram 109 `*.bak*` nesta pasta — 103 ignorados pelo git, alguns anteriores ao
# versionamento de 2026-09-03 — e foram arquivados em ~/.cache/opencode-limpeza-20260929. O
# hábito vem de antes do git: desde então quem reverte é `git show <commit>:<arquivo>`. AVISO,
# não falha: um `.bak` de minutos, durante uma edição, é legítimo; o que não pode é ficar.
baks=$(find "$REPO" -path "$REPO/node_modules" -prune -o -path "$REPO/.git" -prune -o -name '*.bak*' -print 2>/dev/null | sed "s|^$REPO/||" | sort)
if [ -z "$baks" ]; then
  ok "nenhum backup *.bak* na pasta (quem reverte é o git)"
else
  echo "conferir-config: AVISO — $(printf '%s\n' "$baks" | wc -l) backup(s) *.bak* na pasta; o git já guarda a versão anterior: $(printf '%s\n' "$baks" | head -5 | tr '\n' ' ')" >&2
fi

# === OS `command` DO LADO CLAUDE PRECISAM EXISTIR (2026-09-10) =========================
# Este script guardava o OpenCode inteiro e NADA do Claude Code, e foi exatamente lá que a
# falha ficou parada. Em 2026-09-09 o `codebase-memory-mcp` duplicado saiu de
# `~/.local/bin`; o `opencode.jsonc` e o `~/.claude-personal` foram corrigidos para o
# caminho do npm, e o `~/.claude-work` NÃO — ficou apontando para o binário apagado. Toda
# sessão de lá subiu com `ENOENT: no such file or directory, posix_spawn
# '~/.local/bin/codebase-memory-mcp'` e o cbm simplesmente não existia na sessão,
# sem que nada reprovasse. Um dia inteiro assim.
#
# O que se confere: todo `command` de servidor MCP (`.claude.json`) e todo `command` de hook
# (`settings.json`), em cada config dir do Claude que existir no disco.
#
# CAMINHO ABSOLUTO que não existe, ou existe e não é executável, é FALHOU: não há leitura
# benigna disso — é sempre uma sessão que vai subir quebrada. Nome SEM barra (`npx`, `bash`)
# é resolvido pelo PATH do processo que lança a sessão, que não é necessariamente este; some
# do PATH daqui vira AVISO, não falha. `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` é expandido com
# o dir sendo conferido, que é como o Claude o expande em tempo de execução.
for _cdir in "$HOME/.claude" "$HOME/.claude-work" "$HOME/.claude-personal"; do
  [ -d "$_cdir" ] || continue
  if [ "$_cdir" = "$HOME/.claude" ]; then _cjson="$HOME/.claude.json"; else _cjson="$_cdir/.claude.json"; fi
  _rotulo="$(basename "$_cdir")"
  _conferir_claude_dir() {
    CDIR="$_cdir" CJSON="$_cjson" python3 -c '
import json, os, shlex

cdir, cjson = os.environ["CDIR"], os.environ["CJSON"]
home = os.path.expanduser("~")

def _vars(alvo):
    alvo = alvo.replace("${CLAUDE_CONFIG_DIR:-$HOME/.claude}", cdir)
    alvo = alvo.replace("$CLAUDE_CONFIG_DIR", cdir).replace("${CLAUDE_CONFIG_DIR}", cdir)
    alvo = alvo.replace("$HOME", home).replace("${HOME}", home)
    return os.path.expanduser(alvo)

# Devolve (alvo, exige_exec).
#
# RESOLVEDOR DINAMICO DE INTERPRETADOR — 2026-10-14. Os 11 hooks `gsd-*` do `.claude-work`
# comecam com
#   "$(for n in "…/bin/node" "$(command -v node)" …; do …; done)" "…/hooks/gsd-x.js"
# que escolhe o `node` em tempo de execucao. O `shlex` nao entende substituicao de comando:
# ele nao levanta ValueError, apenas tokeniza errado, e devolvia como primeiro token o
# fragmento `$(for n in …/bin/node $(command` — caminho que nunca existiu em disco. Eram 14
# FALHOU apontando para um `node` que esta instalado e executavel, e com eles o script
# terminava em 1 e REPROVAVA O COMMIT deste repositorio.
#
# Token com `$(` nao e conferivel estaticamente, e executa-lo para descobrir o alvo seria
# rodar codigo do `settings.json` dentro do checker. O alvo que PODE sumir e o script do
# hook, que mora sempre sob o config dir conferido — e esse passa a ser o conferido. Sem
# exigir bit de execucao: quem o executa e o interpretador, nao o kernel, e `gsd-config-
# reload.js` nao precisa de +x para funcionar.
def expandir(bruto):
    s = bruto.strip()
    try:
        partes = shlex.split(s)
    except ValueError:
        partes = [s]
    if not partes:
        return None, True
    alvo = _vars(partes[0])
    if "$(" in alvo or "`" in alvo:
        for seguinte in partes[1:]:
            candidato = _vars(seguinte)
            if candidato.startswith(cdir + os.sep):
                return candidato, False
        return None, True
    return alvo, True

alvos = []
try:
    d = json.load(open(cjson))
except Exception:
    d = {}
for origem in [d.get("mcpServers") or {}] + [p.get("mcpServers") or {} for p in (d.get("projects") or {}).values()]:
    for nome, srv in origem.items():
        if isinstance(srv, dict) and srv.get("command"):
            alvos.append((f"MCP {nome}", srv["command"]))
try:
    s = json.load(open(os.path.join(cdir, "settings.json")))
except Exception:
    s = {}
for evento, blocos in (s.get("hooks") or {}).items():
    for bloco in blocos:
        for h in bloco.get("hooks") or []:
            if h.get("command"):
                alvos.append((f"hook {evento}", h["command"]))

# RETRATO DO `mcpServers` EM DIA? (2026-09-10). O `.claude.json` nao pode ser versionado —
# estado volatil, campos sensiveis — entao `bin/snapshot-mcp-servers.sh` destaca so o bloco
# que precisa de reversao. Retrato que apodrece da falsa seguranca, por isso a comparacao e
# de CONTEUDO recalculado, nao de mtime: o `.claude.json` muda a cada sessao e mtime diria
# "atras" sempre.
esperado = {"_origem": os.path.basename(cjson), "mcpServers": d.get("mcpServers") or {}}
porprojeto = {k: v["mcpServers"] for k, v in (d.get("projects") or {}).items()
              if isinstance(v, dict) and v.get("mcpServers")}
if porprojeto:
    esperado["projectMcpServers"] = porprojeto
retrato = os.path.join(cdir, "mcp-servers.json")
alvo_txt = json.dumps(esperado, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
atual_txt = open(retrato).read() if os.path.exists(retrato) else None
if atual_txt != alvo_txt:
    falta = "nao existe" if atual_txt is None else "esta atras do .claude.json"
    print(f"AVISO|retrato mcp-servers.json {falta}; rode bin/snapshot-mcp-servers.sh")

ruins = 0
for rotulo, bruto in alvos:
    alvo, exige_exec = expandir(bruto)
    if alvo is None:
        continue
    if "/" in alvo:
        if not os.path.exists(alvo):
            print(f"FALHOU|{rotulo}: `{alvo}` não existe")
            ruins += 1
        elif exige_exec and not os.access(alvo, os.X_OK):
            print(f"FALHOU|{rotulo}: `{alvo}` não é executável")
            ruins += 1
    else:
        from shutil import which
        if which(alvo) is None:
            print(f"AVISO|{rotulo}: `{alvo}` não está no PATH daqui (resolve no PATH de quem lança a sessão)")
if not ruins:
    print(f"ok|{len(alvos)} command(s) de MCP e hook apontam para binário existente")
'
}

# SEM PIPE PARA O `while`: pipe cria SUBSHELL, e `falhas` incrementado lá dentro morre com
# ela — a guarda imprimia `FALHOU` e saía 0. Pego no teste de regressão desta própria
# guarda, em 2026-09-10, reintroduzindo o caminho morto de propósito.
  # REPROVA SO A CONFIG DIR DA SESSAO (2026-09-10). Antes, um hook quebrado no
  # `.claude-personal` barrava commit AQUI, em `~/.config/opencode` — dois repositorios que
  # nao se falam. A quebra continua sendo relatada, como AVISO: o que ela impede e a SESSAO
  # daquela config dir subir, nao este commit.
  #
  # RESSALVA: sem `CLAUDE_CONFIG_DIR` no ambiente — um `git commit` de terminal comum, por
  # exemplo — a ativa e `~/.claude` por definicao do Claude Code, e a quebra em `-work` ou
  # `-personal` sai apenas como AVISO. E o preco de desacoplar; o relato nunca some.
  _ativa="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  while IFS="|" read -r veredito msg; do
    case "$veredito" in
      FALHOU)
        if [ "$_cdir" = "$_ativa" ]; then
          erro "$_rotulo: $msg"
        else
          echo "conferir-config: AVISO — $_rotulo: $msg (config dir INATIVA nesta sessao: relata, nao reprova)" >&2
        fi ;;
      AVISO)  echo "conferir-config: AVISO — $_rotulo: $msg" >&2 ;;
      ok)     ok "$_rotulo: $msg" ;;
    esac
  done < <(_conferir_claude_dir)
done

# === A JANELA DO 27B CONTRA O TETO DO CACHE DE PROMPT (2026-09-10) ====================
# FECHA A PENDÊNCIA que o `llama-launcher.sh` deixou escrita no fim do bloco "A RAM
# ESTOUROU, E A ALAVANCA NÃO ERA O CACHE": "`--ctx-size` e `--cache-ram` continuam
# independentes no `ud4xl_args()`. Enquanto ficarem assim, a próxima subida de janela
# repete 03/09 — a janela cresce, o cache não é reavaliado, e a RAM fecha a conta sozinha."
# Foi exatamente o que aconteceu naquele dia: `--ctx-size` foi de 49152 para 65536 por causa
# de três sessões mortas por orçamento de contexto, `--cache-ram` ficou em 16384, e ninguém
# amarrou. Esta guarda é o pedaço que faltava — ela não escolhe o valor, ela CONTA.
#
# A CONTA: uma entrada do cache de prompt é um retrato de KV, então ela escala com a janela.
# Os dois pontos medidos nesta máquina, ambos com `--cache-type-k/v q4_0`:
#     ctx 32768 ... despejos de 1.810 a 1.930 MiB      (2026-08-30)
#     ctx 65536 ... despejos de 2.108 a 3.401 MiB      (2026-09-03 e 2026-09-10)
# O teto de cada faixa é o que interessa, porque entrada parcial não é quem enche o cache:
# 3.401/65.536 dá ~0,0519 MiB por token de janela, e é esse o fator usado aqui. Ele é do
# 27B com KV q4_0; trocar de modelo ou de `--cache-type` invalida o número, e o jeito de
# remedir é `grep 'making room for prompt cache entry' llama-server-ud4xl.log`.
#
# POR QUE 3 ENTRADAS É O PISO, e por que isto AVISA em vez de reprovar: a medição de 03/09
# registrou ~7 entradas em 16 GiB no regime da época e RECUSOU descer para ~4, porque cada
# despejo extra é um reprefill de 55-110 s no eixo que já domina o relógio. Hoje a mesma
# config rende ~4,8, sem ninguém ter tocado no cache — a deriva que a pendência previa, já
# em curso. Abaixo de 3 a sessão passa a reprefillar em quase toda troca de contexto. O
# valor certo do `--cache-ram` continua sendo escolha de operador (e o bloco de 03/09
# mostra que baixá-lo tem custo medido), então aqui não se reprova commit: só se conta.
GUARDA_ENTRADAS_MIN=3
GUARDA_MIB_POR_TOKEN=0.0519
if [ -r "$REPO/llama-launcher.sh" ]; then
  # Lidos do ARQUIVO, não do `/health` do daemon: o que precisa ser conferido é a edição que
  # está entrando no commit, e o daemon pode estar no ar com os args velhos — é a mesma
  # armadilha que o `args_stale` do `/health` existe para denunciar do outro lado.
  _ud4xl=$(sed -n '/^ud4xl_args()/,/^}/p' "$REPO/llama-launcher.sh")
  _ctx=$(printf '%s' "$_ud4xl" | grep -oP -- '--ctx-size\s+\K[0-9]+' | head -1)
  _cram=$(printf '%s' "$_ud4xl" | grep -oP -- '--cache-ram\s+\K[0-9]+' | head -1)
  if [ -n "$_ctx" ] && [ -n "$_cram" ]; then
    _conta=$(python3 -c "
ctx, cram = $_ctx, $_cram
entrada = ctx * $GUARDA_MIB_POR_TOKEN
n = cram / entrada if entrada else 0
print(f'{n:.1f}|{entrada:.0f}')
")
    _entradas=${_conta%%|*}
    _mib=${_conta##*|}
    if [ "$(printf '%s\n' "$_entradas" "$GUARDA_ENTRADAS_MIN" | sort -g | head -1)" = "$_entradas" ] \
       && [ "$_entradas" != "$GUARDA_ENTRADAS_MIN" ]; then
      echo "conferir-config: AVISO — ud4xl: --cache-ram $_cram guarda ~$_entradas entrada(s) de cache com --ctx-size $_ctx (~${_mib} MiB cada), abaixo do piso de $GUARDA_ENTRADAS_MIN. Subir a janela sem reavaliar o cache foi o que estourou a RAM em 2026-09-03. Ou baixe --ctx-size, ou suba --cache-ram, ou registre por que o piso não vale aqui." >&2
    else
      ok "ud4xl: --cache-ram $_cram guarda ~$_entradas entrada(s) com --ctx-size $_ctx (~${_mib} MiB cada, piso $GUARDA_ENTRADAS_MIN)"
    fi
  else
    echo "conferir-config: AVISO — ud4xl: não achei --ctx-size e/ou --cache-ram em ud4xl_args(); a guarda da janela contra o cache não rodou" >&2
  fi
fi

# (Saiu em 2026-09-30, com o Ollama: a correlação entre corte do `ollama` e recusa do
# `litellm/ollama_proxy.py`. Os dois deixaram de rodar; a versão está no git antes de um commit anterior.)

# === TEMPLATE DO COMPACTOR: EXISTE, E SEM A ASSERÇÃO DE POSIÇÃO — 2026-09-12 ====
# O perfil `compactor` passou a servir o Qwen3.5 9B com `--chat-template-file` apontando para
# um arquivo do repositório, em vez do `chatml` embutido no binário. Isso cria duas falhas
# novas que nenhuma guarda via:
#   * arquivo ausente ou renomeado — o `llama-server` não sobe, e o sintoma chega como
#     "compactação parou de funcionar", longe da causa;
#   * arquivo refeito a partir do GGUF sem a troca da linha 85 — aí ele SOBE, e devolve
#     HTTP 500 em toda compactação real, porque o OpenCode manda a mensagem de sistema fora
#     da primeira posição. É exatamente o modo de falha que o chatml existia para evitar.
# A segunda é a que justifica conferir o CONTEÚDO e não só a existência: um `ollama pull`
# seguido de extração distraída reintroduz a asserção sem mudar mais nada.
# O valor vem da ATRIBUIÇÃO da variável, não do flag: em `compactor_args()` o flag traz
# `"$COMPACTOR_TEMPLATE"` literal, e expandir isso com `eval` aqui pega a variável do shell do
# conferidor — que não existe. Ler a atribuição confere o que o launcher vai usar de fato.
_tpl_flag=$(sed -n '/^compactor_args()/,/^}/p' "$REPO/llama-launcher.sh" | grep -c -- '--chat-template-file')
_tpl=$(grep -oP '^COMPACTOR_TEMPLATE="\K[^"]+' "$REPO/llama-launcher.sh" | head -1)
if [ "$_tpl_flag" -gt 0 ] && [ -n "$_tpl" ]; then
  _tpl_path=${_tpl//\$HOME/$HOME}
  if [ ! -r "$_tpl_path" ]; then
    erro "compactor: \`--chat-template-file\` aponta para \`$_tpl_path\`, que não existe ou não é legível. O llama-server não sobe assim. Refaça com \`python3 $REPO/bin/extrair-chat-template.py <gguf>\` e troque a linha 85 pela emissão do bloco system."
  elif grep -q "System message must be at the beginning" "$_tpl_path"; then
    erro "compactor: o template \`$_tpl_path\` traz de volta \`raise_exception('System message must be at the beginning.')\`. Com ele o servidor sobe e devolve HTTP 500 em toda compactação real, porque o OpenCode manda o system fora da primeira posição. Troque a linha 85 pela emissão de \`<|im_start|>system\`."
  else
    ok "compactor: template \`$_tpl_path\` presente e sem a asserção de posição do system"
  fi
else
  echo "conferir-config: AVISO — compactor: não achei --chat-template-file em compactor_args() ou a atribuição de COMPACTOR_TEMPLATE; a guarda do template não rodou" >&2
fi

if [ "$falhas" -gt 0 ]; then
  echo "conferir-config: $falhas falha(s) — commit abortado." >&2
  exit 1
fi
echo "conferir-config: tudo certo."
