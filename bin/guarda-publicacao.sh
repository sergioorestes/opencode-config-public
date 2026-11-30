#!/usr/bin/env bash
# Guarda LOCAL de publicação, chamada pelo hook `pre-push` deste clone. Complementa o CI
# `guarda-publico`, que só conhece a `DENYLIST_REGEX` curta (nomes próprios): aqui entra a
# lista AMPLIADA — termos de domínio e placeholders que dariam falso positivo demais para o CI —
# e a checagem de SHAs que só existem no histórico do repositório de origem.
#
# A lista NÃO mora neste repositório: publicá-la seria publicar o que ela protege. Uma regex
# ERE por linha (sem diferenciar caixa; linha vazia e `#` ignoradas), em:
#   ${GUARDA_DENYLIST:-$HOME/.local/share/opencode-config-public/denylist.regex}
# SHAs: todo token hex de 7 a 12 chars da árvore é procurado como commit em
#   ${GUARDA_REPO_ORIGEM:-$HOME/.config/opencode}
# e reprova se existir lá e não existir aqui. A saída mostra só arquivo:linha, nunca o trecho.
#
# Instalação:  ln -sfn ../../bin/guarda-publicacao.sh .git/hooks/pre-push
# Uso avulso:  bin/guarda-publicacao.sh [<commit>]   (padrão: HEAD)
set -euo pipefail

lista="${GUARDA_DENYLIST:-$HOME/.local/share/opencode-config-public/denylist.regex}"
origem="${GUARDA_REPO_ORIGEM:-$HOME/.config/opencode}"
falhas=0
falha() { echo "guarda-publicacao: FALHOU — $*" >&2; falhas=$((falhas + 1)); }

conferir() {  # $1 = commit a publicar
  local alvo="$1" achados padroes

  if [ -r "$lista" ]; then
    padroes="$(grep -vE '^[[:space:]]*(#|$)' "$lista" || true)"
    if [ -n "$padroes" ]; then
      achados="$(git grep -nIiE -f <(printf '%s\n' "$padroes") "$alvo" -- . ':!bun.lock' \
        | cut -d: -f2,3 || true)"
      [ -n "$achados" ] && falha "termo da denylist em (só arquivo:linha):"$'\n'"$achados"
    fi
  else
    falha "denylist $lista ausente; crie-a (uma regex por linha) ou aponte GUARDA_DENYLIST"
  fi

  if git -C "$origem" rev-parse --git-dir >/dev/null 2>&1; then
    local tok sha
    while read -r tok; do
      sha="$(git -C "$origem" rev-parse --quiet --verify "$tok^{commit}" 2>/dev/null)" || continue
      git cat-file -e "$sha^{commit}" 2>/dev/null && continue
      achados="$(git grep -nIw -e "$tok" "$alvo" -- . ':!bun.lock' | cut -d: -f2,3)"
      falha "SHA do repositório de origem citado em:"$'\n'"$achados"
    done < <(git grep -hIoE '\b[0-9a-f]{7,12}\b' "$alvo" -- . ':!bun.lock' ':!*.csv' ':!*.json' \
               | grep '[a-f]' | grep '[0-9]' | sort -u)
  else
    echo "guarda-publicacao: AVISO — $origem não é repositório git; checagem de SHAs pulada." >&2
  fi
}

if command -v gitleaks >/dev/null 2>&1; then
  gitleaks git --redact --no-banner --log-level warn . >/dev/null 2>&1 \
    || falha "gitleaks achou segredo no histórico (rode: gitleaks git --redact -v .)"
else
  falha "gitleaks não instalado"
fi

if [ $# -eq 2 ] && [ ! -t 0 ]; then
  # Chamado pelo git como `pre-push <remoto> <url>`, com uma linha por ref no stdin:
  # "<ref local> <sha local> <ref remoto> <sha remoto>". Os argumentos NÃO são commits.
  while read -r _ sha_local _ _; do
    [ "$sha_local" = "0000000000000000000000000000000000000000" ] && continue
    conferir "$sha_local"
  done
else
  conferir "${1:-HEAD}"
fi

if [ "$falhas" -gt 0 ]; then
  echo "guarda-publicacao: $falhas falha(s) — push abortado." >&2
  exit 1
fi
echo "guarda-publicacao: ok"
