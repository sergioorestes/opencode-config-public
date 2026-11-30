#!/usr/bin/env bash
# Guarda dos wrappers de `~/.local/bin` — detecta, REGISTRA E CONSERTA a ausência (2026-08-21).
#
# ONDE OS LINKS MORAM (mudou em 2026-08-27): `~/.local/bin`, o caminho XDG. Era `~/bin`, que
# nunca teve razão de existir separado — e cuja recriação por esta guarda, dois minutos depois
# de alguém apagar o diretório, parecia "o opencode criou uma pasta no home".
#
# POR QUE EXISTE: o `~/bin` inteiro sumiu duas vezes em dez dias (18/08 e entre 18 e 21/08)
# e a causa nunca apareceu. Foi procurado e NÃO encontrado: `rm` em transcrito de sessão
# (Claude e opencode), cron, timer de usuário, lixeira, sincronizador de nuvem, regra de
# `tmpfiles.d`, script de manutenção no home. Foi testado e REFUTADO: sandbox do Claude Code
# (sonda escrita por dentro persiste quando lida por fora) e reboot (`/home` é ext4 no
# disco, não tmpfs).
#
# Sem causa, o que dá para fazer é preparar a PRÓXIMA ocorrência para se explicar sozinha.
# Este script roda por timer e, quando encontra um link faltando, grava a hora com precisão
# e uma fotografia do que estava rodando naquele instante — que é o dado que faltou nas duas
# vezes anteriores — antes de recriar o link.
#
# O QUE ELE NÃO FAZ: não diz QUEM apagou. Identificar o processo exigiria `fanotify`/`auditd`,
# que pedem root. A fotografia de processos é o mais perto que se chega sem isso, e combinada
# com a hora exata costuma bastar para apontar o culpado.
#
# Log: ~/.local/share/opencode/guarda-wrappers.log  (só escreve quando encontra problema;
# em regime normal é silencioso e não cresce).

set -u

REPO="$HOME/.config/opencode/bin"
LOG="$HOME/.local/share/opencode/guarda-wrappers.log"
mkdir -p "$(dirname "$LOG")"

faltando=()
for nome in opencode code; do
  alvo="$REPO/$nome"
  link="$HOME/.local/bin/$nome"
  # `-e` segue o symlink: pega link ausente E link pendurado (alvo sumiu) de uma vez.
  [ -e "$link" ] || faltando+=("$nome")
done

[ ${#faltando[@]} -eq 0 ] && exit 0

{
  echo "═══════════════════════════════════════════════════════════════"
  echo "[$(date '+%F %T %z')] AUSENTE: ${faltando[*]}"
  echo "-- ~/.local/bin existe? --"
  ls -lad "$HOME/.local/bin" 2>&1
  echo "-- mtime de ~/.local (mudou quando um filho direto foi criado/removido) --"
  stat -c '%n  mtime=%y' "$HOME/.local" 2>&1
  echo "-- uptime / sessões --"
  uptime 2>&1; who 2>&1
  echo "-- processos vivos, mais recentes primeiro (fotografia do instante) --"
  ps -eo pid,ppid,lstart,user,args --sort=-start_time 2>/dev/null | head -45
} >> "$LOG" 2>&1

# Conserto: recria só o que faltou, e só se o original ainda estiver no repo.
mkdir -p "$HOME/.local/bin"
for nome in "${faltando[@]}"; do
  if [ -f "$REPO/$nome" ]; then
    ln -sfn "$REPO/$nome" "$HOME/.local/bin/$nome"
    echo "-- recriado: ~/.local/bin/$nome -> $REPO/$nome" >> "$LOG"
  else
    echo "-- NÃO recriado: $REPO/$nome também não existe (o repo perdeu o original)" >> "$LOG"
  fi
done
