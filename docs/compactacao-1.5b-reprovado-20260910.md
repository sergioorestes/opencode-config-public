# O 1.5B NÃO substitui o 9B na compactação — 2026-09-10

Pergunta: o `qwen25-coder-15b-cpu` (qwen2.5-coder 1.5B, CPU) pode assumir a
compactação no lugar do `qwen35-9b`? O que sugeria que sim era o banco do
OpenCode: mediana de 39,1 s contra 1.122,4 s do 9B, 29x mais rápido.

REPROVADO nos três eixos. A comparação de 39 s contra 1.122 s era inválida.

## Por que a comparação era inválida

As compactações registradas não têm o mesmo tamanho. Do `opencode.db`:

| Modelo | n | Mediana | Entrada mediana | Saída mediana |
|---|---|---|---|---|
| qwen2.5-coder-1.5b-cpu | 66 | 39 s | 2.050 tokens | 468 |
| qwen25-coder-15b-cpu | 11 | 34 s | 1.286 tokens | 256 |
| qwen3.8-27b | 61 | 225 s | 7.129 tokens | 1.048 |
| qwen35-9b | 8 | 1.122 s | 21.727 tokens | 1.247 |

O 1.5B compactava sessões de ~2 mil tokens. O 9B compacta ~21,7 mil, dez vezes
mais. Os 39 s mediam outro trabalho, não o mesmo trabalho mais rápido.

## Medição direta, com carga do tamanho real

Prompt de ~26 mil tokens enviado ao `qwen25-coder-15b-cpu` pela API do Ollama,
com `num_ctx: 32768` e `num_predict: 1247` na requisição:

```
tempo total .... 475,8 s
prompt ......... 16.640 tokens em 459,2 s = 36,2 tok/s
geração ........   153 tokens em  13,5 s = 11,3 tok/s
```

**1. Não é mais rápido.** 36,2 tok/s de prefill contra os 44,1 tok/s que a bateria
mediu no 9B com 10 threads. Ser seis vezes menor não o torna mais rápido aqui; o
gargalo é banda de memória em CPU, não parâmetro.

**2. Truncou em silêncio.** Foram enviados ~26 mil tokens e ele leu 16.640 — o
MESMO número que o `conferir-config.sh` vinha reportando no aviso de truncamento.
O `num_ctx` por requisição NÃO sobrepôs o do Modelfile (16.384). Ou seja, para o
payload do 9B ele descartaria a maior parte da conversa sem erro nenhum.

**3. O resumo é inventado.** Trecho literal da saída:

> "A conversa acima foi realizada por um sistema de IA chamado <nome do sistema>, que é um
> modelo de IA desenvolvido pela Alibaba Cloud. (...) O sistema foi capaz de gerar
> SQL corretamente para cada caso de teste"

Nada disso estava no prompt. Ele também parou em 153 tokens com `num_predict` de
1.247. Um resumo assim entra na sessão como se fosse contexto verdadeiro.

## Corolário: o aviso de truncamento tem dono

O `conferir-config.sh` avisa há dias sobre prompt truncado no Ollama, com o pior
caso de 18.031 tokens virando 4.352. Esta medição reproduz o mecanismo com o
número exato (16.640) e mostra que o `num_ctx` por requisição não é escapatória —
quem manda é o Modelfile. Enquanto o `small_model` for este 1.5B e receber
payload acima de ~16 mil tokens, a perda é silenciosa.
