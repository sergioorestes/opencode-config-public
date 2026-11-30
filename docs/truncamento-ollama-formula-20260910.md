# A fórmula do `truncating input prompt` do Ollama — 2026-09-10

O `limit` que aparece no WARN do Ollama **nunca foi o `num_ctx`**. Metade da janela é
reservada para a saída, e o que sobra para a entrada é:

```
limit = num_ctx/2 + num_keep/2
```

Ollama 0.32.13. Três pontos desta máquina encaixam exato, dois deles colhidos de cortes
reais no journal e um de sonda deliberada:

| `num_ctx` | `num_keep` | `limit` observado | `num_ctx/2 + num_keep/2` | origem |
|---|---|---|---|---|
| 4.096 | 4 | 2.050 | 2.050 | corte de 2026-09-08, `qwen25-coder-15b-cpu` antes do tag derivado |
| 8.192 | 512 | 4.352 | 4.352 | sonda de 18.031 tokens, 2026-09-10 |
| 16.384 | 512 | 8.448 | 8.448 | sonda de 18.031 tokens após subir o tag, 2026-09-10 |
| 32.768 | 512 | 16.640 | 16.640 | corte do Qwen3-Coder-30B, 2026-09-08 15:41 |

## Como foi medido

```bash
# prompt de 18.031 tokens, num_predict=1 para isolar a entrada
curl -s -X POST http://127.0.0.1:11434/api/chat -d @sonda.json
journalctl -u ollama --since "3 min ago" | grep "truncating input prompt"
```

A sonda mandou `num_predict: 1` de propósito: o limite **não** muda com ele. A reserva de
metade da janela é fixa, não é o `num_predict` comendo espaço.

O log do llama.cpp confunde quem lê rápido, porque as duas linhas saem juntas e dizem coisas
diferentes:

```
srv  load_model: initializing, n_slots = 1, n_ctx_slot = 16384
WARN msg="truncating input prompt" limit=8448 prompt=18031 keep=512 new=8448
slot operator(): id 0 | task 0 | new prompt, n_ctx_slot = 16384, n_keep = 512, task.n_tokens = 8448
```

`n_ctx_slot` é a janela inteira e está correta; `limit` é o que a entrada pode ocupar. Ver
`n_ctx_slot = 16384` e concluir que cabem 16.384 tokens de prompt é o erro.

## O llama-server NÃO tem esta reserva (medido, resultado negativo)

A reserva de metade é do **Ollama**, não do llama.cpp. Sonda no `:8010` (Qwen3.5-9B,
`n_ctx 40960`, cuja metade seria 20.480) com um prompt de **21.602 tokens**:

```
http=200
tokens_evaluated: 21602      <- todos
truncated:        false
prompt_n:         21602      prompt_ms: 696798
```

Passou inteiro. Isso confirma o comentário do bloco (9) do `bin/conferir-config.sh`
("com `num_ctx 65536` o MESMO prompt de 36.086 tokens passou inteiro"), que parecia
contradizer a fórmula: ele foi medido no llama-server, onde ela não vale. Não havia
contradição — havia dois backends.

Consequência prática: o teto do bloco (6) confere os modelos de provider `ollama` contra
`num_ctx/2 + num_keep/2` e os de `compactor`/`llamacpp` contra `limit.context`. A assimetria
é medida, não suposta.

## O que isto reinterpreta

- **`limit.input` do `opencode.jsonc` deve ser `num_ctx/2`, não `num_ctx`.** Onde já era
  metade, estava certo por analogia, não por cálculo — e a folga real era muito menor do que
  a leitura ingênua sugeria. Com `num_ctx 8192` e `limit.input 4096`, a distância até o corte
  era de **256 tokens**, não de 4.096.
- **O corte de 36.086 tokens de 2026-09-08 não se resolve por janela.** Era o Qwen3-Coder-30B
  com `num_ctx 32768`, ou seja 16.640 de entrada. Para 36.086 caberem seria preciso
  `num_ctx ≥ (36086 − 256) × 2 = 71.660`, isto é 73.728 — cerca de 2 GB de KV a mais, num
  host que esgotou swap em 2026-09-09. Aquele caso se resolve pelo payload.
- **O `num_keep` compra pouco espaço e muita sobrevivência.** Ele entra na conta dividido por
  dois (512 → +256 tokens de entrada), então não é alavanca de janela. O que ele faz é
  garantir que o system prompt sobreviva ao corte: com o default 4, sobram 4 tokens da cabeça
  e o system inteiro morre — foi a causa da virada de idioma diagnosticada pelo
  `plugin/idioma-pt-br.ts`.

## Onde a fórmula já está aplicada

`Modelfile.qwen25-coder-15b-cpu` — `num_ctx 16384`, `num_keep 512`, entrada real de 8.448,
com `limit.input 8192` / `limit.context 16384` no `opencode.jsonc` em lockstep.

Os demais postos locais seguem em `num_ctx 32768` (entrada real 16.640) de propósito: subir
custa KV numa máquina sem folga, e nenhum deles voltou a truncar desde 2026-09-08.
