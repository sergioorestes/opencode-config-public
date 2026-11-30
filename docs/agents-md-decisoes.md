# Por que o `AGENTS.md` global diz o que diz

Racional, medições e histórico que ANTES viviam em blocos `<!-- -->` dentro do próprio
`~/.config/opencode/AGENTS.md`. Movidos para cá em 2026-08-21: comentário HTML não é
invisível para o modelo — o OpenCode injeta o arquivo cru, então aquilo era prosa paga em
TODA requisição (621 tokens dos 3.351). Aqui não é carregado por ninguém; abra sob demanda.

## Onde este arquivo é carregado, e o que NÃO vai nele

O OpenCode 1.18.x carrega o global (`~/.config/opencode/AGENTS.md`) somado aos `AGENTS.md`
encontrados subindo do cwd até a raiz do projeto — e NÃO lê `CLAUDE.md`.

Convenção de projeto vive no `AGENTS.md` do repositório, nunca no global: senão vaza de um
projeto para o outro. Pela mesma razão, regra de estilo não vai para o `SYSTEM` de um
Modelfile: ali ela valeria para todo projeto que usar aquele tag, sem como desativar por
repositório.

## A calibração por versão é medida, não modéstia

É o resultado de SONDAR os modelos locais (2026-08-03, 08-04 e 08-15). A evidência item a
item — pergunta, resposta literal e o que era o certo — está em
`calibracao-modelos-locais.md`, nesta mesma pasta.

Dois achados que sustentam as regras do arquivo principal:

- **A negativa é invenção igual** não é hipótese: o `editor` atual NEGA que o Python 3.13
  tenha JIT. Tem — `--enable-experimental-jit`, `PYTHON_JIT=1`.
- **O modelo que ESCREVE o código é o menos honesto dos disponíveis.** O `editor` roda
  `qwen3-coder30-opencode` desde 2026-08-15: mais rápido em edição e disposto a responder
  tudo. O `SYSTEM` do Modelfile dele NÃO produz recusa — medido em sete perguntas, sete
  respostas, nenhuma abstenção. Desde 2026-09-09 ele também roda `general`, `explore` e
  `geral`, então NÃO há mais nenhum modelo local que se abstenha: nenhuma via responde
  "não conheço" por conta própria, e a verificação passou a ser inteiramente sua.
- **Consequência:** com este `editor`, rodar `/csharp14` ANTES de escrever código pós-C# 12
  deixou de ser boa prática e virou necessidade.

O porquê de cada degrau da escada `/csharp14` → DISCO → `/diag` → `dotnet` → `/escalar`
está no bloco `command` do `opencode.jsonc` global. Notas sobre o degrau 4: o
agente `dotnet` não delega (`task` desligado) porque o subagente de escrita roda em Ollama
e os dois não cabem juntos na GPU.

Reavaliado em 2026-09-29 e MANTIDO. O `editor` hoje roda `qwen3-coder30-cpu`, então a GPU
já não é o impedimento, mas o 27B põe 3/4 das camadas na CPU (12 threads) e dividiria a
máquina com ele; e o `editor` segue o menos confiável dos modelos que escrevem. O custo
medido de não delegar: o 27B gera a 5–7 t/s (`llama-server-ud4xl.log`), e uma escrita de
8.192 tokens leva ~25 min (`laco-27b-causa-20260929.md`). Tarefa de escrita pesada vai
para o `compilador` (Sonnet 5), por escolha do operador — não por roteamento automático.

O `/mslearn` SUBSTITUIU o `/context7` em 2026-08-18 — aquele comando mandava chamar um
servidor que, à época, não estava registrado nesta máquina, e tool inexistente volta como
`invalid`: turno perdido em vez de erro visível.

**O `/mslearn` foi APOSENTADO em 2026-09-05**, e com ele o degrau 2 da escada .NET, que
passou a ser o DISCO. O servidor está `enabled: false` no config global desde 2026-08-29
(zero chamadas em 3.038 tool calls contra ~1,2k tokens de schema por turno) e só volta a
subir pelos aliases `oc-claude-work` / `oc-claude-personal`, onde as duas tools reaparecem
apenas no agente `build` — um comando que roda no agente CORRENTE não podia depender disso.
O gatilho da limpeza foi a separação entre config e instrução: o prompt do `dotnet`, o do
subagente `editor`, o `/escalar` e este `AGENTS.md` continuavam mandando chamar uma tool que
não estava no payload.

## As três regras de NÃO REPETIR (2026-08-01)

São o lado de PROMPT do ajuste anti-repetição; o lado de SAMPLER está nos Modelfile desta
pasta (`repeat_last_n`/`repeat_penalty`, com a medição comentada lá). Divisão de trabalho:
sampler corta repetição LITERAL, token a token; recapitular o pedido, reimprimir o diff e
fechar com resumo são decisões de REDAÇÃO, e nenhum penalty as alcança.

Estão no arquivo global, e não no `prompt` de um agente, porque `build` e `plan` não têm
chave `prompt` — o global é o único lugar que pega os dois. O subagente `editor` tem um
bloco CONCISÃO equivalente no `opencode.jsonc`, de propósito: o relatório dele é reimpresso
pelo primário, então lá a repetição custa em dobro.

## A ressalva de TEXTO ≠ TAREFA em "Respondeu, pare" (2026-08-16)

Veio depois de um turno real (`ses_ff4aeec59ffe...`, Opus 5, primeira sessão rodada sob este
arquivo) em que o pedido era "crie um documento de apresentação do projeto" e a resposta
INTEIRA foi uma frase — "I'll explore the codebase to gather the necessary facts before
writing anything." — com `finish=stop`, 26 tokens de saída, ZERO chamadas de ferramenta e
nenhum erro no event log. Custou US$ 0,14 de cache write e não produziu documento nenhum.

Não está provado que a regra causou aquilo (n=1, e uma sessão anterior abriu com preâmbulo
idêntico e SEGUIU chamando `bash`), mas "Respondeu, pare" lido junto de "sem preâmbulo" é
ambíguo entre parar de FALAR e parar de TRABALHAR, e a ambiguidade não custa nada para
desfazer. Sintoma a vigiar: turno que termina com verbo no futuro e nenhuma tool.

## Prefixo de tool de MCP — o histórico

- **O prefixo vale também para o FILTRO `tools` do `opencode.jsonc`**, medido em 2026-08-18:
  chave sem prefixo não casa com nada — não liga nem desliga, e a tool que se pensava ter
  removido continua indo no payload de toda requisição.
- A `mslearn_microsoft_code_sample_search` está filtrada FORA do payload.
- **O `mslearn` voltou em 2026-09-08**, depois de desligado desde 2026-08-29, e agora é
  EXCLUSIVO da via `dotnet`. O wrapper `bin/opencode` desliga o servidor em todo lançamento
  local que não seja `--agent dotnet` — subir conexão remota para tool que o filtro nega é
  custo sem entrega. A exceção é o alias (Opus), onde o `build` ganha as duas de propósito,
  porque a janela de 200k absorve os ~1,2k de schema.
- Quando a chave do servidor e o nome da tool coincidem, o prefixo DUPLICA — era o caso de
  `codegraph_codegraph_explore`, do plugin `oh-my-openagent`, já removido do config global.
- `context7` não estava registrado em 2026-08-18, e as referências foram trocadas por
  `microsoft_docs_*` naquela data. **Isso mudou:** hoje ele está no bloco `mcp` e LIGADO no
  escopo global (uso real no log em 2026-09-02), desligado só nos quatro agentes locais
  (`build`, `dotnet`, `python`, `typescript`). "Não cite `context7_*`" virou "confira a lista
  de tools da SUA sessão".
  **Mudou de novo em 2026-09-08:** o servidor passou de `remote` a `local` (stdio,
  `@upstash/context7-mcp` pinado — as duas tools são as mesmas, o que muda é onde o processo
  roda) e deixou de ser negado em toda via local: `python` e `typescript` o RECEBERAM, como
  MCP de documentação de biblioteca. `build` e `dotnet` seguem sem ele. A frase do `AGENTS.md`
  passou a dizer também que ele não revoga o disco — o MCP fala da versão publicada, o
  `node_modules`/`.venv` fala da que este repositório instalou, e quando divergem manda o
  disco.
- O `cbm` (codebase-memory) entrou depois deste histórico: local, LIGADO, com
  `cbm_search_code`, `cbm_get_code_snippet` e `cbm_list_projects` liberadas no filtro global.
  **Isso mudou em 2026-09-08, por medição:** contando `part` x `session.agent` no
  `opencode.db` na janela desde que o `cbm` entrou (2026-09-04), foram 3.669 tool calls e 12
  delas `cbm_*` — e `cbm_get_code_snippet` levou ZERO em TODOS os agentes. Ele saiu do filtro
  global (251 tok/turno em toda via para tool que ninguém chamou) e voltou apenas no subagente
  `editor`, único lugar onde a justificativa original continua de pé: roda no `coder30`, de
  janela 32k, onde `read` de arquivo inteiro estoura antes de estourar em qualquer outro. O
  par que ficou custa 715 tok. O subagente `geral` perdeu os dois: o prompt dele enumera
  `bash`/`read`/`grep`/`glob` e a description manda "onde está X" para o `explore`.
  CUIDADO AO REPETIR ESSE CORTE: 0,3% é uso BAIXO, não NULO, e o critério que matou o
  `mslearn` (zero chamadas) não transfere — o `cbm` tem uma falha de tarefa medida a favor
  dele (`glob '**/alfa*'` não acha `feedAlfa.ts`), o `mslearn` não tinha nenhuma.

## O pedágio por ida ao servidor: 2,7 s fixos (medido em 2026-08-30)

Fecha uma pendência aberta em 28/08 no cabeçalho do `llama-launcher.sh`, que registrava o
piso do perfil ANTIGO (~4 s por chamada) e dizia que a amostra do perfil novo era pobre
demais (n=2 e n=4) para afirmar queda.

A amostra veio de graça: a sessão real de review de uma PR (`ses_faf9c30c0ffe…`, 29/08
22:58→00:27, 89 min, agente `dotnet`, 190 turnos) é exatamente a população que faltava —
sessão INTERATIVA longa, com muitas idas e voltas curtas. Lido no `llama-server-ud4xl.log`
a partir da linha do primeiro turno (`n_tokens = 15075`, que casa com o `opencode.db`):

    faixa de tokens NOVOS    n     mediana    ms/token
    <=32                     7      2,79 s      121,9
    33-128                  31      2,70 s       42,0
    129-512                 37      3,05 s       10,0
    513-2048                63      6,71 s        4,8
    >2048                   60     17,33 s        3,9

Regressão sobre os 75 turnos de incremento <= 512 tokens:

    ms = 2.685 + 1,23 x tokens        ->  PISO = 2,68 s por ida ao servidor

O termo linear (1,23 ms/token) é MENOR que os 3,33 ms/token que 300 tok/s de prefill
implicariam: em incremento pequeno o custo não é processar o token novo, é a ida em si.
Contra os ~4 s do perfil antigo, a queda de ~30% que a nota de 28/08 suspeitava está
confirmada — e o piso continua na casa dos segundos, que era a condição para a alavanca
ser do CLIENTE e não do servidor.

CONSEQUÊNCIA, que é a regra nova em "Contexto é caro": uma volta de 9 tool calls
encadeadas paga ~24 s de pedágio antes do primeiro token de resposta. Agrupar as chamadas
independentes num turno só troca N idas por uma.

O TETO DO AGRUPAMENTO É O CONTEXTO, e por isso a regra diz "até quatro": com
`tool_output.max_bytes` em 6.000 (1.722 tokens no pior caso), `input` 38.912 e teto de
49.152 no servidor, quatro leituras cheias somam 45.800 e cabem; cinco somam 47.522 e
raspam; seis estouram. A conta completa está na nota do `limit` do `qwen3.8-27b` no
`opencode.jsonc`. Agrupar demais troca 2,7 s por uma compactação, que custa minutos.

A REGRA NÃO FOI OBEDECIDA PELO MODELO LOCAL NOS DOIS TESTES QUE SE FEZ (2026-08-30), e
isto fica escrito porque muda o custo/benefício dela. Com a regra já no prefixo:

    "Compare ItemQty.cs e Price.cs"        -> glob, read, glob, read: 4 idas
    "Leia A.cs e B.cs e diga o que definem" -> tasks 226 -> 247 -> 265: 3 idas para 2 leituras

Ou seja: nem com os caminhos dados de bandeja o Qwen3.8-27B emitiu as duas chamadas no
MESMO turno. A regra custa 132 tokens de prefixo por requisição (`AGENTS.md` de 1.879 para
2.011, medido no `/tokenize`), ou 0,36% do gatilho de compactação. Ela FICA por duas
razões, nenhuma delas "vai que funciona": os agentes primários que rodam em Claude
(`build`, `plan`) seguem instrução desse tipo, e o custo é pequeno o bastante para que UMA
ida economizada por sessão já o pague com folga (2,7 s contra ~0,4 s de prefill dos 132
tokens). Se um dia o prefixo estiver apertado, esta é uma linha que se corta sem dó — e
sem perder medição nenhuma, porque a medição está aqui.

O QUE ISSO DEIXA ABERTO: o piso por turno é real e é do cliente, mas a alavanca não é
prompt para o modelo local. As duas que sobram, não testadas, são reduzir o NÚMERO de
turnos por tarefa (menos verificação redundante do agente) e o próprio prefixo.

MÉTODO, para quem for refazer: rode o `awk` sobre o log de UMA sessão interativa e só ela.
Rodado sobre um trecho que contenha bancada ou sondas, ele mistura prompt pequeno e FRIO
com incremento pequeno sobre contexto quente — são custos diferentes, e só o segundo é o
piso por turno.

## "Rotas de modelo por lançamento" — por que a tabela entrou (2026-09-11)

A seção custa ~1 KB em TODA requisição, então precisa se pagar. Ela se paga porque a
pergunta "qual modelo esta sessão está rodando?" vinha sendo respondida errado, inclusive
por mim, e a resposta errada é cara nos dois sentidos: ou alguém acha que está gastando
assinatura e não está, ou acha que está numa via local de graça e está pagando.

O QUE A TABELA CORRIGE, nesta ordem de importância:

1. **O alias vence o modelo próprio do agente.** `oc-claude-personal --agent typescript` NÃO
   sobe o 27B local. O `--model` que o wrapper injeta alcança o agente PRIMÁRIO, e lançar
   por `--agent` torna aquele agente o primário. Medido no `opencode.db`: 910 mensagens com
   `agent: "typescript"` rodando em modelo da Anthropic, contra 5.310 no 27B. A leitura
   ingênua do `opencode.jsonc` — "`agent.typescript.model` é `llamacpp/qwen3.8-27b`, logo é
   isso que sobe" — está errada e é a que todo mundo faz, porque o wrapper não é config.

2. **A compactação é decidida no LANÇAMENTO, não no `/model`.** O slot é um valor global lido
   a cada compactação, e nenhum hook do `@opencode-ai/plugin` o alcança. Quem abre por alias
   e troca para o 27B no TUI segue compactando no Haiku.

3. **O `plan` é exceção deliberada.** Ele tem Opus fixo no `opencode.jsonc` e o wrapper NÃO o
   inclui na pré-seleção, desde 2026-09-11. O ramo não injeta Opus, ele não injeta nada: o
   `agent.plan.model` continua sendo a fonte única daquele valor, e o bloco (5f) do
   `conferir-config.sh` reprova o dia em que o `plan` mudar de modelo sem a lista do wrapper
   mudar junto.

O ITEM 4 DA ESCADA GANHOU RESSALVA na mesma leva: ele prometia o `dotnet` "de graça", o que
só vale para `opencode --agent dotnet` sem alias. Com alias aquela mesma linha descreve uma
sessão paga, e a promessa de gratuidade era justamente o que faria alguém não conferir.

O QUE NÃO ENTROU, de propósito: os literais de modelo do wrapper e a lógica de
`_COMPACTA_NO_9B`. Isso é implementação, muda mais rápido que o `AGENTS.md` e já está
comentado no `bin/opencode`, que a seção aponta como fonte. Tabela que repete implementação
é o segundo lugar para manter em sincronia — o mesmo erro que o próprio wrapper evita.

## "Depois de ler, ESCREVA o achado" — a exceção à concisão (2026-09-25)

A regra contradiz de propósito o "cada 100 tokens de prosa custam 20 s" do pedágio acima, e a
conta fecha a favor dela. No binário 1.18.32 a compactação corta todo resultado de ferramenta em
2.000 chars (`toolOutputMaxChars: Jd`) e passa o texto do assistente inteiro. Na
`ses_f25e3f266ffe…` o 27B leu 13 docs com turnos de 49–53 tokens, só tool calls; o compactador
viu cabeçalhos, marcou tudo "(status desconhecido)", o agente releu 11 no ciclo seguinte e a 3ª
compactação devolveu o resumo anterior byte a byte. Uma linha de achado por leitura custa
~6–10 s; o ciclo de releitura que ela evita custou ~8 min de turnos mais ~11 min de compactação.

Atacar o mesmo corte pelo lado do compactador (`leitura-na-compactacao.ts`, até 12.000 chars
por resultado) foi testado e REMOVIDO no mesmo dia: com o backend de produção o 9B copiou o
resumo anterior em 98% nas duas amostras. Sobra esta regra, e fato ESCRITO não depende de caber
em teto nenhum. Mecanismo e bancada em `docs/catraca-compactacao-20260916.md`, bloco
"ESTADO EM 25/09".

A regra é medida pelo `medir-achado.py`: fração dos `read` do 27B cujo passo seguinte escreve
texto de 40+ chars. Linha de base antes dela: 3% (98 de 3.792 leituras, 60 dias). Se depois de
algumas sessões o número não subir, a regra não pegou e o laço de releitura continua aberto.
