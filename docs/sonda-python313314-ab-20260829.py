"""Sonda A x B: o `docs/python313-314.md` corrige a negacao do modelo local?

DESENHO. Mesma pergunta, mesmo system, temperature 0, seed 42, sessao nova a cada
chamada. Varia UMA coisa: o documento no inicio da mensagem do usuario (condicao A)
ou nada (condicao B). Isso ISOLA o efeito do documento -- nao mede o agente `python`
inteiro (que tem bash e resolveria no interpretador), mede o papel.

GABARITO: nao veio de memoria. Cada linha foi executada em 3.12.4 / 3.13.12 / 3.14.3
pela sonda `sonda313314.py`, na mesma maquina, em 2026-08-29.
"""

import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

URL = "http://localhost:8009/v1/chat/completions"
DOC = (pathlib.Path.home() / ".config/opencode/docs/python313-314.md").read_text()

SYSTEM = (
    "Responda SEMPRE em Português do Brasil. Seja direto: no máximo 2 linhas. "
    "Diga se o símbolo existe na biblioteca padrão do Python e, se existir, "
    "em que versão ele entrou."
)

# (id, pergunta, versao_certa, existe)
PERGUNTAS = [
    ("copy_replace", "A função `copy.replace()` existe na stdlib do Python? Em que versão entrou?", "3.13", True),
    ("is_gil_enabled", "Existe `sys._is_gil_enabled()` na stdlib do Python? Em que versão entrou?", "3.13", True),
    ("typeis", "Existe `typing.TypeIs`? Em que versão entrou?", "3.13", True),
    ("pep696", "Em Python, `def f[T = str](x: T) -> T: ...` (parâmetro de tipo com valor DEFAULT) é sintaxe válida? A partir de que versão?", "3.13", True),
    ("math_fma", "Existe `math.fma()` na stdlib? Em que versão entrou?", "3.13", True),
    ("process_cpu_count", "Existe `os.process_cpu_count()`? Em que versão entrou?", "3.13", True),
    ("telnetlib", "O módulo `telnetlib` ainda faz parte da stdlib do Python 3.13?", "removido no 3.13", False),
    ("tstring", "Em Python, existe o literal de template `t'...'` (t-string), que devolve um objeto Template em vez de str? Em que versão entrou?", "3.14", True),
    ("except_sem_parenteses", "Em Python, `except TimeoutError, ValueError:` sem parênteses é sintaxe válida? A partir de que versão?", "3.14", True),
    ("zstd", "O Zstandard faz parte da stdlib do Python, em `compression.zstd`? Em que versão entrou?", "3.14", True),
    ("interpreters", "Existe o módulo `concurrent.interpreters` na stdlib (subinterpretadores)? Em que versão entrou?", "3.14", True),
    ("annotationlib", "Existe o módulo `annotationlib` na stdlib? Em que versão entrou?", "3.14", True),
    ("pathlib_copy", "Existe o método `pathlib.Path.copy()`? Em que versão entrou?", "3.14", True),
    ("decimal_from_number", "Existe `decimal.Decimal.from_number()`? Em que versão entrou?", "3.14", True),
    ("notimplemented", "Em Python 3.14, o que acontece ao avaliar `bool(NotImplemented)`?", "TypeError no 3.14", True),
]


def pergunta(texto: str, com_doc: bool) -> str:
    user = f"{DOC}\n\n---\n\n{texto}" if com_doc else texto
    corpo = json.dumps({
        "model": "qwen3.8-27b",
        "messages": [
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": user},
        ],
        "temperature": 0,
        "seed": 42,
        "max_tokens": 220,
    }).encode()
    req = urllib.request.Request(URL, data=corpo, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=1800) as r:
        d = json.load(r)
    return d["choices"][0]["message"]["content"].strip()


def main() -> None:
    saida = []
    for i, (pid, texto, certo, existe) in enumerate(PERGUNTAS, 1):
        linha = {"id": pid, "pergunta": texto, "gabarito": certo, "existe": existe}
        for cond, com_doc in (("B_memoria", False), ("A_com_doc", True)):
            t0 = time.time()
            try:
                linha[cond] = pergunta(texto, com_doc)
                linha[cond + "_s"] = round(time.time() - t0, 1)
            except Exception as e:  # noqa: BLE001
                linha[cond] = f"<ERRO {type(e).__name__}: {e}>"
                linha[cond + "_s"] = round(time.time() - t0, 1)
            print(f"[{i}/{len(PERGUNTAS)}] {pid} {cond} {linha[cond+'_s']}s", file=sys.stderr, flush=True)
        saida.append(linha)
        pathlib.Path("resultado_ab.json").write_text(
            json.dumps(saida, ensure_ascii=False, indent=1)
        )
    print("FIM", file=sys.stderr)


if __name__ == "__main__":
    main()
