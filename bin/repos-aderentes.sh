# shellcheck shell=bash
# Fonte única das listas de repositórios, lida (com `.`) pelo wrapper `bin/opencode` e pelo
# `bin/conferir-config.sh`. Este arquivo NÃO cita repositório nenhum: as listas são de cada
# máquina e moram num arquivo LOCAL, não versionado (ver `.gitignore`):
#
#   ${OPENCODE_REPOS_LOCAL:-$HOME/.config/opencode/repos-aderentes.local.sh}
#
# O que o arquivo local pode definir:
#
#   REPOS_ADERENTES              — repos que RECEBEM o config compartilhado: o wrapper exporta
#                                  `OPENCODE_CONFIG` quando o cwd está dentro de um deles.
#   REPOS_CONFERIDOS             — repos com `opencode.jsonc` PRÓPRIO, conferidos pela guarda
#                                  e com hook de pre-commit (`conferir-config.sh --instalar-hooks`).
#                                  Os aderentes costumam estar contidos aqui, mas os conjuntos
#                                  não são iguais: um repo pode ter config próprio a conferir
#                                  sem dever receber as regras compartilhadas.
#   OPENCODE_CONFIG_COMPARTILHADA — caminho do `opencode.jsonc` compartilhado entregue aos
#                                  aderentes.
#   CONFIGS_MCP_EXTRA            — outros `opencode.jsonc` cujas entradas MCP a guarda confere.
#
# Exemplo de `repos-aderentes.local.sh`:
#
#   OPENCODE_CONFIG_COMPARTILHADA="$HOME/projetos/config-compartilhada/opencode.jsonc"
#   REPOS_ADERENTES=("$HOME/projetos/repo-a" "$HOME/projetos/repo-b")
#   REPOS_CONFERIDOS=(${REPOS_ADERENTES[@]+"${REPOS_ADERENTES[@]}"} "$HOME/projetos/repo-c")
#
# CAMINHO ABSOLUTO, com `$HOME` expandido no source: o wrapper compara contra `$PWD`, que é
# absoluto e resolvido — `~` literal não casaria nada. Repo ausente do disco é PULADO por
# quem lê, não é erro. Sem arquivo local, as listas ficam vazias e nada é compartilhado.

REPOS_ADERENTES=()
REPOS_CONFERIDOS=()
CONFIGS_MCP_EXTRA=()
OPENCODE_CONFIG_COMPARTILHADA="${OPENCODE_CONFIG_COMPARTILHADA:-}"

_repos_local="${OPENCODE_REPOS_LOCAL:-$HOME/.config/opencode/repos-aderentes.local.sh}"
if [ -r "$_repos_local" ]; then
  # shellcheck source=/dev/null
  . "$_repos_local"
fi
unset _repos_local
