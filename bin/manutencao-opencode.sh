#!/usr/bin/env bash
# Manutenção semanal do OpenCode: rotação do log e VACUUM do banco de sessões.
#
# O `opencode.db` chegou a 2,6 GB em 2026-09-29 sem VACUUM nenhum: SQLite não devolve ao
# disco o espaço de sessão apagada. O VACUUM reescreve o arquivo e exige o banco sem
# ninguém usando — com qualquer `opencode` aberto ele PULA e registra, e o timer tenta de
# novo na semana seguinte. Pular é o lado certo do erro: VACUUM concorrente com sessão
# viva é o que não se quer descobrir no meio de uma bancada.
#
# LOG: `~/.local/share/opencode-plugins/manutencao.log`.
set -u
LOG="$HOME/.local/share/opencode-plugins/manutencao.log"
DB="$HOME/.local/share/opencode/opencode.db"
ESTADO="$HOME/.local/state/opencode-logrotate.state"
mkdir -p "$(dirname "$LOG")" "$(dirname "$ESTADO")"
registra() { echo "$(date -Is) [manutencao] $*" >> "$LOG"; }

if logrotate --state "$ESTADO" "$HOME/.config/opencode/logrotate/opencode.conf"; then
  registra "logrotate ok"
else
  registra "logrotate FALHOU (exit $?)"
fi

# `ps -eo comm=` e não `pgrep -f`: o `-f` casa a linha de comando do próprio shell.
if ps -eo comm= | grep -qx opencode; then
  registra "VACUUM pulado: há opencode aberto"
  exit 0
fi
antes=$(stat -c %s "$DB")
if python3 -c 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1], timeout=30); c.execute("vacuum"); c.close()' "$DB"; then
  registra "VACUUM ok: $((antes / 1048576)) MB -> $(( $(stat -c %s "$DB") / 1048576 )) MB"
else
  registra "VACUUM FALHOU (exit $?)"
fi
