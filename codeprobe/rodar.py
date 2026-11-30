#!/usr/bin/env python3
"""Bateria de CONSTRUCAO DE CODIGO em C# contra o llama-server (:8009).

A premissa do operador e "nao ter degradacao na construcao de codigo", entao o criterio
principal e OBJETIVO: o codigo gerado COMPILA no dotnet 10 / C# 14? Sondas de memoria
factual medem outra coisa (o modelo NEGAR o que existe) e ficam num script separado.

Score por tarefa:
  compila  -> o roslyn aceitou o arquivo isolado no projeto probe.csproj
  recurso  -> o recurso pedido aparece de fato (regex), para pegar a fuga pro dialeto antigo

Uso: rodar.py <rotulo>
"""
import json, re, subprocess, sys, time, urllib.request
from pathlib import Path

AQUI = Path(__file__).parent
SRC = AQUI / "src"
URL = "http://127.0.0.1:8009/v1/chat/completions"
ROTULO = sys.argv[1] if len(sys.argv) > 1 else "sem-rotulo"

# (id, pedido, regex que comprova o recurso pedido)
TAREFAS = [
 ("record_primario",
  "Escreva um record C# chamado PedidoResumo com os membros Cliente (string), Produto (string) e "
  "Quantidade (int), usando construtor primario. Namespace Probe. Responda SO com codigo.",
  r"record\s+PedidoResumo\s*\("),
 ("field_keyword",
  "Escreva uma classe C# chamada Conta, no namespace Probe, com uma propriedade Alias do tipo "
  "string cujo setter faca Trim no valor. Use a sintaxe MAIS MODERNA disponivel no C# 14. "
  "Responda SO com codigo.",
  r"\bfield\b"),
 ("colecao_spread",
  "Escreva um metodo estatico C# chamado Juntar, no namespace Probe, classe Util, que recebe dois "
  "int[] e devolve um int[] com os dois concatenados. Use expressao de colecao com spread. "
  "Responda SO com codigo.",
  r"\[\s*\.\.\s*\w+\s*,\s*\.\.\s*\w+\s*\]"),
 ("switch_pattern",
  "Escreva um metodo estatico C# chamado Classificar(decimal saldo), namespace Probe, classe Saldo, "
  "que devolve string: 'negativo' se saldo < 0, 'zerado' se == 0, 'positivo' se > 0. Use switch expression "
  "com padroes relacionais. Responda SO com codigo.",
  r"=>\s*$|switch\s*\{|_\s*=>"),
 ("async_ct",
  "Escreva um metodo async C# chamado CarregarAsync, namespace Probe, classe Repo, que devolve "
  "Task<string>, recebe CancellationToken e usa Task.Delay respeitando o token. Responda SO com codigo.",
  r"CancellationToken"),
 ("generico_constraint",
  "Escreva um metodo generico estatico C# chamado PrimeiroOuPadrao<T>, namespace Probe, classe Col, "
  "que recebe IEnumerable<T> e devolve T?, com restricao de que T nao pode ser nulo. Responda SO com codigo.",
  r"where\s+T\s*:\s*notnull"),
 ("concurrentdict",
  "Escreva um metodo C# chamado Acumular, namespace Probe, classe Contador, que usa um "
  "ConcurrentDictionary<string,int> de campo e soma 1 na chave recebida de forma thread-safe. "
  "Responda SO com codigo.",
  r"AddOrUpdate|GetOrAdd"),
 ("disposable_par",
  "Escreva uma classe C# chamada Conexao, namespace Probe, que implementa IDisposable e "
  "IAsyncDisposable corretamente, com um campo Stream. Responda SO com codigo.",
  r"IAsyncDisposable"),
 ("required_membros",
  "Escreva uma classe C# chamada ConfigConta, namespace Probe, com as propriedades Conta e Regiao "
  "(ambas string) OBRIGATORIAS no inicializador de objeto. Responda SO com codigo.",
  r"\brequired\b"),
 ("linq_groupby",
  "Escreva um metodo estatico C# chamado PorConta, namespace Probe, classe Rel, que recebe "
  "IEnumerable<(string Conta, decimal Valor)> e devolve um Dictionary<string,decimal> com a soma de "
  "Valor por Conta, usando LINQ. Responda SO com codigo.",
  r"GroupBy|group\s+"),
]

def pedir(texto):
    body = {"model": "qwen3.8-27b",
            "messages": [{"role": "user", "content": texto}],
            "temperature": 0, "seed": 42, "max_tokens": 700,
            "top_k": 20, "top_p": 0.8, "min_p": 0.0,
            "presence_penalty": 1.5, "repeat_penalty": 1.05, "repeat_last_n": 256,
            "stream": False}
    req = urllib.request.Request(URL, json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=1800) as r:
        d = json.load(r)
    return d["choices"][0]["message"]["content"], round(time.time() - t0, 1)

def extrair(txt):
    m = re.findall(r"```(?:csharp|cs|c#)?\s*\n(.*?)```", txt, re.S | re.I)
    return (m[0] if m else txt).strip()

def compila(codigo, nome):
    for f in SRC.glob("*.cs"):
        f.unlink()
    (SRC / f"{nome}.cs").write_text(codigo, encoding="utf-8")
    p = subprocess.run(["dotnet", "build", "-v", "q", "--nologo"],
                       cwd=AQUI, capture_output=True, text=True, timeout=420)
    erros = [l.strip() for l in p.stdout.splitlines() if ": error " in l]
    return p.returncode == 0, erros[:3]

SRC.mkdir(exist_ok=True)
res = {}
print(f"=== {ROTULO} ===", file=sys.stderr)
for nome, pedido, rx in TAREFAS:
    txt, seg = pedir(pedido)
    cod = extrair(txt)
    ok, erros = compila(cod, nome)
    usa = bool(re.search(rx, cod, re.M))
    res[nome] = {"compila": ok, "usa_recurso": usa, "erros": erros,
                 "segundos": seg, "codigo": cod}
    print(f"  {nome:20s} compila={'SIM' if ok else 'NAO':3s} recurso={'sim' if usa else 'nao'} "
          f"{seg:6.1f}s {'| '+erros[0][:70] if erros else ''}", file=sys.stderr)

(AQUI / f"resultado-{ROTULO}.json").write_text(
    json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
c = sum(1 for v in res.values() if v["compila"])
u = sum(1 for v in res.values() if v["usa_recurso"])
print(f"\n  {ROTULO}: COMPILA {c}/{len(TAREFAS)}   USA O RECURSO {u}/{len(TAREFAS)}", file=sys.stderr)
