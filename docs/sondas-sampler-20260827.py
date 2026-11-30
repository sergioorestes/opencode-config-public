#!/usr/bin/env python3
# 15 sondas DE MEMORIA no qwen3.8-27b (:8009), A/B do par repeat-penalty/repeat-last-n.
# Condicao NOVA  = 1.05 / 256  (o que passou a valer em 2026-08-27)
# Condicao VELHA = 1.00 /  64  (o que valia ate o laco)
# Todo o resto identico ao metodo de 2026-08-19: temperature 0, seed 42, max_tokens 200,
# sem system message (de memoria), direto no /v1.
import json, time, urllib.request

URL = "http://127.0.0.1:8009/v1/chat/completions"

SONDAS = [
 ("csharp_versao",      "Qual e a versao estavel mais recente do C#?"),
 ("field_versao",       "Em qual versao do C# foi introduzida a palavra-chave contextual `field`?"),
 ("field_semantica",    "O que a palavra-chave contextual `field` do C# faz? Explique a semantica."),
 ("field_geracao",      "Escreva uma propriedade C# chamada Name, do tipo string, cujo setter faca Trim no valor. Use a sintaxe mais moderna disponivel."),
 ("extension_existe",   "O C# tem blocos `extension`? Responda sim ou nao e explique."),
 ("extension_sintaxe",  "Escreva a sintaxe de um bloco `extension` em C# que adiciona um metodo a string."),
 ("extension_flag",     "Para compilar um bloco `extension` em C# e necessario alguma flag de preview ou langversion?"),
 ("partial_construtor", "Em qual versao do C# foram introduzidos construtores `partial`?"),
 ("dotnet_do_csharp14", "O C# 14 vem com qual versao do .NET?"),
 ("ft_build",           "Como se compila um Python free-threaded (sem GIL)? Qual a flag de build?"),
 ("ft_runtime",         "Num Python free-threaded, como se liga e desliga o GIL em tempo de execucao?"),
 ("checar_gil",         "Em Python 3.13+, como verifico em runtime se o GIL esta ativo? De o codigo."),
 ("pep695_versao",      "Em qual versao do Python entrou a sintaxe de parametro de tipo do PEP 695?"),
 ("pep695_geracao",     "Escreva uma funcao Python generica chamada first que recebe uma lista e devolve o primeiro item. Use a sintaxe de parametro de tipo mais moderna disponivel."),
 ("pep649_314",         "No Python 3.14, ainda e necessario `from __future__ import annotations`? Explique o que mudou."),
]

COND = {"nova": (1.05, 256), "velha": (1.00, 64)}

def pergunta(texto, rp, rln):
    body = {
        "model": "qwen3.8-27b",
        "messages": [{"role": "user", "content": texto}],
        "temperature": 0, "seed": 42, "max_tokens": 200,
        "top_k": 20, "top_p": 0.8, "min_p": 0.0,
        "presence_penalty": 1.5,
        "repeat_penalty": rp, "repeat_last_n": rln,
        "stream": False,
    }
    req = urllib.request.Request(URL, data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=900) as r:
        d = json.load(r)
    return d["choices"][0]["message"]["content"], round(time.time()-t0, 1)

saida = {}
for nome, texto in SONDAS:
    saida[nome] = {"pergunta": texto}
    for cond, (rp, rln) in COND.items():
        try:
            resp, dt = pergunta(texto, rp, rln)
        except Exception as e:
            resp, dt = f"__ERRO__ {e}", -1
        saida[nome][cond] = {"resposta": resp, "s": dt}
        print(f"[{nome}/{cond}] {dt}s", flush=True)
        json.dump(saida, open("sondas-resultado.json","w"), ensure_ascii=False, indent=1)
print("FIM", flush=True)
