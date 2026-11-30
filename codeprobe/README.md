# codeprobe — a construção de código degradou?

Bateria de 10 tarefas de C# que o modelo local escreve e o **dotnet 10 compila de
verdade**. Existe porque "o modelo piorou" é impressão, e impressão não decide troca de
quant, de sampler ou de modelo.

## Por que compilar, e não pontuar a olho

O critério principal é objetivo: **o arquivo compila?** Um segundo critério, por regex,
confere se o recurso PEDIDO foi usado — sem ele o modelo passa escrevendo o dialeto
antigo (`TypeVar`/`List<T>` em vez de PEP 695; propriedade clássica em vez de `field`),
que compila e mesmo assim é a regressão que se queria pegar.

As duas colunas medem coisas diferentes e as duas importam.

## Uso

    # com o llama-server no ar em :8009
    python3 rodar.py <rotulo>

Grava `resultado-<rotulo>.json` com código, erros de compilação e tempo por tarefa.
`temperature 0` e `seed 42`, então corridas do mesmo modelo são comparáveis entre si.

## O que já foi medido

| rótulo | compila | usa o recurso |
|---|---|---|
| `q4-atual` (UD-Q4_K_XL, em produção) | 8/10 | 8/10 |
| `q3-teste` (UD-Q3_K_XL, 2026-08-28)  | 9/10 | 8/10 |

O Q3 **não degradou a construção de código** — mesmas falhas nos mesmos lugares
(`switch_pattern` não compila nos dois; `field_keyword` e `generico_constraint` fogem
para o dialeto antigo nos dois) e 5 das 10 saídas byte-idênticas. Ele foi rejeitado por
VELOCIDADE (-37% de geração), não por qualidade. Ver o cabeçalho do `llama-launcher.sh`.

## Limites, para não extrapolar

São 10 tarefas CURTAS e autocontidas. Isto **não** mede raciocínio de múltiplos passos,
uso de ferramenta, edição de código existente nem coerência em arquivo longo — que é a
maior parte do trabalho agêntico real. Passar aqui é evidência de que a construção
básica sobreviveu, não aprovação para trocar o modelo.

Uma diferença de 1 tarefa é RUÍDO: cada tarefa roda uma vez.
