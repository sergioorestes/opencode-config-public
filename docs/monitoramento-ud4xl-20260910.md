# Monitoramento do `ud4xl` (Qwen3.8-27B) — 2026-09-10

Sessão de observação do `llama-server` do perfil `ud4xl` enquanto o terminal do
opencode (`opencode --agent python`, PID 16649) o consumia. O processo observado
foi o PID 20562, na porta 8009, servindo o `Qwen3.8-27B-UD-Q4_K_XL.gguf`.

Nada foi alterado na configuração. Este documento só registra o que foi medido e
quais melhorias continuam abertas.

## Como foi medido

Amostragem a cada 5 s por ~5 min (56 amostras) de CPU do processo, utilização e
memória da GPU, clock e razões de throttle, além do estado do slot via
`/slots`. As amostras brutas estão em `amostras-ud4xl-20260910.csv`. Os números
de vazão vêm das linhas `print_timing` do log do servidor, recortadas apenas para
a execução atual, que começou às 20:27.

O `--metrics` não está ligado, então `/metrics` responde vazio. Toda a vazão foi
lida do log.

## O que o processo entregou

| Métrica | Valor |
|---|---|
| Geração (mediana de 8 requisições) | 5,8 tok/s |
| Geração (faixa) | 5,2 a 6,1 tok/s |
| Prefill (mediana por requisição) | 103 tok/s |
| Aceitação do draft MTP (média) | 0,844 |
| Comprimento médio do draft aceito | ~2,7 tokens |
| Reuso de prompt por similaridade LCP | 8 de 8 requisições |

A configuração em execução confere byte a byte com o `ud4xl_args()` do
`llama-launcher.sh`. Não há defasagem entre o que o script define e o que subiu.

## Onde está o gargalo

O limite é térmico, na CPU, e a sessão reproduziu isso de três formas
independentes.

O pacote fica cravado em 100 °C durante a geração, que é o `Tjmax` e também o
valor de `high` e `crit` reportados pelo `sensors`. As duas ventoinhas giram
acima do máximo nominal, 3614 RPM contra 3600 e 4184 contra 3900. Os P-cores
rodam entre 3,3 e 3,5 GHz, contra 4,6 a 4,7 GHz de máximo. Os contadores de
throttle do pacote estão entre 26 mil e 28 mil eventos.

O prefill de um único prompt de 27 mil tokens decaiu de forma monotônica dentro
da própria requisição, de 321 tok/s no primeiro bloco para 299 tok/s no último,
ao longo de 90 s. ATENÇÃO: a atribuição desses 7% à temperatura está ERRADA e foi
corrigida na seção "O decaimento dentro da requisição não é térmico", no fim deste
documento. O contexto cresce junto, e o log não separa as duas causas.

Quando o modelo parou de gerar, o pacote caiu de 100 °C para 62 °C em cerca de
20 s. A recuperação térmica é rápida; o problema é que a carga contínua não a
permite.

A GPU não é o gargalo. A utilização mediana ficou em 18%, com as razões de
throttle alternando entre `GpuIdle` e `SwPowerCap`. Dos 8192 MiB, 6636 MiB são do
`ud4xl` e o total em uso é 7152 MiB, sobrando pouco menos de 1 GiB.

## Melhorias possíveis

**Refrigeração física.** Continua sendo a única alavanca de primeira ordem, e a
sessão reforça o que o `llama-launcher.sh` já concluiu na seção térmica. O ganho
disponível tem tamanho medido: 7% dentro de uma requisição de prefill longo, mais
a diferença entre os 3,3 GHz observados e os 4,6 GHz nominais dos P-cores.

**Espaçar turnos agênticos longos.** Como o resfriamento de 100 °C para 62 °C
leva ~20 s, uma pausa curta antes de um prefill grande devolve a faixa alta da
janela, os 321 tok/s em vez dos 299 tok/s. Vale como experimento barato, com o
cuidado de que a pausa em si custa tempo de parede e pode não compensar.

**Fechar a medição de disputa de CPU.** O `llama-launcher.sh` deixa isto
explicitamente como próximo passo com medição, e a sessão de hoje não fecha a
questão: o compactador da porta 8010 estava fora do ar, então o `ud4xl` teve a
máquina quase só para si. Ele sustentou de 970% a 1075% de CPU na geração, com
pico de 1500% no início do prefill, enquanto o opencode ficou entre 27% e 63%. A
soma nominal de `-t 12` do `ud4xl` com `-t 10` do compactador dá 22 threads numa
máquina de 20, mas isso só aperta quando os dois servem ao mesmo tempo. A medição
que falta é essa, com o compactador no ar.

**Ligar `--metrics`.** O servidor sobe sem ele, então qualquer monitoramento
futuro precisa reparsear o log. É custo de observabilidade, não de desempenho, e
tornaria medições como esta repetíveis sem recorte manual de log.

## O que NÃO reabrir

O `llama-launcher.sh` já mediu e reprovou, com bateria pareada e temperatura
inicial equalizada, três caminhos que parecem óbvios diante dos números acima.
Subir `-ngl` para gastar a VRAM que sobra regride sozinho. Fixar 6 threads nos
P-cores com afinidade fica dentro do ruído contra `-t 12` sem pinagem. Reduzir o
quant foi apagado depois da conclusão térmica. A razão comum é a mesma: a CPU
throttla até segurar os 100 °C seja qual for o arranjo, então menos ou mais
trabalho por thread termina na mesma temperatura.

## Dimensionamento da disputa de CPU, pelos logs — 2026-09-10, sem carga

Feito enquanto o `ud4xl` seguia servindo, só com leitura de log e do journal.
Nada foi subido nem reiniciado para esta parte.

### O que o compactador custa por chamada

O `llama-server-compactor.log` cobre as 11 subidas de hoje. As 13 requisições que
ele atendeu somam 148,7 min de trabalho, decompostos em 102,1 min de prefill e
46,6 min de geração. A soma bate exatamente com o `total time` que o próprio
servidor reporta.

| Métrica | Valor |
|---|---|
| Chamadas no dia | 13 |
| Tempo total computando | 148,7 min |
| Mediana por chamada | 11,6 min |
| Maior chamada | 24,0 min |

A maior chamada foi conferida contra o relógio do próprio log: ela termina em
`24.11` de execução, ou seja, ocupou a subida inteira. Não é soma inflada.

As taxas do compactador nessa chamada foram 34,2 tok/s de prefill (26.263 tokens
em 766 s) e 3,63 tok/s de geração. Ele roda com `-ngl 0`, inteiramente em CPU.

### Por que isso muda a pergunta

A nota deste arquivo descreve o compactador como chamado uma vez a cada 44 a 68
turnos, o que sugere evento raro. Em contagem, é. Em tempo de CPU, não: são
blocos longos, de 11 a 24 min, somando ~15% do dia útil de hoje. Enquanto um
deles roda, o `ud4xl` divide a máquina com um segundo processo que também é
CPU-bound por construção, e os dois pedem juntos 22 threads de geração ou 40 de
prefill numa máquina de 20.

Isso não mede o dano — segue valendo a bateria pareada que a pendência pede. O
que muda é a prioridade: não é um blip a ser descartado por ser raro.

### Limite de método, para não reaproveitar número errado

Tentei somar o tempo ocupado do `ud4xl` pelo mesmo caminho e o resultado é
INVÁLIDO: dá 6.166 min num log que cobre 5.760 min de relógio. A causa é a
especulação MTP, que cria tarefas filhas (`is_child`), e cada uma emite o seu
`print_timing` — as janelas se sobrepõem e a soma conta duas vezes. O compactador
não sofre disso porque sobe com `--spec-type none`, e o log confirma: zero linhas
com `is_child = 1`.

Do lado do `ud4xl`, só as TAXAS são seguras de agregar, não as durações. Foi o que
a primeira parte deste documento usou.

## Espaçar turnos: o log NÃO sustenta o ganho — 2026-09-10, sem carga

Mesma abordagem do item anterior: só leitura do `llama-server-ud4xl.log`, com o
servidor em uso normal. A pergunta era se uma requisição que começa depois de uma
folga rende mais que uma disparada em sequência, que é a premissa da sugestão de
espaçar turnos agênticos.

Foram 10.008 requisições com pausa anterior medida e taxas completas, tomando o
`launch_slot_` com `is_child = 0` como início e o `release` como fim. Só as
TAXAS foram agregadas; as durações continuam inválidas pelo motivo da seção
anterior.

### Primeiro corte, sem controle

| Pausa antes | n | Geração mediana | Prompt mediano |
|---|---|---|---|
| 0-10 s | 9107 | 5,40 tok/s | 296 tokens |
| 10-30 s | 346 | 5,64 tok/s | 356 tokens |
| 30-60 s | 273 | 5,83 tok/s | 2224 tokens |
| 60-300 s | 156 | 5,78 tok/s | 106 tokens |
| > 300 s | 126 | 5,94 tok/s | 1028 tokens |

Parece uma escada de +10%. Mas o tamanho do prompt varia de 106 a 2224 tokens
entre as faixas, e o KV maior sozinho já mexe na taxa de decodificação. A escada
não é comparável como está.

### Com o tamanho controlado, o ganho encolhe

Filtrando para geração de pelo menos 80 tokens (para a taxa estabilizar) e prompt
entre 200 e 1500 tokens, sobram 1.866 requisições com prompt mediano praticamente
igual entre as faixas. Intervalo de confiança por bootstrap de 2.000 reamostragens:

| Pausa antes | n | Geração mediana | IC 95% | Prompt mediano |
|---|---|---|---|---|
| 0-10 s | 1798 | 5,35 tok/s | [5,30 – 5,41] | 521 tokens |
| 10-60 s | 57 | 5,57 tok/s | [5,37 – 5,70] | 546 tokens |
| > 60 s | 11 | — | amostra pequena demais | — |

O efeito cai de +10% para +4,1%, com os intervalos quase se tocando. Não é uma
diferença que sustente mudança de hábito, e é bem menor que os 7% de decaimento
que o prefill perde DENTRO de uma única requisição longa.

### Por que o log não consegue responder melhor

A pausa mediana entre requisições é ZERO e o p90 é 6 s: o uso agêntico dispara em
sequência quase sempre. As faixas longas existem, mas com 11 amostras acima de
60 s não há o que concluir, e essas amostras provavelmente diferem em espécie —
primeira volta de uma sessão, não só CPU mais fria.

CONCLUSÃO PRÁTICA: espaçar turnos fica como hipótese NÃO sustentada pelo
observacional. Se alguém quiser reabrir, tem de ser com bracket construído de
propósito, no molde da bateria de disputa de CPU, e não garimpando o log.

## O decaimento dentro da requisição não é térmico — correção, 2026-09-10

Esta seção CORRIGE a atribuição feita na seção "Onde está o gargalo". Lá eu disse
que o prefill caindo de 321 para 299 tok/s dentro de uma requisição acontecia "sem
que nada além da temperatura mudasse". É falso: o contexto cresce junto, e cada
bloco de prefill atende sobre um KV maior que o do bloco anterior. O custo por
bloco sobe por esse motivo sozinho, com a CPU em temperatura constante.

### O que o log mede, com o bloco parcial removido

As linhas `prompt processing` trazem valores CUMULATIVOS. Diferenciando blocos
consecutivos chega-se à taxa instantânea de cada bloco. O último bloco de cada
requisição é parcial e tem de ser descartado: mantê-lo produz uma queda mediana de
-85%, que é artefato de dividir poucos tokens por um intervalo com sobrecarga fixa.

Com 179 requisições que têm pelo menos cinco blocos cheios de 2048 tokens:

| Bloco | Taxa relativa ao bloco 1 |
|---|---|
| 1 | 100,0% |
| 2 | 99,2% |
| 3 | 98,4% |
| 4 | 97,4% |
| 5 | 96,4% |
| 6 | 95,5% |
| 7 | 94,6% |
| 8 | 94,1% |

São cerca de -0,8% por bloco, ou -6% ao longo de 16 mil tokens. O decaimento é
suave, monotônico e quase linear no índice do bloco, com pouca dispersão entre
requisições.

### Por que isso desfaz a atribuição térmica

Um efeito térmico dependeria da temperatura de partida e satura ao bater no
Tjmax. O que o log mostra é o oposto: uma curva praticamente igual em todas as
requisições, previsível pelo índice do bloco. Isso é a assinatura de uma causa
determinística, o KV crescendo, não de uma variável de ambiente.

Tentei separar as duas causas comparando requisições com pausa anterior longa
(CPU mais fria na partida) contra pausa curta, mas as faixas longas têm 13 e 14
amostras. Não dá para concluir. Fica registrado que o log NÃO separa as duas
causas, e não que uma delas foi descartada.

### O que sobrevive da conclusão térmica

Tudo o que vem de medição direta, e é bastante: o pacote cravado em 100 °C durante
a geração, as ventoinhas acima do máximo nominal, os P-cores em 3,3-3,5 GHz contra
4,6-4,7 de máximo, os 26 a 28 mil eventos de throttle e a correlação r = -0,981
entre temperatura e vazão que o `llama-launcher.sh` já tinha medido com bracket
pareado.

O que NÃO sobrevive é usar os 7% do decaimento intra-requisição como tamanho do
prêmio de uma base refrigerada. Esse número mede outra coisa. Dimensionar o prêmio
exige medir vazão a temperaturas diferentes de propósito, que é exatamente o tipo
de bracket que o arquivo do launcher já usa — e que o log sozinho não substitui.

## Durante a compactação, o 27B quase sempre ESPERA — 2026-09-10

Teste do enquadramento da pendência de disputa: os dois servidores competem por
CPU, ou o 27B fica bloqueado esperando a compactação terminar? Só log e journal.

Método: os períodos ocupados de cada servidor vêm do `launch_slot_` e do `release`
do seu próprio log, convertidos para relógio de parede pelo evento `started` do
journal correspondente. O alinhamento exige cuidado — o log do `ud4xl` tem 92
subidas e o journal só cobre as 16 últimas, então parear pelo começo produz
resultado errado. Aqui as 16 últimas subidas do log foram pareadas com os 16
eventos, e as 13 do compactor com os seus 13.

| Medida | Valor |
|---|---|
| Compactor ocupado | 164,1 min em 14 períodos |
| Requisições do 27B que tocam uma compactação | 20 de 2.061 |
| Tempo em que os DOIS computavam | 36,0 min |
| Fatia do tempo do compactor com os dois juntos | 21,9% |

CONCLUSÃO: em 78% do tempo de compactação o 27B não está computando. O modo
dominante é ESPERA, não disputa. Mas os 22% restantes são disputa de verdade, 36
min no dia, então a pendência não fica sem objeto.

O QUE ISSO MUDA: passam a existir dois custos distintos, e eles pedem medições
diferentes. O custo de ESPERA é de 11 a 24 min de latência morta por compactação,
e o log já o dimensiona. O custo de DISPUTA é degradação de vazão nas poucas
requisições que coincidem, e esse o log NÃO dimensiona — 20 amostras, sem
controle de temperatura ou de tamanho de prompt. Para ele a bateria pareada
continua sendo o instrumento certo.

## Bateria pareada: a disputa custa 88,5% da geração — 2026-09-10, 21:47-22:01

Fecha a pendência que o `llama-launcher.sh` deixou aberta em "O QUE NÃO FOI MEXIDO,
e por quê: `-t 10 --threads-batch 20`".

MÉTODO, no padrão que aquele arquivo exige: bracket pareado A B B A, temperatura
inicial equalizada em <= 62 °C antes de CADA ponto, sonda idêntica nos quatro
(~12.925 tokens de prompt, 120 de resposta, temperatura 0, semente fixa), prefixo
único por sonda e cache de prompt desligado — sem isso a seleção por similaridade
acerta o cache e o prefill mede zero. Nos pontos A o compactor fica FORA do ar,
não apenas ocioso; nos pontos B ele está computando, confirmado via `/slots`
antes de a sonda começar. O timer do reaper fica mascarado durante a bateria e é
restaurado no fim.

| Ponto | Compactor | Prefill | Geração | T inicial | T final |
|---|---|---|---|---|---|
| A1 | fora | 316,2 tok/s | 6,84 tok/s | 61 °C | 84 °C |
| B1 | computando | 201,0 tok/s | 0,69 tok/s | 61 °C | 92 °C |
| B2 | computando | 249,7 tok/s | 0,82 tok/s | 60 °C | 98 °C |
| A2 | fora | 313,8 tok/s | 6,29 tok/s | 60 °C | 83 °C |

| Condição | Prefill | Geração |
|---|---|---|
| A, sozinho | 315,0 tok/s | 6,56 tok/s |
| B, com compactor | 225,3 tok/s | 0,75 tok/s |
| Delta | -28,5% | **-88,5%** |

O RESULTADO É MUITO PIOR QUE A HIPÓTESE. A expectativa era degradação por disputa
de núcleo, na casa de dezenas de por cento. A geração cai para um OITAVO: de 6,56
para 0,75 tok/s. Uma resposta de 500 tokens sai de 76 s para 11 min. Os dois A
fecham em 6,84 e 6,29 (3,9% de dispersão) e os dois B em 0,69 e 0,82, então não é
ponto solto — o bracket nas duas ordens cancela deriva térmica e o efeito sobrevive.

POR QUE A GERAÇÃO SOFRE TANTO MAIS QUE O PREFILL: o prefill satura a memória e
perde 28,5%, um número compatível com disputa de banda. A geração é serial e
depende de latência de memória por token; com um segundo processo de 20 threads
varrendo a RAM, cada passo de decodificação espera. É a diferença entre dividir
vazão e ser atropelado na latência.

O QUE ISSO MUDA NA LEITURA DA SEÇÃO ANTERIOR: lá ficou medido que em 78% do tempo
de compactação o 27B está ocioso, e que a disputa real são 36 min no dia. Aqueles
36 min agora têm preço: durante eles o 27B roda a 1/8 da velocidade. O custo da
compactação local não é só a espera bloqueante de 11 a 24 min; é também tornar
quase inútil o trabalho que o 27B tenta fazer em paralelo.

O QUE ESTA BATERIA **NÃO** RESPONDE: se `-t 12` é o número certo. Ela mede o custo
de coexistir, não a melhor repartição de thread. Baixar thread do 27B ou do
compactor exige outra bateria, e agora com uma régua clara — qualquer arranjo tem
de ser comparado contra estes 0,75 tok/s.

## Sessão do 27B com o compactador de pé — 2026-09-10, a partir das 22:59

Observação de uma sessão real (`opencode --agent python`, PID 8570, no repositório
um repo de trabalho, com o cwd em `subprojeto`) contra o `llama-server` do `ud4xl` na porta
8009 (PID 9075). Nada foi alterado: só leitura de `/metrics`, `/slots`, `/proc`,
`sensors`, `nvidia-smi`, do `opencode.db` e do log do servidor. As amostras brutas
ficaram no diretório de rascunho da sessão e não sobrevivem a ela; os números
abaixo já são o resumo.

O `--metrics` ENTROU nos dois perfis desde a medição anterior, então esta seção lê
vazão de contador cumulativo em vez de recortar `print_timing` do log. A pendência
"Ligar `--metrics`" da seção "Melhorias possíveis" está FECHADA.

### O que o 27B entregou, sem o compactador no ar

Janela de 23:02 a 23:09, com o compactador FORA do ar o tempo todo.

| Métrica | Valor |
|---|---|
| Geração | 6,12 tok/s (mediana de 9 requisições) |
| Prefill do prompt frio | 289 tok/s (28.144 tokens em 97,3 s) |
| Prefill do turno incremental | 80,4 tok/s sobre 266 tokens medianos |
| Aceitação do draft MTP | 0,92 (610 de 662), comprimento médio 2,92 |
| Reuso de prompt | 225.380 tokens do cache contra 35.272 prefillados, 86% |
| Ocupação do servidor | 296 s de 439 s de janela, 67% |
| CPU em geração | 830% a 1400% |
| RSS | 19,1 GiB, `VmSwap` zero neste boot |

Os 80,4 tok/s do turno incremental NÃO são regressão de prefill: são 266 tokens
divididos por um intervalo que inclui sobrecarga fixa por requisição. Para comparar
com os 289 ou com os 315 tok/s das baterias anteriores, use só a linha do prompt
frio.

CORREÇÃO DE MÉTODO, que vale para quem repetir isto: `ps -o %cpu` devolve a MÉDIA
DE VIDA do processo, não o instante. A primeira passada desta sessão registrou o
runner do Ollama em 13,8% e concluiu que ele queimava CPU ocioso; lendo
`utime+stime` de `/proc/<pid>/stat` em janelas de 5 s, o mesmo processo marca 0,0%
parado. O que o `small_model` custa é RAM residente (1,4 GiB até as 23:59 pelo
`keep_alive`), não CPU.

### O prefixo da sessão é 28.144 tokens, e um arquivo é metade dele

Este é o achado novo da sessão, e ele não depende de nada que estivesse em curso:
a PRIMEIRA requisição da sessão gravou 28.144 tokens de entrada no `opencode.db`,
para uma pergunta do usuário de 466 caracteres. A decomposição foi medida token a
token no `/tokenize` do próprio servidor, que usa o tokenizador do modelo:

| Parte | Tokens |
|---|---|
| `AGENTS.md` de um repo de trabalho | 14.940 |
| `~/.config/opencode/AGENTS.md` | 3.859 |
| `prompt` do agente `python` no `opencode.jsonc` | 2.526 |
| Pergunta do usuário | ~120 |
| Resíduo, por subtração: prompt-base do OpenCode + schemas das tools | 6.699 |

O resíduo de 6.699 é da mesma ordem dos ~9.200 que a nota "QUANTO CUSTA O PREFIXO"
do `opencode.jsonc` mediu em 2026-09-09 por outro caminho e em outro agente, o que
é a confirmação cruzada de que a soma fecha — mas ele é SUBTRAÇÃO, não medição
direta, e só vale como ordem de grandeza.

O que isso faz com a janela: o gatilho de compactação é 53.248 (`limit.input`
61.440 menos `reserved` 8.192). Com 28.144 de prefixo, sobram 25.104 tokens de
trabalho — 47% da janela. E 14.940 desses 28.144, ou 53%, são UM arquivo de 586
linhas e 46 KB, o `AGENTS.md` da raiz do repositório.

A nota de 2026-09-09 concluiu que "enxugar o prompt do agente rende pouco" porque
o prompt do agente eram 2.331 tokens. A conclusão continua certa para o prompt do
agente e NÃO se transfere para este caso: aqui o arquivo do repositório é seis
vezes o prompt do agente.

Crescimento medido nesta sessão: ~450 tokens por turno, com turnos de ~25 s, sobre
cinco turnos consecutivos de chamada de ferramenta — amostra pequena, e turnos que
leem arquivo custam muito mais (um `read` sozinho somou 5.702). Nesse ritmo os
25.104 tokens de folga dão ~56 turnos entre compactações, o que casa com os 44 a
68 turnos que o `opencode.db` já registrava.

### Opções de otimização que esta sessão abre

**Enxugar o `AGENTS.md` da raiz do repositório.** É a maior alavanca não medida da
lista, e é a única que age ANTES do modelo: cada 1.000 tokens cortados devolvem
~2 turnos de trabalho por ciclo de compactação, e cada compactação evitada vale os
11,6 min de mediana que o compactador local cobra. Cortar metade do arquivo devolve
~30% de janela útil. O que este documento NÃO faz é dizer o que cortar — o arquivo
é de convenções do repositório e a decisão é do operador. Como medir depois:
`opencode run --agent python` com um prompt de uma linha e ler `tokens.input` da
mensagem `assistant` no `opencode.db`, com o servidor sem outra sessão em cima.

**`-ot` por TIPO de tensor, não por índice de bloco.** O perfil de hoje manda três
de cada quatro blocos INTEIROS para a CPU. A partição alternativa — atenção de
todos os blocos na GPU, `ffn_*` na CPU — nunca foi testada neste arquivo (`grep`
por `ffn_` e `exps` no `llama-launcher.sh` não devolve nada). Ela NÃO é a mesma
coisa que subir `-ngl`, que já foi medido e regrediu: o orçamento de VRAM é o
mesmo, muda a MISTURA. A ressalva que pode matar a ideia antes do teste é a folga
de VRAM, que a seção da janela de 64k mediu em 351 MiB ocioso e 569 MiB sob carga.
Se for testar, é com o bracket pareado do `llama-launcher.sh`, e o alvo a bater são
os 6,12 tok/s de geração desta seção.

**Separar os 33% de parede que NÃO são do modelo.** O servidor ficou ocupado 67% da
janela; o resto é o cliente — execução de ferramenta mais o processamento do
OpenCode. O `gap` mediano entre requisições é 0,4 s, mas o p90 é 124,8 s, então a
massa está em poucas pausas longas, e este log não diz se elas são ferramenta lenta
ou o usuário. Medir isso não exige bateria: basta cruzar os `launch_slot_` do
servidor com os tempos das partes `tool` do `opencode.db`.

**Reconferir o `--spec-draft-n-max` com a métrica nova, e só se sobrar tempo.** O
`/metrics` agora publica `spec_decode_num_accepted_tokens_per_pos_total`, que a
bateria de 2026-08-30 não tinha: nesta sessão a posição 0 aceita 95% e a posição 1
aceita 87%. Isso é um indício de que o terceiro token de rascunho talvez fosse
aceito com frequência — e é SÓ indício. O n-max 3 já foi medido e reprovado DUAS
vezes, em 2026-08-28 e 2026-08-30, pelo custo do rascunho descartado e não pela
aceitação. Quem reabrir tem de bater 6,12 tok/s de geração, e a métrica nova serve
para decidir se vale montar a bateria, não para substituí-la.

### Uma compactação inteira, cronometrada — 23:22:54 a 23:37:53

A seção acima descreve a sessão com o compactador de pé; esta mede **uma rodada
completa**, do momento em que o OpenCode pede o resumo até o 27B voltar a responder.
É a primeira medição de ponta a ponta do perfil `-t 4 --threads-batch 4` em uso
real, com a sessão do outro lado esperando — as baterias anteriores mediram os dois
servidores em bancada, com sonda sintética.

| Etapa | Medida |
|---|---|
| Subida do compactador (carga do modelo até `listening`) | 10,2 s |
| Prefill | 632,61 s / 12.540 tokens = **19,82 tok/s** |
| Geração do resumo | 255,42 s / 1.025 tokens = **4,01 tok/s** |
| Total do servidor (`total time`) | 888,03 s / 13.565 tokens |
| Parede do cliente (`opencode.db`, pedido → turno seguinte) | 23:22:54 → 23:37:53 = **14 min 59 s** |

O `total time` é exatamente a soma de prefill e geração, então não há folga de
cliente dentro da requisição: a espera da sessão é o servidor, mais os 10 s de subida.

**O prefill é 71% do relógio** (632,6 de 888,0) e a geração, 29%. Isso cai dentro
da faixa de 57-87% que a nota do `-ctk/-ctv` no `llama-launcher.sh` usa para decidir
trocas, e confirma o eixo: quem domina a compactação é a leitura do prompt, não a
escrita do resumo.

**O 27B ficou parado a rodada inteira.** O `/slots` da :8009 respondeu
`is_processing: false` durante a janela, o `%CPU` instantâneo do PID do 27B deu
0,0 em três amostras espaçadas enquanto o 9B consumia ~400%, e o slot voltou a
`true` no segundo seguinte ao `release`. Havia **uma** sessão do OpenCode viva e
**zero** conexões estabelecidas na :8009 durante a compactação.

Isso resolve, para esta rodada, a ressalva que o bloco `-t 4 --threads-batch 4` do
`llama-launcher.sh` deixou escrita: lá a fatia bloqueante foi medida em 78% do tempo
de compactação ao longo de um dia; **aqui ela foi 100%**. A concorrência que o `-t 4`
compra valeu zero, e o que ele cobrou foi o prefill mais lento no caminho que a
sessão estava esperando.

**Quanto custou, em minutos:** pela própria bateria 2 daquele bloco, o prefill do 9B
faz 22,6 tok/s em 4/4 e 41,5 tok/s em 10/20. Os mesmos 12.540 tokens sairiam em
~302 s a 41,5, contra os 632 s medidos — **~5 min 30 s dos 15 min**, ou 37% do
relógio da compactação. Isso é aritmética em cima do número de OUTRA bateria, não
medição desta rodada; o que esta rodada mede é o 632,61 s e o 27B parado ao lado.

Os 19,82 tok/s medidos contra os 22,6 tok/s da bancada são -12%, compatível com a
máquina não estar ociosa (o OpenCode processando, o 27B residente com 15,5 GB). Não
é swap: `VmSwap` zero nos dois servidores e 30 faltas maiores no compactador desde
que subiu. Nem é decaimento por contexto: o primeiro bloco de 338 tokens já saiu a
21,66 tok/s e o último a 19,82, uma queda de 8,5% ao longo dos 12,5k.

### O que esta rodada abre

**Tornar o perfil de thread do compactador condicional à concorrência real.** Hoje o
`4/4` é fixo, e ele existe para proteger o 27B *quando os dois computam*. O wrapper
já sabe quantas sessões do OpenCode estão vivas antes de subir o compactador, e o
`/slots` da :8009 diz em uma chamada se o 27B está processando. Com uma sessão só —
o caso desta rodada e o caso comum desta máquina — `10/20` devolveria os ~5 min 30 s
acima sem tirar nada de ninguém. Reverter é voltar ao `4/4` fixo. O que **não** se
pode fazer é trocar o fixo por outro fixo: a bateria 1 mostra que, com o 27B
computando, `10/20` derruba a geração dele em 88,5%.

**Conferir em qual tipo de núcleo o compactador roda.** Snapshot logo após o
`release`: 22 das 23 threads do 9B tinham como último núcleo um CPU de 12 a 19, que
neste i7-12700H são os E-cores (3,5 GHz de teto, contra 4,6-4,7 GHz dos P-cores). A
afinidade está aberta (`0-19`), então quem escolheu foi o escalonador. **É snapshot
do fim, não amostragem durante o prefill** — indício, não medição. Sai barato
confirmar: amostrar o campo `processor` das threads a cada 10 s durante a próxima
compactação e, se confirmar, medir `taskset`/`--cpu-mask` fixando os P-cores contra
os 19,82 tok/s desta rodada.

**A previsão do bloco da `--presence-penalty` ainda NÃO é decidível.** Ela pede que o
próximo resumo saia abaixo de 2.442 tokens e com similaridade bem abaixo de 0,98
*contra o anterior da mesma sessão*. Depois da reversão para 1.5 houve duas
compactações — 20:49 com 1.224 tokens e esta com 1.025 — mas ambas são a **primeira**
compactação da sessão delas, e a previsão é sobre crescimento dentro da sessão. Só
uma segunda compactação em `ses_f71ceb55` (ou em qualquer sessão já compactada uma
vez) responde.

### O que foi aplicado, 23:44

**1. A thread do compactador virou condicional** (`llama-launcher.sh`, função
`compactor_threads`, chamada por `compactor_args` no instante do
`POST /start/compactor`). Sem outra sessão do OpenCode viva **e** com o `/slots` da
:8009 em `is_processing: false`, o compactador sobe com `-t 10 --threads-batch 20`;
em qualquer outro caso, ou se a sonda falhar, com `-t 4 --threads-batch 4`, que é o
comportamento de antes. A escolha e as três sondas (`sessoes=`, `slot=`, `conns=`)
vão para o log do launcher em toda subida, porque a regra precisa ser auditável na
próxima rodada.

O `conns=` fica no log mas **não** decide: conexão estabelecida ociosa não disputa
CPU, e a sonda que mede o fato é o `is_processing`. Reverter é
`COMPACTOR_THREADS="4 4"` no ambiente do serviço. O launcher foi reiniciado
(`systemctl --user restart llama-launcher.service`, `KillMode=process`, então o 27B
sobreviveu — PID 9075 intacto, `args_stale: false` depois do restart).

O compactador já não estava de pé nessa hora: o reaper o derrubou às 23:43:33 por
379 s de ociosidade, antes do restart. A próxima compactação sobe pela regra nova.

**2. O amostrador de núcleo está no ar**
(`~/.config/opencode/bin/amostra-nucleos-compactor.sh`, PID 103088, iniciado com
`setsid`). A cada 10 s, enquanto o compactador existir, ele grava em
`~/.local/share/llama-launcher/nucleos-compactor.csv` quantas threads estavam em
P-core (cpu0-11) e quantas em E-core (cpu12-19), junto com o `is_processing` — só as
linhas com `true` valem para a conclusão, porque o campo `processor` de thread parada
fica velho. Ele só lê `/proc` e chama o `/slots`; não muda afinidade e não perturba a
sessão. Parar: `pkill -f amostra-nucleos-compactor.sh` de fora.

**O que a próxima compactação passa a responder de uma vez:** se a regra pegou
(`10/20` no log), quanto o prefill sobe contra os 19,82 tok/s desta rodada, e em que
núcleos ele rodou. Se vier `10/20` e o prefill não subir, o `-t 4` não era o custo —
e aí o suspeito passa a ser a colocação em E-core, com o CSV na mão para provar.

**3. O `AGENTS.md` da raiz perdeu 3.685 tokens**, medidos no `/tokenize` do próprio :8009:
**14.940 → 11.255**, -24,7%. O que saiu foi narrativa fechada — placares de rodada de
09-02 a 09-04, os quatro defeitos que as sondas isolaram, a baseline do caminho linear, as
contagens de teste superadas —, movida VERBATIM para
`subprojeto/docs/project/historico.md` (5.422 tokens), que nenhuma sessão carrega
por default. Cada regra viva ficou, destilada em uma a seis linhas, e a seção aponta para o
histórico. Nenhuma convenção foi removida.

Pelo cálculo da seção do prefixo, o prefixo da sessão cai de 28.144 para ~24.459 tokens e a
folga de trabalho sobe de 25.104 para ~28.789 — **+14,7% de janela útil entre compactações**,
ou ~7 turnos a mais por ciclo no ritmo de ~450 tokens/turno medido aqui. Isso não acelera a
compactação; espaça as compactações, e cada uma evitada vale os 15 min desta rodada.

Verificação: `pytest -m "not db"` nos cinco arquivos que leem o `AGENTS.md`
(`test_numeros_do_agents`, `test_links_de_documento`, `test_referencias_de_linha`,
`test_origem_gabarito`, `test_flags_documentadas`) dá **29 passed**, com os quatro testes de
soma do `test_numeros_do_agents` rodando de verdade (não pulados). A suíte offline inteira
fecha na baseline declarada pelo próprio arquivo: **5697 passed, 92 skipped, 183 deselected,
6 xfailed** em 74,4s. A mudança está na árvore,
**não commitada** — commit passa pelo `/commit-changes` e é decisão do operador.

### Rodada das sugestões: uma morreu antes de entrar, outra morreu medida — 23:50 a 00:05

**O teto de saída do resumo NÃO entra, e a decisão já era sua.** Eu propus baixar
`limit.output` do `compactor/qwen35-9b` de 8192 para 2048. O `opencode.jsonc` já registra o
mesmo teto em 1792, aplicado e REVERTIDO em 2026-09-10: os resumos reais saem com
741·801·1053·1224·1270·1707·2432·2442 tokens, e qualquer teto abaixo de ~2.500 corta os dois
maiores no meio — a falha nº 3 do `checar-compactacao.py`, a que "passa invisível porque tem
texto". 2048 cortaria os mesmos dois. Propus sem ter lido o bloco; não foi aplicado.

**O cache de prompt não alcança este par modelo/binário, e agora isso está medido no 9B.** O
bloco `--cache-ram 0` tinha atribuído o `n_prompt_tokens_cache: 0` ao desenho do OpenCode (a
janela do `select` desliza). Ficava uma brecha real: aquela medição rodou SEM
`--cache-reuse`, que é o flag desenhado para reaproveitar pedaços do KV DESLOCADOS — sem ele
o zero era por construção. Subi o compactador com `--cache-ram 2048 --cache-reuse 256` e o
log respondeu na carga do modelo:

    W srv load_model: cache_reuse is not supported by this context, it will be disabled

É a mesma linha que o `ud4xl` dá desde 2026-08-18 (o estado recorrente não desliza), e o que
o teste acrescenta é que a limitação **também vale para o Qwen3.5-9B** — não era dedutível,
porque a conclusão antiga era sobre outro modelo. As duas flags saíram; o perfil voltou a
`--cache-ram 0`. **Os 71% do relógio que o prefill custa não são atacáveis por cache aqui**;
quem quiser esses 71% mexe no cliente — menos entrada, ou prefixo estável.

Reabriria: um build em que a linha `W` não apareça na carga. Confere em 10 s.

**Índice do que já foi reprovado** entrou no `llama-launcher.sh` (bloco "PERFIL `compactor`:
O QUE JÁ FOI MEDIDO E REPROVADO"): spec decoding, KV q8_0, cache de prompt, thread fixa e o
teto de saída, cada um com veredito e com o bloco onde a medição mora. O arquivo tem ~1.600
linhas; sem índice, a decisão fechada é reaberta por quem não leu a página certa — foi o que
aconteceu duas vezes nesta sessão.

**Um defeito na própria regra de thread, achado pelo log.** A primeira subida registrou
`sessoes=0` e escolheu `4/4`. Duas causas: `pgrep -c` imprime `0` quando não acha nada mas
sai com status 1, então o `|| echo 0` atrás dele imprimia DUAS linhas e quebrava o log; e a
regra exigia `sessoes == 1`, de modo que ZERO sessão — que é o caso sem disputa nenhuma —
caía no ramo conservador. Corrigido para `sessoes <= 1`, com os três ramos testados fora do
daemon: 0 sessões + slot livre → `10/20`; 2 sessões → `4/4`; slot ocupado → `4/4`.

Estado ao fim: launcher reiniciado com `args_stale: false`, 27B intacto (PID 9075), o perfil
renderiza `--cache-ram 0 -t 10 --threads-batch 20` no estado atual (nenhuma sessão do
OpenCode viva), e o amostrador de núcleo está no ar com as seis colunas originais — a coluna
de cache saiu junto com as flags, porque com o cache desligado ela seria zero fixo.

### De que é feita a entrada da compactação — medido em 2026-09-11, 00:20

A conclusão do `opencode.jsonc` ("o caminho é reduzir a ENTRADA") nunca tinha sido medida:
ninguém sabia se a entrada era redutível. Agora está, sobre a compactação das 23:22 da sessão
`ses_f71ceb55` (12.540 tokens de pedido real). A janela foi reconstruída de trás para frente
a partir do `opencode.db` e tokenizada no próprio 9B: **12.895 tokens contra os 12.540 do
pedido, 2,8% de erro** — a reconstrução fecha.

| O que | Tokens | Fatia |
|---|---|---|
| Saída de ferramenta | 9.471 | **74,1%** |
| Entrada de ferramenta (os comandos) | 3.309 | 25,9% |
| Prosa do assistente e do usuário | **0** | 0% |

**A entrada da compactação é 100% tráfego de ferramenta.** A sessão inteira tem 4 partes de
texto e 50 de ferramenta; nenhuma das de texto entrou na janela. Então a entrada É redutível
— o que ela carrega não é raciocínio, é eco de terminal.

E ela é redutível de um jeito específico, que não é "ler menos arquivo":

    31x  13.491 tok  bash: L=/tmp/opencode/rodada_20260910.log; timeout 3600 …
     7x   2.265 tok  bash: cd …/app && PYTHONPATH=app ../.venv/bin/python …
     3x   1.353 tok  todowrite: 3 todos

**O mesmo vigia foi chamado 31 vezes e custou 13.491 tokens — 52% de todo o tráfego de
ferramenta da sessão** (25.860 tokens: 5.700 de entrada, 20.160 de saída). Cada chamada
devolve ~435 tokens da cauda do log, e a cauda cresce. Não há item gigante na janela: as 8
maiores partes somam 4.327 de 12.895, ou 34%. É cauda longa de polling.

Para comparação, o único `read` da sessão (o `tests/plans/README.md` inteiro) custou 5.640
tokens de saída — 45% de uma janela de compactação num único turno, e ele nem caiu nesta.

**O `prune` continua inerte, e agora com número em vez de dedução.** Ele exige `Fh` = 40.000
tokens de saída de ferramenta acumulada; esta sessão chegou a **20.160**, metade do limiar. O
padrão que mais pesa é exatamente o que o `prune` descartaria, e ele nunca alcança o gatilho.

**O que isso muda:** a alavanca da entrada não é de configuração, é de CONVENÇÃO de sessão.
Um vigia chamado uma vez com teto longo, em vez de 31 vezes, tira ~13 mil tokens do ciclo —
mais do que a compactação inteira desta rodada precisou ler. A 19,82 tok/s de prefill, 13.491
tokens são **11 min** de relógio de compactação; a 41,5 tok/s, 5,4 min. É o mesmo dinheiro
que a thread condicional economiza, e vem de não gerar o dado em vez de processá-lo mais
rápido.

### A convenção entrou no `AGENTS.md` global — 2026-09-11

Um item novo na lista de "Contexto é caro, e cada ida ao servidor tem pedágio": vigia de
processo longo é UMA chamada, não trinta; espere dentro da chamada e imprima o resultado uma
vez no fim; se precisar acompanhar, devolva o que MUDOU (`wc -l`, placar parcial), nunca a
cauda do log.

Custo honesto da regra: **+238 tokens no prefixo de TODA sessão** (3.859 → 4.097 no
`AGENTS.md` global). Ela se paga se evitar uma repetição do padrão medido — 13.491 tokens, ou
57 vezes o que ela custa. Se em duas semanas as sessões continuarem com vigias repetidos no
`opencode.db`, a regra não está pegando e o certo é tirá-la em vez de deixá-la cobrando
prefixo: dá para conferir agrupando as chamadas de `bash` por título, como esta seção fez.

O idioma do `stat -c %Y` já existia no `AGENTS.md` do repositório, mas resolvia outro
problema — "vigia por contagem não enxerga rodada morta". O que faltava era a regra de não
RE-IMPRIMIR a cauda a cada chamada.

### Nota de manutenção, não medida por mim

A mesma seção do `AGENTS.md` global abre com "o modelo local roda em janela de 49k — 38k
úteis — e o prefixo fixo come ~9–10k (medido em 2026-08-26)". Os números de hoje para o posto
do 27B são outros: 65.536 de janela, 61.440 de `limit.input`, gatilho em 53.248 e prefixo de
sessão medido em 28.144 tokens. Pode ser que aquele parágrafo descreva OUTRO posto (a máquina
já serviu modelos menores), e por isso não foi mexido — mas se descrever este, está vencido, e
é o tipo de número que este documento existe para não deixar apodrecer.

### Veredito automático de desempenho, e o número podre corrigido — 00:10

**`bin/veredito-compactacao.sh` + timer de 5 min.** Escreve UMA linha por compactação
concluída em `~/.local/share/opencode-plugins/veredito-compactacao.log`: prefill (tokens,
segundos, tok/s), geração, total, o par de thread que a regra escolheu e o split P-core/E-core
das amostras com o slot OCUPADO. Só lê; não muda nada, não avisa. Quem cobre a QUALIDADE do
resumo é o `avisa-compactacao.sh`, que já existia — este é o outro eixo.

Autoteste contra a rodada conhecida das 23:22, que é como se confere parser:

    prefill 12540 tok em 633s = 19.82 tok/s | geração 1025 tok a 4.01 tok/s | total 14,8 min

Bate com a seção da rodada, campo a campo. Dois defeitos foram achados POR esse autoteste, e
os dois teriam passado despercebidos num script que só roda sozinho:

- `grep -A 0 -n` intercala linhas `--` entre trechos não contíguos, então o i-ésimo item da
  saída não é a i-ésima ocorrência. O veredito saiu com 7.053 tokens de prefill onde eram
  12.540 — número plausível, bloco errado. Corrigido para `grep -n` puro.
- A linha `compactor threads …` NÃO aparece em `journalctl -u llama-launcher.service`: quem a
  escreve é o subshell que atende o `POST /start/compactor`, e ele sai do cgroup da unidade.
  Filtrar pelo journal do usuário inteiro, pelo prefixo `llama-launcher compactor threads`.

De quebra, a regra de thread foi vista funcionando ponta a ponta: subida real registrou
`compactor threads 10/20 (sessoes=0 slot=false conns=0)` e o processo nasceu com
`-t 10 --threads-batch 20`.

**O número podre do `AGENTS.md` global foi corrigido.** A linha dizia "janela de 49k — 38k
úteis — e o prefixo fixo come ~9–10k (medido em 2026-08-26)". A janela de 49.152 é do perfil
`ud4xl` da época (bloco "KV q4_0 É O PERFIL, E A JANELA SUBIU PARA 49152"); hoje o posto roda
65.536, com `limit.input` 61.440 e gatilho em 53.248. O "~9–10k" continua certo para system
prompt + tools + prompt do agente, e ERRADO para o que a frase promete, porque ela inclui "estes
arquivos": com o `AGENTS.md` do repositório, a medição de ontem deu 28.144. O parágrafo passou a
dizer as duas coisas, com data. Custo: o `AGENTS.md` global foi de 3.859 para 4.241 tokens
(+382, somando a convenção do vigia e esta correção).
