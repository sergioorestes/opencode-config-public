# A catraca da cópia de resumo — reproduzida (2026-09-16)

> **ESTADO EM 25/09, 19h — o `leitura-na-compactacao.ts` SAIU e foi apagado.** A validação com
> o backend de PRODUÇÃO (CUDA, igual ao `compactor_args()`), mesmo head real, n=2 por célula,
> desmentiu a bancada em CPU do bloco abaixo:
>
> | célula | herança | "(status desconhecido)" | geração | tempo |
> |---|---|---|---|---|
> | A — produção (corte 2.000) | 96% / 89% | 20 / 20 | 5,0 / 6,0 tok/s | 300 / 278 s |
> | B — com o plugin | **98% / 98%**, as duas byte-idênticas | 20 / 20 | 3,4 / 3,1 tok/s | 486 / 513 s |
>
> Com mais leitura na entrada o 9B COPIOU mais, não menos, e cada compactação ficou ~3,5 min
> mais lenta. O mecanismo do clamp segue valendo; o conserto que ficou é a regra "depois de
> ler, ESCREVA o achado" do `AGENTS.md`. Saídas brutas em
> `~/.local/share/llama-launcher/leitura-20260925/validacao-gpu/`.
>
> **BANCADA DO COMPACTOR SÓ VALE COM O BACKEND DE PRODUÇÃO.** A bancada em CPU e a com CUDA
> deram conclusões OPOSTAS sobre o mesmo plugin, com o mesmo head e os mesmos flags. Suba a
> `:8012` com `GGML_BACKEND_PATH=/usr/local/lib/ollama/cuda_v12/libggml-cuda.so` e `-ub 1024`,
> como o `compactor_args()` faz, e rode ≥2 amostras por célula: a cópia é quase determinística
> (as duas amostras de B saíram byte-idênticas com `--temp 0.2`), então n=1 esconde a variância
> do lado que NÃO copia e superestima a do lado que copia.
>
> **REFAZER A COMPACTAÇÃO COM O HAIKU QUANDO O 9B COPIA — INVIÁVEL POR PLUGIN (25/09).** Duas
> barreiras, as duas conferidas no 1.18.32 (e no `dev` do upstream, `session/compaction.ts` e
> `session/message-v2.ts`):
> 1. O modelo vem do agente `compaction` quando ele tem modelo: `let m=yield*l.get("compaction"),
>    q=m.model?…getModel(m.model…):…getModel(a.model…)`. O wrapper injeta esse modelo, então o
>    `providerID/modelID` do `POST /session/{id}/summarize` é ignorado.
> 2. O `filterCompacted` para na última compactação concluída. Recompactar DEPOIS da cópia só vê
>    o resumo copiado; os turnos que ele perdeu já saíram da janela.
> Trocar de modelo teria de acontecer ANTES do resumo ser aceito, e nenhum hook deixa: o
> `experimental.session.compacting` só troca `context`/`prompt`. O que resta é o corte do
> auto-continue que o `guarda-copia-resumo.ts` já faz.
>
> **ESTADO EM 25/09 — MECANISMO ACHADO NO BINÁRIO, e ele explica o "trecho sem escrita satura".**
> No 1.18.32 a compactação manda a conversa como mensagens e corta todo resultado de ferramenta
> em 2.000 chars (`toolOutputMaxChars: Jd`, `Jd = 2000`, em `SessionCompaction.process`); a
> chamada não é cortada. Ciclo que só LÊ chega ao compactador como cabeçalhos de arquivo. Na
> `ses_f25e3f266ffe…` o 27B leu 13 docs sem escrever texto, o 9B registrou cada um como "(status
> desconhecido)", o 27B releu 11 dos 12 no ciclo seguinte, e a 3ª compactação recebeu os mesmos
> 2.000 chars de cada doc — sem fato novo na entrada, o resumo anterior voltou byte a byte.
> Conserto: `plugin/leitura-na-compactacao.ts` (até 12.000 chars por resultado, 48.000 a mais
> por compactação, só no head da compactação). Bancada com o head REAL daquela compactação, n=1
> por célula, `:8012` com os flags do `compactor_args()` (saídas em
> `~/.local/share/llama-launcher/leitura-20260925/`):
>
> | célula | entrada | herança | idêntico | docs com fato novo |
> |---|---|---|---|---|
> | A — produção (corte 2.000) | 10.706 tok | 76% | não | 0 — todos "(status desconhecido)" |
> | B — com o plugin | 26.134 tok | 66% | não | 5 (G1.1, G2, F4, F5, Etapa 7 C1, com números) |
>
> O que isto NÃO mostra: prevenção de cópia (A não copiou nesta amostra — a cópia segue
> estocástica) e fim do laço (B manteve linhas antigas "(status desconhecido)" e o `Next Move`
> de reler; e escreveu títulos em inglês). O que mostra: com o corte, o 9B não TEM de onde tirar
> o fato; sem ele, tira. A medida em produção é o `guarda-copia-resumo.log` depois de ciclos só
> de leitura, contra a linha de base de 13% de cópia por merge da tabela abaixo.
>
> **ESTADO EM 22/09 — o `resumo-com-achados.ts` SAIU.** Ele foi para `plugin-desligado/` e
> saiu da lista `plugin` do `opencode.jsonc`. O que a medição em produção devolveu, sobre o
> `opencode.db` (pares consecutivos do `compactor/qwen35-9b`, cópia = sha igual ou
> similaridade >= 0,98):
>
> | janela | merges | cópias | catraca >= 90% |
> |---|---|---|---|
> | 10/09–17/09, antes | 40 | 5 (12%) | 13 (32%) |
> | 17/09–22/09, depois | 47 | 6 (13%) | 15 (32%) |
>
> Nenhum efeito sobre cópia nem sobre catraca, e o plugin custava relógio: o resumo passou de
> ~900 para 1,5–2,2k tokens e a geração é ~55% do tempo de compactação. O efeito que ELE tinha
> — mais linhas de achado no resumo, medido na bateria do remédio — não compensa o custo pelo
> critério pré-registrado, que era cópia. O `regime_17_09` do `bin/avisa-compactacao.sh` fechou
> a janela em 22/09 e para de contar sessões novas. O `resumo-com-conteudo.ts` FICA.
>
> **ESTADO EM 17/09 — leia antes das seções abaixo, que ficam como registro do que se acreditava.**
>
> - As afirmações de "O que saiu" e "O que isto muda" — mecanismo **reproduzível**, cópia
>   **previsível**, **alvo reproduzível** no ciclo 9 — **caíram**. Com o pedido completo de produção
>   (os `output.context` de `idioma-pt-br.ts` e `resumo-com-conteudo.ts`), o ciclo 9 não copiou em
>   nenhuma das duas amostras de controle, e a 3ª cadeia, com esse pedido do começo ao fim, saiu
>   **inconclusiva** pelo critério pré-registrado. O que as duas primeiras cadeias mostraram vale para
>   a bancada SEM aqueles textos, não está demonstrado para a produção.
> - **A bancada foi encerrada.** A produção tem **2 cópias em 33 merges** do `compactor/qwen35-9b`
>   (10/09–16/09, 9 sessões): separar um evento de ~6% com três cadeias por condição custaria ~8 h de
>   máquina sem poder estatístico.
> - **O remédio foi implantado pelo que está medido, não pelo que não está**: `plugin/resumo-com-achados.ts`
>   (17/09) anexa o texto `ACHADOS`, que na bateria do remédio dobrou as linhas de achado de
>   investigação no resumo. Que ele previna cópia NÃO foi medido; isso passa a ser medido em
>   produção contra a linha de base de 2/33 — `checar-compactacao.py 14` e o log do
>   `guarda-copia-resumo.ts` depois de umas duas semanas.
> - **Achado de 17/09 que contamina TUDO acima:** o `tamanho-resumo.ts`, reprovado e dado como
>   desligado em 11/09, **rodou em toda compactação de 11/09 18:34 até 17/09**. Ele saiu da lista
>   `plugin` e ficou em `plugin/`, que o OpenCode carrega inteira. Consequências: (a) a produção
>   tinha um TERCEIRO texto no pedido ("ADDITIONAL REQUIREMENT on LENGTH… Do NOT carry the prior
>   summary forward wholesale…") que nenhuma bateria incluiu, então nenhuma comparação bancada x
>   produção deste doc usou o pedido real; (b) as cópias de 13/09 e 15/09 e a linha de base **2/33
>   foram medidas COM ele ativo**. Ele foi desligado de fato em 17/09 (`plugin-desligado/`), junto
>   com a entrada do `resumo-com-achados.ts` — duas mudanças no mesmo dia. A medição em produção
>   **recomeça em 17/09** e não separa o efeito de uma do da outra; a comparação com 2/33 diz se a
>   produção NOVA copia menos que a antiga, não qual das duas mudanças explica.
> - **Para quem reabrir a bancada:** o `--contexto-producao` da `bateria-catraca.py` e o CONTROLE da
>   `bateria-remedio.py` reproduzem a produção de ANTES de 17/09 (dois textos). A produção agora tem
>   três. Rodadas novas que queiram imitar a produção atual precisam somar o `resumo-com-achados.ts` à
>   lista `PLUGINS_DE_PRODUCAO` — e deixam de ser comparáveis com as de 16/09 e 17/09.

Resultado da `bin/bench-compactacao/bateria-catraca.py`, 1 cadeia, `compactor/qwen35-9b` numa
instância própria na :8012 (`-c 40960`, flags do `compactor_args()`), sobre a sessão real
`ses_f5a305e65`. Rodou das 15:38 às 18:33. Saídas brutas (os dez resumos, `bateria.log`,
`runner.log`) em `~/.local/share/llama-launcher/catraca-20260916/`.

**Ressalva de ambiente:** o `plugin/llama-launcher.ts` religou o 27B às 16:23:30, com a bateria no
ciclo 3, e daí em diante os dois disputaram CPU. Isso distorce os TEMPOS dos ciclos 3 a 10
(708 a 1.621 s), não a herança, que é o que a bateria mede.

## O que saiu

| ciclo | herança produção | herança bancada | idêntico | escritas no trecho | todo no trecho | bash no trecho |
|---|---|---|---|---|---|---|
| 1 | — | — | — | 0 | 0 | 17 |
| 2 | 37% | 63% | não | 2 | 2 | 25 |
| 3 | 60% | 95% | não | 3 | 1 | 63 |
| 4 | 48% | 57% | não | 2 | 2 | 33 |
| 5 | 68% | 73% | não | 0 | 2 | 29 |
| 6 | 32% | 65% | não | 1 | 3 | 69 |
| 7 | 74% | 83% | não | 0 | 2 | 36 |
| 8 | 84% | 96% | não | 0 | 0 | 61 |
| **9** | **100%** | **100%** | **sim** | **0** | **0** | **38** |
| 10 | 45% | 78% | não | 2 | 6 | 50 |

"Escritas" são `write`/`edit`/`patch`/`multiedit` entre a compactação anterior e esta; "todo" são
chamadas de atualização da lista de tarefas. Nenhuma seção faltou em nenhum ciclo.

## Três leituras

**1. O mecanismo é cumulativo E reproduzível.** A `bateria-prior-summary.py`, com um ciclo
isolado, não reproduziu a cópia em 9 amostras. Encadeada, a bancada copiou byte a byte no MESMO
ciclo em que a produção copiou (9), e o perfil ciclo a ciclo acompanha o da produção: altos em 3,
8 e 9, baixos em 4, 6 e 10. A bancada herda mais que a produção em quase todo ciclo, mas sobe e
desce junto. Ou seja: não é sorte do sampler (a bateria usa `--temp 0.2`, e o fatorial de 11/09 já
tinha descartado o `presence-penalty`), é o conteúdo de cada trecho.

**2. O tamanho da conversa nova NÃO explica.** O ciclo 9 recebeu 20.019 tokens de conversa nova,
12,8× o resumo anterior (1.559 tokens), e copiou. O ciclo 4 tinha razão parecida (17,6×) e herdou
57%. Não é "pouca coisa nova para resumir".

**3. Hipótese viva (n=9, não conclusão): trecho sem PROGRESSO em arquivo satura.** Os quatro
trechos sem nenhuma escrita (5, 7, 8, 9) são os de maior herança nas duas colunas, e os dois que
saturam (8, 9) também não tocaram a lista de tarefas. Com escrita, a herança fica entre as mais
baixas, com uma exceção (3). A leitura que isto sugere: o template tem `Work State` / `Completed` /
`Active` / `Relevant Files`, e quando nenhum arquivo mudou o modelo julga que nenhuma seção mudou —
e reemite o resumo anterior. O que se perde são os ACHADOS: no ciclo 9 foram 38 comandos `bash` de
investigação, e nada deles entrou no resumo.

## O que isto muda

- A cópia deixa de ser "defeito aleatório do 9B" e passa a ser um caso **previsível**: trecho de
  investigação sem escrita. O `plugin/guarda-copia-resumo.ts` continua sendo o aviso certo, e agora
  dá para dizer por que ele dispara.
- **Há um alvo reproduzível para testar remédio**: o ciclo 9 desta cadeia, com o
  `resumo_c1_08.md` da bancada como anterior, copia com o prompt de produção. Um remédio que
  funcione tem de fazer ESSE pedido deixar de copiar sem derrubar as seções. Candidatos, nenhum
  medido:
  1. pedir explicitamente que achados de comandos e leituras entrem mesmo sem arquivo alterado.
     *Corrigido na mesma noite:* a versão original desta linha dizia que isto exigia `output.prompt`.
     Não exige, e não deve usá-lo — `output.prompt` substitui o prompt inteiro e o `previousSummary`
     junto, apagando o resumo ancorado. O canal implantável é `output.context`, que os plugins de
     produção já usam e que entra no fim do pedido. É por ele que a `bateria-remedio.py` testa o
     texto `ACHADOS`;
  2. no lado da sessão, fazer a lista de tarefas registrar achados — os dois ciclos saturados são os
     únicos sem `todo`.
- **Não conclua pela hipótese 3 antes de uma segunda cadeia ou de outra sessão que copiou**
  (`ses_f638ecc70`: 7% → 93% → 86% → 100%). `--sessao=` já aceita a troca.

## Como refazer

```bash
# instância própria na :8012 com os flags do cabeçalho da bateria-prior-summary.py, e:
BENCH_BASE=http://127.0.0.1:8012/v1/chat/completions \
  python3 bin/bench-compactacao/bateria-catraca.py <saida> qwen35-9b 3600 [--cadeias=N] [--sessao=ses_...]
```

O runner usado, que para o 27B, sobe e derruba a :8012 e religa o 27B no fim, está em
`~/.local/share/llama-launcher/catraca-20260916/rodar.sh`.

## Pré-registro da 2ª cadeia (`ses_f638ecc70`) — escrito ANTES do resultado, 16/09 20:35

A cadeia na `ses_f638ecc70` estava rodando quando isto foi escrito; nenhum ciclo dela tinha fechado.
O perfil dos trechos, lido do `opencode.db`:

| ciclo | escritas | todo | bash | leituras | herança produção |
|---|---|---|---|---|---|
| 1 | 0 | 1 | 49 | 12 | — |
| 2 | 0 | 2 | 0 | 30 | 7% |
| 3 | 0 | 1 | 0 | 31 | 93% |
| 4 | 0 | 2 | 4 | 30 | 86% |
| 5 | 0 | 1 | 0 | 29 | 100% |

**A leitura 3 acima, na forma em que foi escrita, JÁ CAI com dado de produção:** aqui nenhum trecho
tem escrita, e o ciclo 2 herdou 7%. "Trecho sem escrita satura" não vale sozinho. O que as duas
sessões comportam juntas é uma versão CUMULATIVA: sem escrita, a herança sobe a partir do SEGUNDO
merge (na `ses_f5a305e65`, os trechos sem escrita 5, 7, 8 e 9 vêm todos depois de pelo menos dois
merges).

Previsões, para conferir contra a coluna da bancada quando a cadeia terminar:

- **versão cumulativa (a viva):** ciclo 2 baixo (abaixo de ~65%, como o 63% da primeira cadeia), e
  3, 4 e 5 altos (≥ 85%), com cópia idêntica possível no 5.
- **versão "sem escrita satura" pura (a que caiu):** já o ciclo 2 alto. Se a bancada der isso, a
  produção de 7% é que foi o ponto fora, e a versão pura volta à mesa.
- **nenhuma das duas:** herança sem padrão de subida. Aí o que explica a primeira cadeia não é o
  perfil de escrita, e a hipótese inteira sai.

Esta seção não será editada depois do resultado; o resultado entra numa seção própria abaixo.

## Resultado da 2ª rodada (16/09, 20:25–22:39)

Saídas em `~/.local/share/llama-launcher/catraca2-20260916/` (`remedio/` e `cadeia-f638/`). O 27B ficou
parado a rodada inteira, sem disputa de CPU.

### Cadeia na `ses_f638ecc70`, sem `--contexto-producao` (como a primeira)

| ciclo | herança produção | herança bancada | idêntico | `Relevant Files` (chars) |
|---|---|---|---|---|
| 1 | — | — | — | 826 |
| 2 | 7% | 77% | não | 826 |
| 3 | 93% | 76% | não | 826 |
| 4 | 86% | **100%** | **sim** | 826 |
| 5 | 100% | 88% | não | 826 |

**Contra o pré-registro acima:**

- a **versão cumulativa**, que era a viva, **FALHOU**: previa ciclo 2 abaixo de ~65% (deu 77%) e 3 a
  5 em 85% ou mais (o 3 deu 76%);
- a **versão pura** ("trecho sem escrita satura") **bate na bancada**: todos os trechos, nenhum com
  escrita, ficaram em 76% ou mais, e houve cópia idêntica (ciclo 4, não o 5). Pela regra escrita antes,
  a produção de 7% no ciclo 2 passa a ser o ponto fora, e a versão pura volta à mesa;
- sinal novo, não previsto: `Relevant Files` ficou em **826 chars nos cinco ciclos**. Mesmo quando o
  texto não sai idêntico, a seção que registra o que foi lido não anda, e é justamente nesta sessão que
  os trechos 2 a 5 são só leituras (29 a 31 cada).

### Remédio no ciclo 9 da `ses_f5a305e65`, com o pedido completo de produção

| amostra | herança | idêntico | chars | `Relevant Files` | linhas novas | linhas novas citando comando/achado |
|---|---|---|---|---|---|---|
| CONTROLE#1 | 61% | não | 7.739 | 2.504 | 23 | 6 |
| CONTROLE#2 | 59% | não | 8.093 | 2.831 | 26 | 7 |
| REMEDIO#1 | 54% | não | 9.061 | 4.016 | 31 | 16 |
| REMEDIO#2 | 57% | não | 9.342 | 2.948 | 30 | 11 |

- **Sobre a cópia, INCONCLUSIVO por desenho**: a regra era que o remédio só conta se o controle copiar,
  e o controle não copiou em nenhuma das duas amostras. Não há o que o remédio tenha evitado.
- **Sobre o conteúdo, sinal consistente (n=2, contagem aproximada)**: o remédio carrega cerca do dobro
  de linhas novas com achado de comando ou leitura. Só o REMEDIO#1 registra o erro que a investigação
  achou (`POST /api/verificacoes/create` devolvendo `{ "code": "invalid_email_address" }`);
  os controles citam o `error-context.md` sem o erro dentro dele. Nenhuma seção faltou; tudo em PT-BR.

### O que a rodada muda na leitura

**O achado mais importante é o controle NÃO ter copiado.** O pedido dele difere do da primeira cadeia
só pelos dois `output.context` de produção (`idioma-pt-br.ts`, `resumo-com-conteudo.ts`). Os dois
plugins estão ativos desde 10/09, e as cópias de produção (13/09 e 15/09) aconteceram COM eles. As duas
cadeias da bancada rodaram SEM eles e copiaram. Duas explicações cabem, e esta rodada não separa:

1. os textos de produção evitam a cópia no último passo quando a trajetória de resumos veio de outra
   forma (o anterior do controle foi gerado pela bancada, sem eles);
2. a cópia de produção nasce de uma trajetória gerada COM os textos, que nenhuma cadeia da bancada
   reproduziu até aqui.

Enquanto isso não for separado, **"trecho sem escrita satura" vale para a bancada sem contexto de
produção, e não está demonstrado para a produção.** O teste que separa é uma cadeia com
`--contexto-producao` do começo ao fim, na `ses_f5a305e65` (produção copiou no 9) ou na `ses_f638ecc70`
(produção copiou no 5): se copiar no mesmo ciclo da produção, o ciclo que copiar vira o alvo certo para o
remédio; se não copiar, a bancada sem contexto não serve de modelo da produção para esta pergunta.

## Pré-registro da 3ª cadeia (`ses_f638ecc70`, COM `--contexto-producao`) — escrito ANTES, 17/09

Mesma sessão e mesma bancada da 2ª cadeia; única diferença, os dois `output.context` de produção
anexados em todos os ciclos. Critério:

- **a cópia se reproduz em condições de produção** se houver cópia idêntica em algum ciclo, ou herança
  ≥ 85% nos ciclos 3 a 5 com `Relevant Files` parado. Aí "trecho sem escrita satura" vale para a
  produção, e o ciclo que copiar é o alvo do remédio;
- **os textos de produção seguram a cópia** se nenhum ciclo copiar, a herança ficar abaixo de ~70% e
  `Relevant Files` crescer entre ciclos (como no controle do remédio: 2.504 e 2.831 chars). Aí as duas
  cadeias sem contexto não modelam a produção, e a cópia real precisa de outra explicação;
- qualquer outra combinação é registrada como inconclusiva, sem escolher lado.

Esta seção não será editada depois do resultado.

## Resultado da 3ª cadeia (17/09, 01:37–03:00) — INCONCLUSIVA pelo critério pré-registrado

Saídas em `~/.local/share/llama-launcher/catraca3-20260917/`. O 27B ficou parado a cadeia inteira.

| ciclo | herança produção | 2ª cadeia (sem contexto) | 3ª cadeia (COM contexto) | idêntico | `Relevant Files` 3ª | chars 3ª | similaridade 3ª |
|---|---|---|---|---|---|---|---|
| 1 | — | — | — | — | 1.742 | 4.672 | — |
| 2 | 7% | 77% | 61% | não | 1.747 | 4.552 | 0,702 |
| 3 | 93% | 76% | 75% | não | 1.445 | 4.949 | 0,877 |
| 4 | 86% | **100% (cópia)** | 56% | não | 1.445 | 7.835 | 0,774 |
| 5 | 100% | 88% | 95% | não | 1.445 | 7.641 | 0,609 |

**Contra o critério:** "cópia reproduzida" pedia cópia idêntica ou herança ≥ 85% nos ciclos 3 a 5 com
`Relevant Files` parado — não houve cópia e a herança foi 75/56/95. "Os textos seguram a cópia" pedia
nenhuma cópia, herança abaixo de ~70% e `Relevant Files` crescendo — a herança passou de 70% em dois
ciclos e a seção encolheu (1.747 → 1.445) e parou. Nenhum dos dois; pela regra, inconclusiva.

**O que se pode dizer sem escolher lado (uma cadeia de cada, n=1):**

- com os textos de produção, esta sessão **não copiou**, e sem eles copiou no ciclo 4. A herança com
  contexto foi menor em 3 dos 4 ciclos (61/75/56 contra 77/76/100);
- a saturação **não sumiu**: o ciclo 5 herdou 95% das linhas. Mas a similaridade de texto dele é 0,609
  — o modelo manteve as linhas do anterior e ACRESCENTOU texto (7.641 chars contra 4.949 dois ciclos
  antes). É herança alta sem cópia, o oposto do ciclo 4 da 2ª cadeia;
- `Relevant Files` com contexto ficou 1,8 a 2,1 vezes maior que sem (1.445–1.747 contra 826), mas
  também parou nos três últimos ciclos. O `resumo-com-conteudo` aumenta a seção sem fazê-la acompanhar
  as leituras novas;
- a produção copiou no ciclo 5 COM os textos, e esta cadeia não copiou. Então os textos, sozinhos, não
  explicam a diferença entre bancada e produção — uma trajetória de cadeia é uma amostra de um processo
  que, pelo 7% contra 77% do ciclo 2, varia muito entre execuções.

**Consequência prática:** com uma cadeia por condição, a bancada não distingue "os textos seguram a cópia"
de "variação entre trajetórias". Separar exige várias cadeias por condição (`--cadeias=N`, intercaladas),
e o custo é ~80 min por cadeia nesta sessão. Enquanto isso não for feito, a cópia continua coberta pelo
`plugin/guarda-copia-resumo.ts` (aviso), e o texto `ACHADOS` segue com o único efeito medido: mais achados
de investigação no resumo, não prevenção de cópia.
