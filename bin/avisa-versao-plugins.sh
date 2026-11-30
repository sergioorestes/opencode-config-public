#!/usr/bin/env bash
# Avisa quando sai versão nova de um plugin de npm pinado no `opencode.jsonc` — e só quando sai.
#
# POR QUE (2026-09-03). O pin é proteção paga com um plugin inteiro: um `@latest` quebrou por
# atualização automática e levou junto os agentes dele (bloco 4c do `conferir-config.sh`). Mas
# o pin também TRAVA no defeito — o 429 do endpoint de token que matou uma run em 03/09 está
# aberto no upstream do `opencode-claude-auth`, e a
# única forma de saber que o conserto chegou é olhar o registro. Olhar à mão é o que ninguém
# faz. Isto não atualiza nada: atualizar é decisão de operador, com a guarda rodando em cima.
#
# NASCEU SÓ PARA O `claude-auth` E FOI GENERALIZADO NO MESMO DIA: os outros dois pinados têm o
# mesmo dilema, e um `for` custa menos que a pergunta "por que só aquele?".
#
# NÃO USA `npm`: o binário mora sob o `nvm` e não está no PATH de um serviço de usuário. O
# registro responde a um GET simples, e `curl` e `python3` estão em /usr/bin.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="$HOME/.local/share/opencode-plugins"
LOG="$LOG_DIR/versao-plugins.log"

registrar() {
  mkdir -p "$LOG_DIR"
  printf '%s [versao-plugins] %s\n' "$(date -Is)" "$*" | tee -a "$LOG"
}

# Do pin, não do `node_modules`: o que interessa é o que ESTE repositório declara. Entradas
# locais (`./plugin/...`) não têm registro para consultar e ficam de fora.
pinados=$(python3 - "$REPO/opencode.jsonc" <<'PY'
import json, re, sys
txt = open(sys.argv[1], encoding="utf-8").read()
cfg = json.loads("\n".join(l for l in txt.splitlines() if not re.match(r"^\s*//", l)))
for e in cfg.get("plugin", []):
    if not isinstance(e, str) or e.startswith(("./", "/", "file://")):
        continue
    resto = e[1:] if e.startswith("@") else e
    if "@" not in resto:
        continue
    nome, versao = e.rsplit("@", 1)
    print("%s\t%s" % (nome, versao))
PY
)

if [ -z "$pinados" ]; then
  registrar "nenhum plugin de npm pinado no opencode.jsonc (formato mudou?)"
  exit 1
fi

while IFS=$'\t' read -r nome pinada; do
  [ -z "$nome" ] && continue
  # Rede fora não é falha: a próxima passada tenta de novo. Silêncio aqui é de propósito — um
  # aviso por dia dizendo "não consegui olhar" treinaria o operador a ignorar este log.
  ultima=$(curl -fsS --max-time 15 "https://registry.npmjs.org/$nome/latest" 2>/dev/null \
    | python3 -c 'import json,sys; print(json.load(sys.stdin).get("version",""))' 2>/dev/null || true)
  [ -z "$ultima" ] && continue
  [ "$ultima" = "$pinada" ] && continue

  # Já avisado: a mensagem vale uma vez por versão, não uma por dia.
  marca="$LOG_DIR/.ultima-versao-avisada-$(printf '%s' "$nome" | tr '/@' '__')"
  [ -r "$marca" ] && [ "$(cat "$marca")" = "$ultima" ] && continue

  registrar "$nome $ultima disponível (pin atual: $pinada). Antes de subir: ./bin/conferir-config.sh — os blocos 5c e 5d conferem se as env e os literais de que os plugins locais dependem sobreviveram."
  mkdir -p "$LOG_DIR"
  printf '%s' "$ultima" > "$marca"
done <<< "$pinados"
