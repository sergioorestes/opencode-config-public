#!/usr/bin/env python3
"""Mede LISTA ABERTA NO FIM: sessões cujo último `todowrite` ainda tem item pending/in_progress.

Somente leitura. Criado em 2026-10-20 para medir o `plugin/lista-estagnada.ts` portado para a
v2 com suporte a Code Mode. O painel Todo mostra o storage fielmente; quando ele parece parado,
é porque o modelo deixou de reescrever a lista. Esta é a métrica que a guarda precisa mover.

LINHA DE BASE (v2, sem a guarda), `2026-10-14 2026-10-20` (até 19/10 inclusive): 21/44, 48%.
A guarda voltou em 2026-10-20; meça a partir de 2026-10-21 para não misturar o dia da troca.
Na v1, com a guarda ativa só por injeção (2026-09-22..2026-10-12), a taxa era 40% (66/164),
medida na tabela `todo` nativa — outra fonte, então compare com cautela.

O log do plugin dá o segundo número: das injeções, quantas foram seguidas de `lista reescrita`
na mesma sessão antes da injeção seguinte (resposta ao lembrete).

Uso:  python3 medir-lista-aberta.py [desde AAAA-MM-DD] [até AAAA-MM-DD]
      (padrão: a janela da linha de base)
"""
import datetime
import json
import os
import re
import sqlite3
import sys

DB = os.path.expanduser("~/.local/share/opencode/opencode.db")
LOG = os.path.expanduser("~/.local/share/opencode-plugins/lista-estagnada.log")
ABERTOS = {"pending", "in_progress"}


def ms(dia):
    return int(datetime.datetime.strptime(dia, "%Y-%m-%d").timestamp() * 1000)


def chamadas_todowrite(conteudo):
    for parte in conteudo:
        if parte.get("type") != "tool":
            continue
        if parte.get("name") == "todowrite":
            yield (parte.get("state") or {}).get("input") or {}
        internas = ((parte.get("state") or {}).get("metadata") or {}).get("toolCalls") or []
        if any(c.get("tool") == "todowrite" for c in internas):
            codigo = ((parte.get("state") or {}).get("input") or {}).get("code", "")
            yield {"code": codigo}


def ultima_lista(cx, desde, ate):
    ultimas = {}
    for sid, dados in cx.execute(
        "select session_id, data from session_message where type='assistant' "
        "and time_created >= ? and time_created < ? and data like '%todowrite%' order by session_id, seq",
        (desde, ate),
    ):
        for entrada in chamadas_todowrite(json.loads(dados).get("content", [])):
            ultimas[sid] = entrada
    return ultimas


def aberta(sid, entrada, kv):
    if "todos" in entrada:
        return any(i.get("status") in ABERTOS for i in entrada["todos"])
    # Code Mode: o estado gravado pelo todo-compat é o último envio da sessão
    return any(i.get("status") in ABERTOS for i in kv.get(sid, []))


def injecoes(desde, ate):
    if not os.path.exists(LOG):
        return 0, 0
    eventos = []
    for linha in open(LOG, encoding="utf-8", errors="replace"):
        m = re.match(r"(\S+) \[lista-estagnada\] (ses_\w+): (injecao|lista reescrita)", linha)
        if not m:
            continue
        quando = datetime.datetime.fromisoformat(m.group(1).replace("Z", "+00:00")).timestamp() * 1000
        if desde <= quando < ate:
            eventos.append((m.group(2), m.group(3)))
    total = respondidas = 0
    pendente = {}
    for sid, tipo in eventos:
        if tipo == "injecao":
            total += 1
            pendente[sid] = True
        elif pendente.pop(sid, False):
            respondidas += 1
    return total, respondidas


def main():
    desde_dia = sys.argv[1] if len(sys.argv) > 1 else "2026-10-14"
    ate_dia = sys.argv[2] if len(sys.argv) > 2 else "2026-10-20"
    desde, ate = ms(desde_dia), ms(ate_dia)
    cx = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    kv = {
        chave.split("session/", 1)[1]: json.loads(valor)
        for chave, valor in cx.execute("select key, value from kv where key like '%local.todo-compat%' or key like '%session/ses_%'")
        if "session/" in chave
    }
    ultimas = ultima_lista(cx, desde, ate)
    abertas = sum(aberta(sid, entrada, kv) for sid, entrada in ultimas.items())
    total = len(ultimas)
    taxa = f"{abertas / total:.0%}" if total else "—"
    print(f"{desde_dia}..{ate_dia}: {abertas}/{total} sessões terminam com lista aberta ({taxa})")
    inj, resp = injecoes(desde, ate)
    print(f"injeções do lista-estagnada: {inj}; seguidas de reescrita da lista: {resp}")


if __name__ == "__main__":
    main()
