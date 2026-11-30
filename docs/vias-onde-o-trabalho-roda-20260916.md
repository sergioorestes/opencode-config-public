# Onde o trabalho roda — 30 dias medidos (2026-09-16)

Este arquivo NÃO decide nada. Ele põe os números na mesa para a decisão que o
`llama-launcher.sh` já nomeia e não resolve: *"a alavanca de TEMPO desta máquina não é a
compactação, é qual via recebe o trabalho"*.

Fonte: `~/.local/share/opencode/opencode.db`, mensagens de assistente dos últimos 30 dias,
agrupadas por `providerID/modelID`. `horas` é parede (`time.completed - time.created`), então
inclui espera de fila e não é tempo puro de geração — serve para comparar vias entre si, não
para auditar o modelo.

| modelo | turnos | horas | tok/s de saída | abortos | custo US$ |
|---|---|---|---|---|---|
| `llamacpp/qwen3.8-27b` | 12.497 | **175,9** | 2,6 | 84 | 0 |
| `anthropic/claude-opus-5` | 2.671 | 52,4 | 6,8 | 11 | 290,31 |
| `openai/gpt-5.6-sol` | 1.143 | 7,6 | 10,7 | 8 | 0 (assinatura) |
| `anthropic/claude-sonnet-5` | 461 | 1,7 | 35,8 | 0 | 24,74 |
| `anthropic/claude-haiku-4-5` | 302 | 26,5 | 5,5 | 2 | 6,52 |
| `compactor/qwen35-9b` | 55 | 18,3 | 0,9 | 2 | 0 |

## Três leituras, e nenhuma delas manda trocar de via

**1. O 27B consome 175,9 horas de parede em 30 dias — 5,9 h por dia.** É 3,4× o tempo do
Opus, para 4,7× mais turnos, a 2,6 tok/s contra 6,8. O Sonnet, nas poucas vezes em que
apareceu, entregou 35,8 tok/s: 13,8× o 27B. Isso não diz que a via local está errada; diz
quanto ela custa em relógio, que é a moeda que o comentário do launcher chama de alavanca.

**2. As 18,3 horas do `compactor/qwen35-9b` são espera pura.** São 55 compactações a 0,9
tok/s efetivos, e a sessão fica parada nelas. O portão de threads consertado em 16/09 deve
derrubar isso para perto da metade nas sessões em que o 27B está ocioso — o
`bin/veredito-compactacao.sh` passa a registrar cada uma, então em 30 dias haverá número
novo para comparar com esta linha. **Não conclua antes disso.**

**3. Os abortos são baixos em toda parte (0,4% a 0,8%).** Isto CORRIGE uma leitura anterior
desta casa: o número de 43 abortos do 27B contra 6 do Opus, citado no `llama-launcher.sh`,
vira 84 contra 11 numa janela maior — mas como proporção dos turnos é 0,7% contra 0,4%, ou
seja a mesma ordem. "A espera está sendo abandonada no Esc" é verdade em números absolutos e
some quando normalizado. Quem decidir pela via paga não deve usar este argumento.

## O que a tabela não responde

- **Qualidade por turno.** Um turno do Opus e um do 27B não são a mesma unidade de trabalho;
  o banco não mede quantos turnos foram desperdiçados relendo, replanejando ou consertando.
  O `guarda-recontexto.ts` mede o primo disso (compactações sem escrita) e é por ali que a
  comparação honesta passaria.
- **Custo de oportunidade do operador.** US$ 290 em 30 dias de Opus contra 175,9 horas de
  máquina no 27B só vira decisão quando se atribui valor à hora de espera.
- **Vias mistas.** `--agent typescript` roda local, mas o alias fixa o modelo primário no
  Opus desde 16/09: a fatia local tende a cair sozinha nos próximos 30 dias, e esta tabela
  precisa ser refeita depois disso para não comparar regimes diferentes.

## Como refazer

```bash
bun run bin/medir-vias.ts 30     # ou a janela que interessar
```

O script é o mesmo que produziu a tabela acima, e fica versionado justamente porque este
número envelhece: com o alias fixando Opus desde 16/09, a fatia local cai sozinha.
