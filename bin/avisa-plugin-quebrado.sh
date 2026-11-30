#!/usr/bin/env bash
# Avisa, de hora em hora, quando um plugin do OpenCode deixou de carregar, ou quando um arquivo
# passou a carregar sem estar declarado (ver o bloco antes da marca).
#
# POR QUE (2026-09-30). A checagem do `conferir-config.sh` só roda no commit. Plugin quebrado
# por atualização do OpenCode, sem commit nenhum, ficava mudo: o `guarda-ciclo.ts` passou dez
# horas sem carregar em 2026-09-29, e o único rastro era uma linha no `opencode.log`. A regra
# é a do `bin/falhas-de-carga.py`, a mesma do commit.
#
# Enquanto houver plugin quebrado, a MARCA existe e o `bin/opencode` imprime o aviso na subida
# de toda sessão — aviso gravado só em log é aviso que ninguém lê. O log registra cada achado
# uma vez (a marca guarda o conteúdo); resolvido, a marca some.
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="$HOME/.local/share/opencode-plugins"
LOG="$LOG_DIR/plugin-quebrado.log"
MARCA="$LOG_DIR/.plugin-quebrado"
mkdir -p "$LOG_DIR"
registrar() { printf '%s [plugin-quebrado] %s\n' "$(date -Is)" "$*" | tee -a "$LOG"; }

if ! achados=$(python3 "$REPO/bin/falhas-de-carga.py" "$REPO" "$HOME/.config/opencode" \
                 "$HOME/.local/share/opencode/log/opencode.log" 2>&1); then
  achados="agora|bin/falhas-de-carga.py|saiu com erro: $(printf '%s' "$achados" | tail -1)"
fi
# PLUGIN QUE CARREGA SEM DEVER (2026-10-01), o outro lado da mesma moeda: arquivo em `plugin/` ou
# `plugins/` fora do `opencode.jsonc` e da lista intencional. O caso real é o `plugins/cbm-augment.ts`,
# que o `codebase-memory-mcp install`/`update` regrava; a regra é a da (4e) do commit.
if ! fora=$(python3 "$REPO/bin/plugins-fora-da-lista.py" "$REPO" 2>&1); then
  achados+="${achados:+$'\n'}agora|bin/plugins-fora-da-lista.py|saiu com erro: $(printf '%s' "$fora" | tail -1)"
  fora=""
fi
while read -r rel; do
  [ -z "$rel" ] && continue
  achados+="${achados:+$'\n'}agora|$rel carrega sem estar declarado|mova para plugin-desligado/ ou declare no opencode.jsonc"
done <<< "$fora"

if [ -z "$achados" ]; then
  [ -e "$MARCA" ] && registrar "resolvido: nenhum plugin com falha de carga pendente"
  rm -f "$MARCA"
  exit 0
fi
# Compara sem o horário: enquanto o plugin segue quebrado, toda sessão nova gera falha nova, e
# o log repetiria a mesma notícia a cada hora.
if [ ! -r "$MARCA" ] || [ "$(cut -d'|' -f2- "$MARCA")" != "$(printf '%s\n' "$achados" | cut -d'|' -f2-)" ]; then
  while IFS='|' read -r quando alvo motivo; do
    registrar "PLUGIN COM PROBLEMA DE CARGA ($quando): $alvo — $motivo"
  done <<< "$achados"
fi
printf '%s\n' "$achados" > "$MARCA"
