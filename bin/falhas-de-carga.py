#!/usr/bin/env python3
"""Plugins do OpenCode que falharam ao carregar DEPOIS da versão atual do arquivo.

Uso: falhas-de-carga.py <repo> <config-ativa> <opencode.log>
Imprime uma linha `quando|alvo|motivo` por plugin ainda quebrado; nenhuma se estiver tudo bem.

O OpenCode chama como plugin TODA função exportada de `plugin/*.ts`, e em 2026-09-29 o
`guarda-ciclo.ts` exportava um auxiliar: o arquivo inteiro deixou de carregar, 61 vezes em dez
horas, e o único rastro foi `message="failed to load plugin"` no log — carga bem-sucedida não
escreve nada. Usado pelo `conferir-config.sh` (no commit) e pelo `avisa-plugin-quebrado.sh`
(de hora em hora), para que a regra seja uma só.

Arquivo local: só conta a falha MAIS NOVA que o arquivo que falhou — corrigido o plugin, a
falha antiga para de contar. Num worktree o log fala da config ATIVA: se o arquivo do repo
tem conteúdo diferente do que falhou, a falha é de OUTRA versão e não conta (a primeira
versão comparava com o horário do arquivo do repo, e a config ativa, ainda quebrada, seguia
falhando depois dele). Plugin de npm: conta a MESMA spec, ainda declarada, com falha nos
últimos 7 dias.
"""
import json
import os
import re
import sys
import time
from datetime import datetime

repo, ativa, log = sys.argv[1], sys.argv[2], sys.argv[3]
if not os.path.exists(log):
    sys.exit(0)
limite = time.time() - 7 * 86400
txt = open(os.path.join(repo, "opencode.jsonc"), encoding="utf-8").read()
declarados = set(json.loads("\n".join(l for l in txt.splitlines() if not re.match(r"^\s*//", l))).get("plugin", []))
ultima = {}
for linha in open(log, encoding="utf-8", errors="replace"):
    if 'message="failed to load plugin"' not in linha:
        continue
    t = re.search(r"timestamp=(\S+)", linha)
    a = re.search(r"path=(\S+)", linha)
    if not (t and a):
        continue
    quando = datetime.fromisoformat(t.group(1).replace("Z", "+00:00")).timestamp()
    e = re.search(r'error="([^"]{0,120})', linha)
    ultima[a.group(1)] = (quando, e.group(1) if e else "?")
for alvo, (quando, motivo) in ultima.items():
    if alvo.startswith("file://"):
        falhou = alvo[len("file://"):]
        no_repo = falhou
        if falhou.startswith(ativa + "/"):
            no_repo = os.path.join(repo, falhou[len(ativa) + 1:])
        if not (os.path.exists(falhou) and os.path.exists(no_repo)):
            continue
        if no_repo != falhou and open(no_repo, "rb").read() != open(falhou, "rb").read():
            continue
        if quando <= os.path.getmtime(falhou):
            continue
    elif quando < limite or alvo not in declarados:
        continue
    print(f"{datetime.fromtimestamp(quando):%Y-%m-%d %H:%M}|{alvo}|{motivo}")
