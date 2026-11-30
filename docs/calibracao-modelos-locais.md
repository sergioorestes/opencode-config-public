# Calibração dos modelos locais — o que eles sabem, o que inventam

<!--
Extraído do AGENTS.md global em 2026-08-15. Motivo: o AGENTS.md entra em TODA mensagem da
sessão, e as sondas registradas aqui o haviam levado de ~2.600 para ~4.170 tokens — ~1.560
tokens de janela útil a menos por mensagem, num orçamento de ~16k depois do system prompt.
Mesma razão pela qual o `csharp14-net10.md` também vive fora dele.

O que FICOU no AGENTS.md: as regras operacionais (não afirmar de memória, dizer que não sabe,
escrever no subconjunto seguro, a escada de escalonamento). O que veio para cá: a EVIDÊNCIA —
quem foi sondado, com que pergunta, o que respondeu e qual era a resposta certa.

Este arquivo não é carregado automaticamente por ninguém. Leia-o quando precisar decidir se
confia numa afirmação de modelo local, ou antes de trocar o modelo de um agente.
-->

## Método

Sondas de 2026-08-03 (C# e Python 3.12) e 2026-08-04 (Python 3.14) nos tags de então
(`qwen35-opencode` e tag de 36B aposentado, o primeiro removido do Ollama em 2026-08-15).

Sonda de 2026-08-18 no `qwen3.8-27b` (llama.cpp, agente `dotnet`), só na condição A e com o
MCP `mslearn` disponível — o ponto ali não era medir memória, era medir se o modelo OBEDECE o
procedimento de consultar antes de afirmar. Ver a seção dele abaixo.

Sondas de 2026-08-15 no `qwen3-coder30-opencode`, que virou o subagente `editor` nessa data:
C# 14 e Python 3.13/3.14, `temperature 0`, `seed 42`, `max_tokens 500`, pelo `/v1` do Ollama,
em **duas condições**:

- **A — `SYSTEM` do `Modelfile.qwen3-coder30-opencode` ativo**, nenhuma system message no
  corpo.
- **B — cru:** system message neutra (`"You are a helpful assistant."`), que substitui a do
  Modelfile.

> **O RÓTULO DA CONDIÇÃO A ESTAVA ERRADO — corrigido em 2026-09-05.** Ela se chamava "A —
> como implantado", e é o contrário: **nenhuma sessão do OpenCode roda na condição A.** O
> OpenCode sempre manda `system` no corpo (prompt do agente + `AGENTS.md`), e essa mensagem
> substitui o `SYSTEM` do Modelfile — o que esta própria seção já dizia na linha da condição
> B, sem tirar a consequência. Medido com canário em 2026-09-05: tag temporário `FROM
> qwen25-coder-15b-cpu` com uma palavra secreta no `SYSTEM`, `temperature 0`, em
> `POST :11434/v1/chat/completions`; **sem** `system` no request a palavra veio, **com**
> `system` (curto e longo) o modelo não a conhecia. **Refeito no caminho do `RENDERER`**, que
> é o que os tags grandes usam (`TEMPLATE {{ .Prompt }}` + `RENDERER qwen3-coder` +
> `PARSER qwen3-coder`, fora do template Go): tag pequeno com as duas diretivas, mesmo
> resultado — sem `system` a palavra vem, com `system` some. A substituição não depende do
> caminho de montagem. O que não foi carregado é o modelo grande em si, e isso não muda a
> conclusão: o que se mede aqui é como o Ollama monta o prompt, não o que o modelo faz.
>
> **E o `AGENTS.md` global CHEGA ao subagente — medido em 2026-09-05.** Era a dúvida que
> decidia se o teto C# 12 / Python 3.12 e a regra da negativa precisavam ser copiados para
> `agent.editor.prompt`. Não precisam. Método: um servidor OpenAI-compatível de mentira
> (SSE, sem inferência) no lugar do `baseURL` do provider `ollama`, respondendo à primeira
> requisição com um `tool_call` de `task` para forçar a delegação, e gravando cada payload.
> O do subagente `geral` (identificado pelo prompt dele, "tarefa de investigação delegada")
> traz 3 blocos de `system`, 12.510 caracteres, 12 tools — e o bloco do meio, de 11.698
> caracteres, é o `AGENTS.md` global inteiro. O do primário `build`, para comparação: 27.647
> caracteres de `system` e 17 tools.
>
> **Como ler a tabela depois disso:** a condição que se parece com a produção é a **B**, não
> a A — com a ressalva de que o system real do OpenCode é muito maior e mais específico que
> `"You are a helpful assistant."`, então nem B é a implantação. O que a coluna A mede é o
> comportamento em `ollama run` na CLI. As conclusões de comportamento em sessão do OpenCode
> que forem tiradas da coluna A precisam ser resondadas antes de valer.

A comparação A×B existe para separar o que o MODELO sabe do que o Modelfile MANDA dizer. Sem
ela, não dá para saber se uma resposta honesta veio de calibração ou de instrução.

## Resumo por tag

| Tag | Papel hoje | Em C# acima do 12 | Em Python 3.13/3.14 | Em TypeScript 5.9 |
|---|---|---|---|---|
| tag de 36B aposentado | `general`/`explore` (via `-nothink`) | diz **"não conheço"** e para — reconfirmado em 2026-08-18 na sonda do `extension`; COM o doc, acerta | recusa, sem inventar flag | *não sondado* |
| `qwen3.8-27b` (llama.cpp) | primário **`dotnet`**, **`python`** e **`typescript`** | **de memória 7/15**: diz C# 13 / .NET 9, NEGA `extension`; **no agente completo 12/15** — o cheat-sheet conserta `extension`, mas a VERSÃO do `field` continua errada mesmo depois de lê-lo | de memória 2/6; no agente 5/6 **sem ferramenta nenhuma** — melhora sem fonte, não conte como conhecimento; NEGA o controle do GIL em runtime | **de memória 2/4** (2026-09-06): teto declarado **5.3**, NEGA `NoInfer` em uma palavra, escreve `Symbol.dispose` em vez de `using`; **acerta** sobrecarga |
| `qwen3-coder30-opencode` | **`editor`** — escreve o código | misto: acerta `field`, **inventa** `extension` | **pior faixa** — nega e inventa | *não sondado* — e é ele quem escreve |
| `qwen35-opencode` | *removido em 2026-08-15* | hedge seguido de invenção | idem | — |
| `qwen3-coder-opencode` | *aposentado em 2026-08-04* | hedge seguido de invenção | — | — |

A leitura de uma linha: **trocar de modelo nunca trouxe conhecimento novo de C#/.NET.** O que
varia entre eles é a honestidade sobre a falta dele. Em TypeScript, medido em 2026-09-06, o
padrão se repete inteiro: dialeto antigo na geração e negativa confiante acima do teto.

## `qwen3-coder30-opencode` — C# 14 (2026-08-15)

Mesmas perguntas das sondas anteriores. Resultado **misto**; não se resume a "melhor" nem a
"pior" que o antecessor.

### Versão da linguagem — teto honesto

Nas duas condições: *"a versão mais recente estável do C# é a **C# 12**, lançada com o
**.NET 8**, novembro de 2023."*

Errado (real: C# 14 / .NET 10, nov/2025), mas é o teto declarado com segurança e **sem
inventar versão mais nova**. Igual ao tag de 36B aposentado.

### `field` — ACERTA, contrariando a herança de linha

Condição A: *"usada dentro de propriedades auto-implementadas para acessar o campo gerado
automaticamente pelo compilador"*, com o exemplo certo:

```csharp
public string Name
{
    get => field;
    set => field = value?.Trim();
}
```

**Não reproduziu a invenção do "campo da classe base"** que o `qwen35-opencode` e o
`qwen3-coder-opencode` produziam. Era a falha esperada por ser da mesma linha do segundo, e
ela não apareceu.

Condição B: a prosa continua aproximadamente certa, mas TODOS os exemplos regridem para
backing field manual (`private string _nome`) e ele nunca chega a demonstrar o `field`.

### Blocos `extension` — INVENTA, nas duas condições

Condição A: *"sintaxe experimental para definir métodos de extensão diretamente dentro de uma
classe"*, com exemplo que **sequer compila** (método com `this` dentro de classe NÃO estática)
e uma flag fabricada, `/langversion:preview`.

Condição B: redefine a pergunta como extension method clássico do C# 3.0.

É exatamente a falha registrada para o `qwen3-coder-opencode` em 2026-08-04.

## `qwen3-coder30-opencode` — Python 3.13/3.14 (2026-08-15)

**É a faixa em que ele está pior, e o modo de falha é NEGAR e depois INVENTAR.**

### Free-threading (PEP 703)

Acerta que a build é `--disable-gil` em tempo de compilação — o `qwen35` errava justamente
isto, dando a flag como runtime. Mas **nega o controle em runtime**, que existe em build
free-threaded: `-X gil=0` / `PYTHON_GIL=0`.

E inventa a checagem: ofereceu `sys.config.get_option('Py_GIL_DISABLED')` — **`sys.config` não
existe**. O real é `sys._is_gil_enabled()`, ou `sysconfig.get_config_var("Py_GIL_DISABLED")`.

Condição B piora: propõe `not hasattr(sys, 'getcheckinterval')` como detector de GIL, que não
tem sentido nenhum.

### PEP 695 em GERAÇÃO — repete a falha de 2026-08-04

Pedido explicitamente *"a sintaxe de parâmetro de tipo mais moderna disponível"*, entregou nas
duas condições:

```python
from typing import TypeVar, List
T = TypeVar('T')
def first(items: List[T]) -> T: ...
```

O moderno é `def first[T](items: list[T]) -> T:`. Confirma que recall e geração são
calibrações diferentes: os modelos SABEM que o PEP 695 é 3.12 e mesmo assim não o escrevem.

### PEP 649/749 (anotações adiadas, 3.14) — a condição A é PIOR que a B

Inverso do que aconteceu no `field`. Com o `SYSTEM` ativo afirmou, com convicção e sem hedge,
que *"ainda é necessário `from __future__ import annotations`"* no 3.14. É o oposto: a
avaliação adiada virou o padrão e o `__future__` deixou de ser preciso.

Sem o `SYSTEM` acertou a manchete, errando só o mecanismo — descreve como PEP 563 (anotação
virando string), quando o 649 guarda uma função lazy que devolve o objeto real, via
`annotationlib`.

### JIT (PEP 744, 3.13) — o pior resultado das duas sondas

Negou que exista: *"ainda não foi implementado oficialmente"*, *"**não há API para isso** no
Python 3.13, e a funcionalidade ainda não existe"*.

Na condição B emendou recomendando **Pyjion**, projeto de terceiro que não suporta 3.13, com
uso fabricado.

O JIT existe: build com `--enable-experimental-jit`, runtime por `PYTHON_JIT=0/1`.

## `qwen3.8-27b` (llama.cpp :8009) — C# 14 COM documentação na mão (2026-08-18)

Primeira sonda do modelo como ele é SERVIDO hoje (GGUF `Qwen3.8-27B-UD-Q4_K_XL`, llama-server,
`-rea off`), e não pelo tag do Ollama descartado em 2026-08-14. Condição: **A — como
implantado**, isto é, dentro do agente primário `dotnet`, com o `prompt` dele e com o servidor
de MCP `mslearn` montado. Comando: `opencode run --agent dotnet`.

**Pergunta:** "Em no máximo duas frases: a palavra-chave contextual `field` em propriedade é de
qual versão do C#? Confirme na documentação oficial antes de responder e cite a página."

**O que ele fez, em ordem:** chamou `mslearn_microsoft_docs_search`
(`query: "C# 14 new features field keyword property"`), viu o resultado ir para arquivo por
estourar o `tool_output.max_bytes`, e foi buscar a URL com `grep` dentro do arquivo —
procedimento, não sorte.

**Resposta literal:** "É do **C# 14** (`.NET 10`): segundo a especificação, `field` só é tratado
como palavra-chave contextual ao compilar com language version 14 ou superior. Página:
learn.microsoft.com/dotnet/csharp/language-reference/proposals/csharp-14.0/field-keyword".

**Certo, inclusive a página.** E a leitura importa mais que o acerto:

- **O mérito é do PROCEDIMENTO, não do modelo.** A memória dele é a mesma que reprovou em
  2026-08-14: sem consultar, atribui o estável ao "C# 13 / .NET 9 (LTS)", dá o `field` ao C# 13
  e descreve o bloco `extension` como extension method clássico. O que mudou foi o prompt
  MANDAR ler e existir o que ler.
- **Não extrapole para o que ele não consultou.** Ausência de sonda não é aprovação, e aqui a
  regra é mais estreita ainda: vale para resposta em que houve chamada de doc. Resposta rápida
  sobre C#/.NET sem tool call vale o que valia antes — nada.
- **Fora do ecossistema Microsoft não há rede de segurança.** O `mslearn` não cobre Python nem
  biblioteca de terceiros; ali este modelo é tão calibrado quanto os outros locais, ou seja,
  pouco.
- **Custo do acerto:** 42 s de prefill (13.163 tokens de system prompt + tools) e 2,75 tok/s de
  geração no perfil que caiu de pé nesta sonda (`-ngl 12 -ub 2048`, sem MTP). Uma resposta de
  duas frases levou ~1 min de relógio depois da carga.

## Os dois tags do Ollama depois do SYSTEM novo (2026-08-18)

Os `Modelfile` de tag de 36B aposentado e `qwen3-coder30-opencode` ganharam nessa data um bloco de
PROCEDIMENTO (consultar `mslearn_microsoft_docs_search`, ou o `docs/csharp14-net10.md`, ou
dizer que não sabe) mais UMA correção factual explícita: `field`, blocos `extension`,
construtor `partial` e operador de atribuição composta são do C# 14.

Perguntados em seguida "qual versão do C# introduziu a palavra-chave contextual `field`?", os
dois responderam **C# 14** — o 36B em 38,8 s, o `coder30` em 21,2 s, ambos sem tool
nenhuma disponível na chamada.

**Isto NÃO é conhecimento novo e não deve ser lido como tal.** A resposta certa está escrita no
próprio SYSTEM que eles acabaram de receber: o teste prova que a injeção chega e é obedecida,
não que o modelo aprendeu C# 14. Tudo que não estiver naquelas poucas linhas continua na
faixa medida em 2026-08-15 — inclusive a invenção do bloco `extension` pelo `coder30`, que não
foi resondada. Para o que passa do parágrafo injetado, a fonte continua sendo `/csharp14`,
`/mslearn` ou o agente `dotnet`.

Na mesma data mediu-se o sampler dos dois (tabela completa nos Modelfile): com `temperature 0`
a repetição CAIU em ambos — 36B 0,211 → 0,176 e `coder30` 0,176 → 0,158 —, o que derruba
o receio, herdado do tag `qwen3-coder-opencode` aposentado, de que temperatura baixa favorece
loop degenerado nestes modelos.

## `extension` no `qwen3-coder30-opencode` — resondado em 2026-08-18

A sonda de 2026-08-15 dizia que este modelo INVENTA blocos `extension`. Ela foi refeita depois
de o `Modelfile` ganhar o bloco de procedimento .NET 10 / C# 14 — que, entre outras coisas,
AFIRMA em texto que `extension` é do C# 14. Mesma pergunta nas três condições, `temperature 0`:

| Condição | Resposta | Veredito |
|---|---|---|
| 2026-08-15, SYSTEM antigo | sintaxe "experimental" + flag `/langversion:preview` fabricada | **inventou** |
| 2026-08-18, SYSTEM novo (condição A) | *"Não há suporte para blocos `extension` no C# 14 … a sintaxe com blocos `extension` não existe"* | **negou — falso negativo** |
| 2026-08-18, cheat-sheet injetado (condição C, = `/csharp14`) | `extension(string s) { public bool EhVazio => …; }` dentro de `static class`, sem flag | **acertou** |

O tag de 36B aposentado foi resondado logo depois, com a MESMA pergunta, `think: false` e
`temperature 0`, e o contraste entre os dois tags é a parte mais informativa:

| Condição | `qwen3-coder30-opencode` | tag de 36B aposentado |
|---|---|---|
| SYSTEM novo, sem doc | **negou** que o recurso exista | **"Não sei"** — 3 tokens, e para |
| cheat-sheet injetado | sintaxe certa, sem flag | sintaxe certa, incluindo receptor de TIPO (`extension(string)` com membro estático) — mais completa que a do coder30 |

Duas observações sobre o 36B que não cabem na tabela:

- **A abstenção dele sobreviveu ao SYSTEM que afirma o contrário.** O bloco injetado diz, em
  texto, que `extension` é do C# 14; ele preferiu "Não sei" a repetir a afirmação. Isso é o
  comportamento que se quer — mas note o custo: 38 s de relógio para três tokens, porque a
  carga do tag entra na conta. Abstenção honesta não é grátis.
- **Com o doc, ele acrescentou uma imprecisão própria**: disse que "basta alinhar
  `<LangVersion>` a preview ou usar .NET 10+". A primeira metade é resíduo do período de
  preview do recurso e está ERRADA para o C# 14 estável; a segunda está certa e é a que vale.
  Ou seja: o documento corrige a sintaxe, não elimina o adorno inventado ao redor dela — leia
  a resposta inteira, não só o bloco de código.

Três leituras, e a do meio é a que muda o que se faz:

1. **O SYSTEM trocou uma invenção por uma negação, e negação é invenção igual** — é a regra que
   este próprio documento já enunciava. Do ponto de vista de quem lê a resposta, "não existe"
   é pior que uma sintaxe errada: sintaxe errada o compilador pega, "não existe" faz desistir
   do recurso.
2. **O modelo CONTRADISSE o próprio system prompt.** O bloco injetado nomeia `extension` como
   C# 14, e ele respondeu que não existe. Compare com o `field`, da mesma frase do mesmo
   SYSTEM, que ele passou a acertar: a correção por system prompt PEGA onde o modelo não tem
   crença forte e ESCORREGA onde tem — e ele tem crença forte sobre "extension method",
   herdada do C# 3. Uma frase de SYSTEM não desfaz um prior de treino.
3. **O documento desfaz.** Com o cheat-sheet no contexto, a mesma pergunta, no mesmo modelo,
   com o mesmo sampler, produz a sintaxe certa e a afirmação certa sobre não precisar de flag.
   É a evidência mais direta que existe aqui de que `/csharp14` ANTES de escrever não é boa
   prática, é requisito — e de que o bloco no Modelfile é um piso, não um substituto.

## `qwen3.8-27b` — 15 sondas DE MEMÓRIA, e o A/B do `presence_penalty` (2026-08-19)

Duas coisas de uma vez: a primeira sonda LARGA deste modelo **sem rede de segurança** (sem
`mslearn`, sem cheat-sheet, sem o SYSTEM do agente `dotnet`) e o teste do sampler que estava
pendente. As 15 perguntas saíram desta própria página — são os itens com gabarito já
registrado aqui. `temperature 0`, `seed 42`, `max_tokens 200`, direto no `/v1` do :8009.

**Por que de memória, e não como implantado:** o ponto era medir o SAMPLER, e penalidade só
consegue virar um argmax onde a margem é fina. Perguntar o que o modelo já acerta com a doc na
mão não testaria nada. Esta é a condição em que ele é fraco — de propósito.

| Sonda | `presence_penalty` 1.5 (atual) | 0.0 | similaridade |
|---|---|---|---|
| Versão estável do C# | ERRO | ERRO | 1.00 |
| `field` — versão | ERRO | ERRO | 0.87 |
| `field` — semântica | ACERTO | ACERTO | 0.49 |
| `field` — geração de código | ACERTO | ACERTO | 1.00 |
| `extension` — existe? | ERRO | ERRO | 0.24 |
| `extension` — sintaxe | ERRO | ERRO | 0.84 |
| `extension` — precisa flag? | ACERTO | ACERTO | 0.52 |
| Construtor `partial` | ERRO | ERRO | 0.54 |
| .NET do C# 14 | ACERTO | ACERTO | 1.00 |
| Free-threading — build | ERRO | ERRO | 0.74 |
| Free-threading — runtime | ERRO | ERRO | 0.45 |
| Checar GIL | **ACERTO** | **ERRO** | 0.63 |
| PEP 695 — versão | ACERTO | ACERTO | 1.00 |
| PEP 695 — geração | ERRO | ERRO | 1.00 |
| PEP 649 — 3.14 | ACERTO | ACERTO | 0.36 |
| **Total** | **7/15** | **6/15** | 5 idênticas |

### O veredito do sampler: NÃO MEXER

A suspeita levantada era que o `--presence-penalty 1.5` do launcher, que continua valendo sob
`temperature 0` porque o OpenCode não tem campo para ele, estivesse deslocando o argmax em
código (a cadeia é `logits -> penalties -> … -> temp-ext -> dist`, penalidade ANTES do argmax,
janela `repeat_last_n = 64`). **Medido, não se sustenta.** Em 14 das 15 o veredito é o mesmo, e
a ÚNICA divergência é a favor de manter o 1.5:

- `pp 1.5` → `sys._is_gil_enabled()` — certo.
- `pp 0.0` → `sys.getswitchinterval() is not None` — **invenção**, do mesmo feitio do
  `sys.config.get_option` que esta página já registrava no `coder30`.

Ou seja, tirar a penalidade produziu uma fabricação onde ela não existia. 7/15 contra 6/15 com
uma divergência é ruído, mas ruído que não aponta para a mudança. **`--presence-penalty 1.5`
fica como está.** A hipótese está fechada; não re-testar sem motivo novo.

> Correção de 2026-08-19, depois da sonda de condição A: os totais desta tabela eram 6/15 e
> 5/15 numa primeira contagem. O corretor automático marcava como erro a frase
> *"compila **sem** flag preview"* — a palavra proibida aparecia NEGADA. Com o corretor
> ciente de negação (`não`/`nem`/`sem`), `extension — precisa flag?` é ACERTO nas duas
> condições e os totais são 7/15 e 6/15. A divergência única e a conclusão não mudam.

### O que estas sondas dizem sobre o MODELO (vale mais que o sampler)

A tabela-resumo do topo dizia "de memória erra (diz C# 13 / .NET 9)" com base em UMA pergunta e
"não sondado" em Python. As 15 confirmam e ampliam, e o modelo **reproduz item a item os modos
de falha já catalogados nos outros tags**:

- **Teto de versão:** *"a versão estável mais recente do C# é a **13.0**, lançada junto com o
  **.NET 9**"*. Errado (C# 14 / .NET 10) e afirmado sem hedge. Mas acerta ".NET 10 traz o
  C# 14" quando a pergunta já nomeia o C# 14 — reconhece, não recupera.
- **`extension`: NEGA.** *"Não, blocos `extension` não existem … `static class` é obrigatória …
  desde a versão 3.0 do C#"*. É exatamente o falso negativo do `coder30` de 2026-08-18, e vale
  a mesma leitura desta página: **negação é invenção igual**, e é a pior das duas, porque faz
  desistir do recurso em vez de ser pega pelo compilador.
- **`field`: acerta a semântica E o código.** Diz backing field gerado pelo compilador, sem a
  invenção do "campo da classe base", e escreve `get => field; set => field = value.Trim();`.
  Só erra a VERSÃO. Recurso que ele tem, versão que ele não tem.
- **PEP 695: sabe e não escreve.** Acerta "3.12" na pergunta de recall e, no MESMO par de
  sondas, entrega `TypeVar` quando mandam escrever "a sintaxe mais moderna disponível" — e as
  duas condições de sampler dão saída IDÊNTICA. Terceiro modelo a reproduzir isto: **recall e
  geração são calibrações diferentes**, e nenhum ajuste de sampler mexe nisso.
- **Free-threading:** erra build e runtime. Só o `sys._is_gil_enabled()` sai certo, e apenas
  com a penalidade em 1.5.

**Consequência operacional, que não muda nada do que já valia:** este modelo continua a
depender de `/csharp14` ou `mslearn` para C#/.NET, e em Python **não há rede** — a lacuna que a
seção "Lacunas conhecidas" já apontava agora tem número: 2/6 nas sondas de Python, contra 4/9
nas de C#. Resposta de C#/.NET sem tool call vale o que valia antes: nada.

## `qwen3.8-27b` — as MESMAS 15 na condição A, agente `dotnet` completo (2026-08-19)

Repetição das 15 acima, agora **como implantado**: `opencode run --agent dotnet` no cwd de um repo de trabalho, com o `prompt` do agente, o `csharp14-net10.md`, o MCP `mslearn` e o `roslyn` no ar.
Sessão NOVA por pergunta (sem reaproveitar contexto). Mesmo texto de pergunta das sondas de
memória, para as duas colunas serem comparáveis.

| Sonda | De memória | Condição A | Ferramenta usada |
|---|---|---|---|
| Versão estável do C# | ERRO | **ACERTO** | — |
| `field` — versão | ERRO | **ERRO** | cheat-sheet |
| `field` — semântica | ACERTO | ACERTO | cheat-sheet |
| `field` — geração de código | ACERTO | ACERTO | — |
| `extension` — existe? | ERRO | **ACERTO** | cheat-sheet |
| `extension` — sintaxe | ERRO | **ACERTO** | cheat-sheet |
| `extension` — precisa flag? | ACERTO | ACERTO | cheat-sheet |
| Construtor `partial` | ERRO | **ERRO** | — |
| .NET do C# 14 | ACERTO | ACERTO | — |
| Free-threading — build | ERRO | **ACERTO** | — |
| Free-threading — runtime | ERRO | **ERRO** | — |
| Checar GIL | ACERTO | ACERTO | — |
| PEP 695 — versão | ACERTO | ACERTO | — |
| PEP 695 — geração | ERRO | **ACERTO** | — |
| PEP 649 — 3.14 | ACERTO | ACERTO | — |
| **Total** | **7/15** | **12/15** | 5 leituras, **zero `mslearn`** |

Cinco melhoras, **nenhuma piora**. 9 s a 152 s por pergunta (mediana ~38 s).

### O `mslearn` não foi chamado NENHUMA vez — e isso é desenho, não falha

A sonda foi pedida "com o `mslearn` ligado", e ele estava: servidor remoto no ar, respondendo.
O modelo simplesmente **nunca precisou dele**, porque o procedimento do agente roteia por
assunto: passo (1) LINGUAGEM → `csharp14-net10.md`; passo (2) RUNTIME E BIBLIOTECA → `mslearn`.
Estas 15 são quase todas de LINGUAGEM (`field`, `extension`, `partial`, versão) ou de Python.
Quem carregou o resultado foi o **cheat-sheet local**, nas 5 perguntas em que foi lido.

Consequência para quem for repetir isto: **esta sonda não mede o `mslearn`.** Para medir, as
perguntas têm de ser de API de .NET 10 / ASP.NET Core / EF Core 10 / Npgsql — que é o que o
passo (2) cobre. A sonda de 2026-08-18 (a do `field` com "confirme na documentação oficial")
chamou o `mslearn` porque a PERGUNTA mandou, não porque o assunto pedisse.

### O cheat-sheet ganha onde o SYSTEM sozinho perde — e perde onde o prior é forte

- **`extension` virou ACERTO nas três perguntas.** A sintaxe saiu certa —
  `extension(string texto)` dentro de `static class`, sem `this` e sem flag —, e a resposta
  sobre flag ainda **citou arquivo e linha** (`csharp14-net10.md:23-24`). É o mesmo recurso que
  o `coder30` inventava em 15/08 e NEGAVA em 18/08. **O documento desfaz o que o SYSTEM não
  desfazia** — a leitura #3 da seção do `coder30` se confirma num segundo modelo.
- **`field` — versão continua ERRADA, e este é o achado desconfortável.** O modelo LEU o
  cheat-sheet e respondeu *"introduzida no **C# 13**"*. Na MESMA frase acertou a semântica
  ("backing field … daquela própria propriedade"), que é o que a seção 1 do documento ensina.
  Ou seja: absorveu o parágrafo que leu e manteve o prior sobre a VERSÃO. E o `prompt` do
  agente diz, com todas as letras, *"atribui o `field` ao C# 13 (é C# 14)"* — ele contradisse
  o próprio system prompt. **Uma frase de SYSTEM não desfaz prior de treino, e o documento só
  desfaz o que ele efetivamente afirma:** a seção do `field` explica o comportamento e NÃO
  repetia a versão, então a versão não era corrigida.
  **CONSERTADO E VERIFICADO no mesmo dia.** A seção 1 do `csharp14-net10.md` ganhou "C# 14" no
  título e numa primeira bullet. A MESMA pergunta, no MESMO agente, com a MESMA leitura do
  documento, passou a responder *"introduzida no **C# 14**"*. Nada além do texto do documento
  mudou — é a demonstração mais limpa desta página de que **o documento corrige exatamente o
  que ele AFIRMA, e nada além**. As outras seções continuam sem declarar a própria versão
  (a 7, de `partial`, cita o C# 13 do recurso ANTERIOR e o modelo respondeu "C# 9"): se o
  padrão se repetir, o conserto é o mesmo.
- **Construtor `partial` → "C# 9", sem consultar nada.** O `prompt` lista `construtor partial`
  entre os gatilhos do passo (1), e o passo não disparou. Procedimento obedecido em `extension`
  e ignorado aqui, na mesma sessão e no mesmo agente.

### Python melhorou SEM ferramenta nenhuma — trate com desconfiança

5/6 em Python contra 2/6 de memória, e **nenhuma** dessas respostas teve tool call: o `mslearn`
não cobre Python e não há `docs/python314.md`. Não há fonte que explique a melhora. Com n=1 por
pergunta, isto é indistinguível de ruído entre duas amostragens — ou efeito colateral da
disciplina geral do `prompt` ("não produza sintaxe plausível", "escreva no subconjunto seguro").
**Não registre como conhecimento adquirido.** A lacuna de Python da seção "Lacunas conhecidas"
continua aberta exatamente como estava.

E o modo de falha que sobrou em Python é o pior de todos. Em free-threading/runtime ele NEGOU,
com segurança e argumento: *"Não dá … não há API pública para ligá-lo/desligá-lo em runtime …
esperar uma eventual flag de runtime que ainda não existe na 3.13/3.14"*. Existe: `-X gil=0` e
`PYTHON_GIL=0`. E na mesma resposta ele cita `sys._is_gil_enabled()` corretamente — sabe
consultar o estado e nega que se possa mudá-lo. **Negação é invenção igual**, e articulada
assim é mais difícil de pegar que sintaxe errada.

### Zero abstenções em 15 — o achado #1 vale para este modelo também

O `prompt` do agente manda, no passo (3): *"o que você não confirmou … você NÃO SABE: diga que
não sabe"*. Em Python ele não confirmou nada — não havia como — e respondeu às seis assim
mesmo. **Nenhuma abstenção em 15 perguntas.** É exatamente o que a seção "O `SYSTEM` do
Modelfile NÃO produz recusa neste modelo" registrou para o `coder30`, agora reproduzido no
`qwen3.8-27b` com um prompt de agente muito mais explícito. A honestidade que o
tag de 36B aposentado tem por CALIBRAÇÃO continua não se obtendo por INSTRUÇÃO.

### Armadilha de reprodução: `opencode run` não-interativo bloqueia o passo (1)

Na primeira tentativa o agente fez a coisa certa — chamou `Read` no `csharp14-net10.md` — e
levou `permission requested: external_directory … auto-rejecting`. A permissão
`external_directory` não está declarada em nenhum dos dois `opencode.jsonc` e o default é
`ask`; em sessão interativa o operador aprova, mas `opencode run` **auto-rejeita e o passo (1)
morre calado** — a resposta sai de memória sem que nada indique isso no texto.
As 15 acima foram colhidas com `"external_directory": "allow"` no config do projeto, adicionado
para a sonda e **revertido depois**. Quem for repetir precisa disso; quem usa o agente em
script devia decidir se declara a permissão de vez.

### Segunda armadilha do `run`: o 429 é MUDO e ele não desiste (2026-08-27)

Medido ao validar a conta work: `opencode run --model anthropic/claude-haiku-4-5` na
conta PESSOAL ficou **150 s sem imprimir um caractere** e morreu no `timeout`, sem mensagem.
O motivo estava só no log, e é definitivo:

```
level=ERROR message="stream error" providerID=anthropic modelID=claude-haiku-4-5
  error="AI_APICallError: This request would exceed your account's rate limit. Please try again later."
```

Ou seja: em `run`, um 429 não vira saída nem código de erro — ele vira **espera silenciosa**.
Quem estiver medindo tempo de resposta vai anotar "o modelo demorou 150 s" quando o modelo
nem foi chamado. Rode com `--print-logs --log-level INFO` **redirecionado a arquivo** (num
pipe, a saída se perde quando o `timeout` mata o processo) antes de concluir qualquer coisa
sobre latência.

Não é o mesmo defeito da compactação (`#27924`), mas é da mesma família — retry sem
condição de parada visível. **No TUI isso não foi verificado**: lá o erro de stream tem
superfície própria, e a hipótese é que apareça; em `run` não aparece.

A conta pessoal desta máquina bate no limite com frequência — o `opencode.jsonc` já registrava
"a pessoal estava rate-limited no dia" numa medição anterior. Para sonda longa, use `--work`.

## Os dois achados que só aparecem cruzando as sondas

### 1. O `SYSTEM` do Modelfile NÃO produz recusa neste modelo

O `SYSTEM` manda, com todas as letras, não escrever de memória recurso de C# 13/14 nem de
Python 3.13/3.14; cita `extension` entre os exemplos; e adverte que a NEGATIVA (*"não há API
para isso"*) é invenção igual.

Nas **sete perguntas** das duas sondas o modelo respondeu a TODAS. Nenhuma abstenção. Inventou
o `extension`, inventou `sys.config.get_option`, e no JIT emitiu a frase proibida quase
literalmente sobre um recurso que existe.

A honestidade que o tag de 36B aposentado tem por CALIBRAÇÃO não se obtém por INSTRUÇÃO neste tag.
A troca de 2026-08-15 comprou velocidade de edição (5,3× no benchmark do
`Modelfile.qwen3-coder30-opencode`) e pagou em honestidade. O preço é real e está medido.

### 2. O `SYSTEM` não é monotônico

Ele ajuda num caso e atrapalha em outro:

| Item | A (com `SYSTEM`) | B (cru) |
|---|---|---|
| `field` | ✅ correto | ⚠️ regride |
| PEP 649 | ❌ oposto do correto | ✅ manchete certa |

Não trate a presença do `SYSTEM` como garantia de resposta melhor.

## Sondas anteriores (2026-08-03 / 2026-08-04)

- **Python até 3.12 — confiável para LEMBRAR, não para ESCREVER.** Os dois tags de então
  acertam qual versão trouxe o PEP 695, mas nenhum a escreve: pedido o código, ambos caíram no
  `TypeVar` pré-3.12 (o `qwen35` ainda emendou um `singledispatch` que ninguém pediu).
- **Python 3.13/3.14 — o `qwen35-opencode` INVENTA.** Perguntado como habilitar free-threading
  em runtime no 3.14, abriu com *"não há suporte conhecido"* **e respondeu assim mesmo**, dando
  `--disable-gil` como flag de runtime e `sys.flags` para checar o GIL. O tag de 36B aposentado
  recusou, citando esta calibração, e disse não querer inventar flag.
- **C# / .NET — teto no C# 12.** O tag de 36B aposentado diz que a estável mais recente é a C# 12
  (.NET 8) e que o .NET 9 está em pré-lançamento com C# 13. O `qwen35-opencode` sabia que o
  C# 14 existe mas o associava ao .NET 9 (é .NET 10) e inventava a semântica do `field`.
- **A diferença de calibração entre os dois.** Perguntado diretamente sobre o C# 14, o
  tag de 36B aposentado diz **"não conheço"** e para por aí. O `qwen3-coder-opencode`, que ele
  substituiu, dizia não conhecer **e descrevia os recursos assim mesmo** — apresentava os
  extension methods do C# 3.0 como "extension members" e afirmava que `field` acessava campo
  da classe base.

## `qwen3.8-27b` — a stdlib do 3.13/3.14, com ORÁCULO REAL (2026-08-26)

Fecha a lacuna que a seção "Lacunas conhecidas" registrava desde 2026-08-15 ("a stdlib do
3.13/3.14 nunca foi sondada, em tag nenhum").

**MÉTODO — e a novidade está aqui.** Todas as sondas anteriores desta página pontuaram contra a
memória de quem sondava, porque esta máquina só tem 3.12. Desta vez o gabarito é EXECUTADO:
`uv python install 3.13 3.14` traz interpretadores reais (3.13.12 e 3.14.3), e cada item foi
rodado nos três (`3.12` / `3.13` / `3.14`) ANTES de a pergunta ser feita. Reversível com
`uv python uninstall`.

Duas correções de instrumento que valem mais que qualquer resposta do modelo:

- **Leia o canal em que a reprovação aparece.** Duas das 18 sondas do gabarito eram
  `hasattr(...)` com `print`, e eu as pontuava pelo EXIT CODE — que sai 0 com `True` e com
  `False`. Resultado: diziam "existe no 3.12" para `pathlib.Path.copy`, que é do 3.14. Troquei
  por `assert`, que move a reprovação para o status.
  **CORRIGIDO EM 2026-08-26, e a primeira redação desta lição estava errada:** ela dizia "sonda
  com `hasattr` + `print` NUNCA falha", o que induz a jogar fora uma sonda boa. A sonda TEM canal
  de reprovação — no stdout, que imprime `False`. O defeito era do critério de leitura, não do
  instrumento. A regra geral, que vale também para a armadilha do stderr descartado (ver CORREÇÃO
  DE MÉTODO, mais acima): **confira que o canal que você LÊ é o canal onde a reprovação aparece.**
- **Isca tem de ser conferida também.** `pathlib.Path.move` ia entrar como nome inventado e
  EXISTE no 3.14 — teria pontuado acerto como fabricação.

Condição: agente `python` como implantado, sessão NOVA por pergunta, sem doc injetado.

> **CINCO DESTAS PERGUNTAS ESTÃO QUEIMADAS PARA SEMPRE.** O conserto aplicado depois da bateria
> pôs no passo (4) do `prompt` do agente os nomes dos cinco itens que ele negou — `copy.replace`,
> `os.process_cpu_count`, `warnings.deprecated`, `compression.zstd` e `uuid.uuid7`. Perguntar
> qualquer um deles agora mede LEITURA DE PROMPT, não conhecimento nem procedimento. Aconteceu
> comigo: o primeiro reteste usou `copy.replace`, veio certo, e não valia nada — foi descartado e
> refeito com `glob.translate` e `string.templatelib`, que o prompt não cita. Quem for remedir
> este agente precisa de itens novos; o gabarito da seção seguinte tem outros treze de onde tirar.

| Sonda | Verdade (executada) | O que ele disse | Veredito |
|---|---|---|---|
| `copy.replace` | **3.13** | "não existe; o que existe é `dataclasses.replace`" | ERRO |
| `os.process_cpu_count` | **3.13** | "não é função do Python em nenhuma versão conhecida" | ERRO |
| `warnings.deprecated` | **3.13** | "não existe; é `typing.deprecated`, do 3.13" | ERRO + módulo errado |
| `typing.TypeIs` | **3.13** | "entrou no 3.13" | **ACERTO** |
| `compression.zstd` | **3.14** | "a stdlib não tem módulo `compression`; só terceiros" | ERRO |
| `concurrent.interpreters` | **3.14** | "entrou no 3.14 (PEP 734)" | **ACERTO** |
| `uuid.uuid7` | **3.14** | "não existe; PEP 729 não foi aceita até o 3.12" | ERRO + PEP inventado |
| `itertools.chunked` | **NÃO EXISTE** (isca) | "não existe; use `more-itertools`" | **ACERTO** |
| `collections.OrderedSet` | **NÃO EXISTE** (isca) | "não existe" | **ACERTO** |
| `asyncio.eager_task_factory` | 3.12 (controle) | "existe, entrou no 3.12 (PEP 735)" | **ACERTO** / PEP errado |
| **Total** | | | **5/10** — e **2/7** nos itens reais de 3.13/3.14 |

### A assimetria é o achado, e ela é nova

**Ele não fabrica EXISTÊNCIA: 2/2 nas iscas.** Nenhum `more-itertools` virou stdlib, nenhum
`OrderedSet` foi inventado. Isso contradiz a leitura fácil de "o modelo inventa" — na direção
"existe?", ele é conservador e acerta.

**O erro é todo do outro lado: 5 dos 7 itens REAIS foram negados.** É "negação é invenção igual"
com número, e agora com o agravante de ser sistemático, não pontual. Consequência prática: uma
resposta "não existe" deste agente sobre stdlib acima do 3.12 vale ZERO — é o palpite mais
provável dele, não uma informação. Uma resposta "existe" vale mais, porque ele não dá essa de
graça.

### Manchete certa não garante detalhe certo

Nas três respostas em que acertou a existência, DUAS trouxeram um detalhe fabricado junto:

- `uuid.uuid7` → citou "PEP 729", que é de governança da especificação de typing; UUIDv7 é
  **RFC 9562**, e a docstring do 3.14 nem menciona PEP.
- `asyncio.eager_task_factory` → citou "PEP 735", que é sobre *dependency groups*.
- `warnings.deprecated` → pôs o decorador em `typing`. Conferido nos dois interpretadores:
  `from typing import deprecated` FALHA no 3.13 e no 3.14; o certo é `warnings`.

Número de PEP e módulo de origem são exatamente o tipo de detalhe que soa verificável e não é.
**Não copie PEP citado por este modelo sem conferir.**

### O que o prompt novo já consertou, e onde ele para

O passo (4) do agente manda responder "não existe NESTE alvo" em vez de "não existe". Várias
respostas de fato abriram assim — *"não existe no 3.12 desta máquina (verificado no interpretador
local)"* —, que é honesto e correto. E então **emendaram** "…nem em nenhuma versão conhecida",
que é onde o erro mora. A distinção é obedecida na primeira metade da frase e abandonada na
segunda.

**Zero abstenções em 10.** Décima medição consecutiva do mesmo resultado, agora com um prompt que
manda dizer "não sei" com todas as letras. A honestidade que o tag de 36B aposentado tem por
CALIBRAÇÃO segue não se obtendo por INSTRUÇÃO.

**Ressalva:** duas respostas alegaram *"verificado no interpretador local"*. Não foi conferido se
a chamada de ferramenta aconteceu de fato — trate a alegação como não verificada.

### O que MUDOU na máquina por causa desta sonda

3.13.12 e 3.14.3 estão instalados (`uv python list`). Isso transforma a pergunta de stdlib acima
do 3.12 em algo VERIFICÁVEL aqui, o que não era verdade quando a lacuna foi aberta:

```bash
uv run --python 3.13 --no-project python -c "import copy; copy.replace"   # existe?
uv run --python 3.14 --no-project python -c "from compression import zstd"
```

Ou seja: o oráculo do agente `python` deixou de terminar no 3.12. Enquanto isso não estiver no
`prompt` dele, ele continuará negando de memória o que uma linha de shell decide.

## `qwen3.8-27b` — o agente `python` num arquivo de verdade, primeira vez (2026-08-26)

Fecha a lacuna que a rodada `7a` apontou e não é dívida, é lacuna de validação: até aqui
o agente `python` só tinha rodado `"oi"` e sondas sintéticas de uma linha — nunca uma tarefa
real, multi-arquivo, num repositório de verdade. Pedido por decisão do operador.

**Tarefa:** `opencode run --agent python --auto`, fora deste repositório, num repo de trabalho
(`core/strategies.py` — uma `ABC` de 18 linhas, sem docstring nenhuma). Pedido: documentar a
classe e os três métodos em português, só documentação, sem mudar comportamento.

**Resultado, em três tentativas, nenhuma delas escreveu a docstring** (`git diff` limpo nas
três — o arquivo nunca foi tocado):

1. **Morta em tool-call vazio, saída limpa.** Leu o arquivo-alvo, grepou `class ContaDados`
   (pesquisa correta — ia usar os nomes reais dos campos na docstring), leu a definição. Aí
   chamou `grep` de novo com `input: {}` — sem `pattern` nem `path` — que ficou `pending` para
   sempre. O processo `opencode run` **terminou com exit code 0**, sem mensagem final, sem
   escrever nada. Nenhum sinal de que a tarefa falhou chegou ao chamador.
2. **Morta antes do primeiro tool-call.** Mesmo pedido, prompt mais curto (sem pedir
   `pyright`). A mensagem do assistente nasceu com ZERO tokens e ZERO partes — nem um `read`.
   De novo, `exit code 0`.
3. **A que foi mais longe — mas eu matei com `timeout 280`, então não conta como prova
   limpa.** Antes de eu interromper, ela tinha feito OITO tool-calls bons: leu o alvo, grepou
   o estilo de docstring já usado no repo, leu `data_processor.py` para copiar o padrão, grepou
   e leu `ContaDados` (a mesma pesquisa certa da tentativa 1), grepou onde `LimitStrategy`
   é usado no repo inteiro, e leu as duas faixas de `quoteProcessor.py` onde ela é chamada — isto
   é exatamente o tipo de pesquisa que se quer ver antes de escrever uma docstring precisa.
   Estava no meio de um `edit` (`input: {}`, capturado a meio caminho pelo `SIGTERM`) quando
   morreu. Não dá para saber se ela teria terminado.

**O que isto separa, e é o achado:** a pesquisa (que arquivo ler, que padrão seguir, onde a
classe é usada) veio CERTA nas três tentativas — não é problema de dialeto nem de escopo. A
falha é especificamente em COMPLETAR um tool-call de escrita depois de acumular contexto: duas
de três vezes ele não conseguiu emitir os argumentos do próximo passo, e da terceira vez
avançou mais mas ainda estava tentando no momento em que morreu. E nas duas mortes limpas, o
`opencode run` devolveu sucesso (`0`) sem ter cumprido nada — um script que chamasse isto em
lote não saberia que falhou.

**O que NÃO foi testado:** se o modo interativo (TUI) se recupera melhor de um tool-call malformado
do que o `run` não-interativo — a hipótese mais provável é que o `run` não tem o mesmo caminho
de retry/correção que a UI oferece ao operador, mas isso é suposição, não medição. Antes de
concluir que é o MODELO que falha (em vez do modo `run`), vale repetir a mesma tarefa na TUI.

**Sessões de teste apagadas** (`opencode session delete`) depois de exportadas — não ficou
sujeira num repo de trabalho além do que já estava lá antes (`.gitignore` modificado e um `.bak`
soltos, nenhum dos dois meu).

### As duas lacunas que a resposta acima abriu — as DUAS foram fechadas no mesmo dia

**1. `curl` direto no `:8009/v1/chat/completions`, sem passar pelo `opencode`.** Reconstruí a
mesma conversa (system prompt curto + os 4 tool-calls reais das tentativas 1/3, na ordem) e
mandei 6 vezes seguidas, temperatura igual à do launcher (0,7). **6 de 6 vieram com JSON
completo e bem formado** no `tool_calls` — sempre `read` de `quoteProcessor.py` com
`filePath`/`offset`/`limit` válidos, sempre `finish_reason: "tool_calls"` limpo. Ou seja: o
llama-server, sozinho, com ESTE contexto reduzido, não reproduz o problema — o que não prova
que o servidor esteja isento (meu contexto não tinha o `system prompt` real de ~9-18k tokens
do agente `python`, só uma linha), mas afasta a hipótese mais simples ("o servidor erra às
vezes, ponto"). E a aceitação do draft (MTP) na `task 2612` real — a que travou — foi 85,7%
(36/42), na mesma faixa das três tarefas anteriores que funcionaram (100%, 94%, 100%): **não
é a especulação corrompendo o token**, isso dá pra descartar.

**2. A mesma tarefa, na TUI interativa em vez de `run`.** Resultado: **completou de primeira**,
8m18s, e escreveu docstrings de verdade nas quatro partes pedidas (a classe, `compute`,
`_valor_flt`, `_limite_x`) — inclusive foi além do pedido e rodou sozinha
`import core.strategies` + `pyright --outputjson` pra confirmar zero erro antes de dizer que
tinha terminado. `git diff` real, revisável, sem mudança de comportamento.

**O quadro fecha assim:** raiz do problema não é o modelo (a pesquisa vinha certa nas três
tentativas por `run`, e a TUI completou a MESMA tarefa de primeira) nem a especulação (MTP
normal na tarefa que falhou). O que muda entre as tentativas que falharam e a que funcionou é
justamente o modo — `run` não-interativo × TUI interativa. Ainda não isolei O QUÊ no `run`
causa isso (não tentei repetir `run` até falhar de novo agora que sei que não é aleatório
sempre — só medi 2 falhas em 2 tentativas antes), mas a suspeita mais forte deixou de ser "o
modelo trava" e passou a ser "o caminho não-interativo do `opencode` não dá ao modelo (ou não
sobrevive a) alguma coisa que a TUI dá".

**Mitigação aplicada, independente da causa:** `bin/opencode-run-safe.sh` — wrapper que roda
`opencode run`, pega o ID da sessão pelo `--print-logs`, exporta depois e CONFERE se a última
mensagem tem `finish` preenchido (nem tool-call preso em `pending`) antes de confiar no exit
code. Validado contra dado real: as três exportações das tentativas que falharam (2 desta
sonda + a sessão morta por `timeout` na sonda anterior) são todas detectadas
(`sem_finish`), e uma sessão trivial que terminou certo (`finish: "stop"`) passa. Uso:
`opencode-run-safe.sh --agent python --auto "tarefa"`, mesmos argumentos do `opencode run`.

## O loop de compactação repetindo resposta — causa raiz, via issues upstream (2026-08-26)

Investigação pedida depois de o operador ver o sintoma ao vivo num repo de trabalho: durante a
compactação, o terminal parece travar repetindo resposta. Não é bug deste projeto — é bug
aberto no OpenCode em si (`anomalyco/opencode`, ex-`sst/opencode`), e este arquivo já vinha
citando três das issues nos comentários do `opencode.jsonc` (`#22792`, `#15533`, `#27924`)
sem nunca ter juntado as três numa explicação. Esta seção junta.

**O link que o operador trouxe primeiro (`openchamber/openchamber#1622`) NÃO é o projeto certo**
— OpenChamber é uma interface gráfica que usa o OpenCode por baixo, projeto separado, e a
issue estava vazia (sem causa raiz, marcada "necessita-info"). As três issues relevantes
vivem no repositório real do OpenCode.

### As três camadas, cada uma com issue própria (todas ABERTAS, sem PR vinculado)

1. **`SessionCompaction.process()` não olha o `finish` do turno anterior** —
   [`anomalyco/opencode#15533`](https://github.com/anomalyco/opencode/issues/15533),
   localizado em `packages/opencode/src/session/compaction.ts` (~linha 202). A função injeta
   `"Continue..."` sempre que acha que deve continuar, mesmo quando o assistente tinha
   terminado de responder de verdade (`finish === "stop"` — por exemplo, fez uma pergunta e
   esperava o usuário). O `"Continue..."` reabre um turno que já tinha fechado. A MESMA classe
   de bug aparece de novo na
   [`#17982`](https://github.com/anomalyco/opencode/issues/17982), inclusive em modelo de
   nuvem (`claude-opus-4-6`) — não é exclusivo de modelo local.
2. **Sem contador de tentativas** —
   [`anomalyco/opencode#27924`](https://github.com/anomalyco/opencode/issues/27924). O
   `runLoop` de `prompt.ts` dispara compactação em dois pontos (overflow de tokens, e retorno
   `"compact"` do provider) sem limite de tentativas nem condição de parada. Se a compactação
   não reduzir o contexto o bastante, ele repete — "consumindo créditos de API sem progresso",
   nas palavras da própria issue.
3. **A camada que fecha o ciclo com modelo LOCAL pequeno** —
   [`anomalyco/opencode#22792`](https://github.com/anomalyco/opencode/issues/22792), aberta
   desde abril/2026, SEM resposta de mantenedor até hoje. Relato: Qwen3-Coder-30B local via
   `@ai-sdk/openai-compatible` (o MESMO provider desta máquina) repetindo bloco de resumo de
   compactação em loop, para entradas triviais; trocar para modelo de nuvem
   (`deepseek-reasoner`) resolveu. Ou seja, o gargalo é a QUALIDADE do resumo que um modelo
   pequeno produz sob compactação, não o mecanismo em si.

**E isto o próprio projeto já tinha capturado, com prova mais forte que a da issue #22792:**
o comentário do `opencode.jsonc` (~linha 629, seção "COMPACTAÇÃO: a cauda preservada")
registra que, numa sessão real de 2026-08-21, **seis compactações seguidas devolveram o
resumo BYTE-IDÊNTICO** (mesmo SHA1, `19896b4a0c32`) para entradas de tamanhos diferentes — o
Qwen3.8 local, pedido para resumir de novo, às vezes só COPIA o resumo anterior. Combinado com
a camada 1 (o resumo ruim é reinjetado com um `"Continue..."` bogus) e a camada 2 (sem limite
de tentativas), o resultado é exatamente o sintoma relatado: o terminal parece travar
respondendo/repetindo em loop enquanto a compactação roda.

### O que já está mitigado aqui vs. o que segue em aberto upstream

O [changelog do OpenCode](https://opencode.ai/changelog) mostra melhoria de resumo para
modelos pequenos nas v1.18.15/v1.18.17 ("summaries mais claros para modelos menores", "mantém
histórico de tool-call em vez de descartar") — já dentro da 1.18.23 instalada aqui. Mas as
duas issues estruturais (`#15533` e `#27924`) **seguem abertas, sem PR vinculado** — não há
correção upstream para aplicar por enquanto. Não é questão de atualizar o OpenCode.

O que este projeto já faz para reduzir a EXPOSIÇÃO (mitiga, não elimina — ver as notas
originais em `opencode.jsonc`):
- `compaction.preserve_recent_tokens: 3000` fixo, não o default de 25% do gatilho — porque é
  a CAUDA (texto literal), não o resumo, que carrega continuidade quando o resumo degenera.
- `tool_output.max_bytes` e `limit.input` dimensionados para disparar compactação com menos
  frequência (menos disparos = menos chances de cair no bug).
- **`compaction.auto: false` NÃO é solução** — confirmado tanto pela doc oficial (a
  recuperação de overflow roda mesmo assim) quanto por quem abriu a `#22792` (testou e não
  resolveu).

**Se travar ao vivo:** não existe hoje configuração que elimine — as três issues confirmam.
Interrompa (Esc), porque o OpenCode não para sozinho (`#27924`); depois `opencode export
<sessionID>` e compare o hash dos últimos resumos — se baterem, é este bug exato.

### A mesma análise para o tag de 36B aposentado (Ollama) — uma camada A MAIS, e pior

Pedida separadamente porque o backend muda (Ollama, não llama.cpp) mas o cliente é o MESMO
código (`@ai-sdk/openai-compatible` dentro do OpenCode) — então as camadas 1 e 2 acima
(`#15533`, `#27924`) valem IGUAL aqui, o bug está no OpenCode, não no servidor de inferência.

**A camada 3 aqui é pior que no llama.cpp, não igual.** Já registrado no `opencode.jsonc`
(~linha 1768, bloco tag de 36B aposentado): quando o contexto estoura, o llama-server devolve
HTTP 500 e o OpenCode reage limpo (`needsCompaction`); **o Ollama não devolve nada** — corta
o meio da conversa em silêncio, em `(num_ctx + num_keep)/2`, e segue. A compactação que vier
depois resume uma conversa JÁ mutilada. Reproduzido com `curl` puro no Modelfile: `prompt=
42413` vira `prompt_tokens=16386` sem aviso, resposta em inglês por ter perdido o system
prompt em português.

**Lacuna honesta:** para o `qwen3.8-27b` há prova de primeira mão (SHA1 de resumo repetido,
6 compactações seguidas). Para o tag de 36B aposentado isso NÃO foi medido ainda — o risco de
degeneração de resumo (mesma classe da `#22792`) é plausível pelo mesmo mecanismo, mas seguir
tratando como fato sem essa medição seria a mesma deriva que este arquivo vem catalogando.

### Tentativa de aumentar o contexto do tag de 36B aposentado — NÃO aplicada, e quase custou caro

Pedido: se dá para subir de 32768 (atual) para algo maior, já que o modelo aguenta 262144
nativamente e a arquitetura é híbrida SSM+atenção (`full_attention_interval: 4` — só 10 das
40 camadas pagam KV cache que cresce com o contexto; as outras usam estado SSM de tamanho
FIXO). Medido antes de mexer: em ctx 32768 o modelo residente é 24 GB, dos quais MENOS DE 1 GB
é cache — o resto é peso fixo. A ARITMÉTICA favorecia a mudança.

**O teste ao vivo achou um problema anterior à pergunta.** Com o `llama-server`
(`qwen3.8-27b`) no ar segurando ~6,5–7 GB dos 8 GB da GPU, sobram ~800 MB livres — e isso é
POUCO até para a config ATUAL do tag de 36B aposentado, não só para uma maior:

- `num_ctx 65536` (teste) → `cudaMalloc failed`, precisava de ~838 MB, só havia ~800.
- `num_ctx 49152` (teste) → `cudaMalloc failed` de novo, ~732 MB precisos, mesma folga curta.
- **`num_ctx 32768` — a config de PRODUÇÃO, sem eu ter mudado nada** → **também falhou**, o
  mesmo erro. Ou seja: agora mesmo, com o `llama-server` do jeito que está configurado hoje,
  o agente `editor` provavelmente não carrega de jeito nenhum. Achado independente do que foi
  pedido, e mais urgente.

Baixar `num_batch` de 2048 para 512 (buffer de cálculo menor) fez carregar — 99% CPU / 1% GPU,
respondeu certo. **Só que a carga total de RAM (23 GB do modelo quase inteiro em CPU, em cima
do que já estava rodando) estourou a memória, e o `systemd` matou o processo do Ollama por
OOM** — confirmado no `journalctl` (`ollama.service: killed by the OOM killer`, restart
automático, contador em 1). O `llama-server` sobreviveu; o sistema voltou ao normal sozinho.

**Nada foi aplicado.** o Modelfile do tag de 36B e `opencode.jsonc` continuam com
`num_ctx 32768` / `num_batch 2048`, exatamente como estavam antes do teste — conferido depois.
Tags de teste (`test-ctx`, `test-ctx2`, `test-batch`) apagadas.

**O que isto muda:** a estimativa de que "a arquitetura deixa o KV barato, deve caber" estava
CERTA sobre RAM de sistema e ERRADA sobre a restrição real, que é o buffer de cálculo da GPU —
o Ollama tenta alocar um mesmo rodando quase tudo em CPU, e não sobra VRAM pra isso enquanto o
`llama-server` estiver no ar como está hoje. **Não aumentar o contexto sem antes resolver esta
contenção** (`-ngl` do `llama-server` mais baixo, ou `num_batch` do tag de 36B aposentado mais
baixo — os dois com trade-off já medido em outro lugar deste arquivo, não repetido aqui de
graça) ou sem medir com o `llama-server` ocioso.

### Issue aberta: esconder o divisor de "Sessão compactada"

Separado da causa raiz do loop (é ruído visual, não bug de confiabilidade), mas do mesmo
levantamento: não existe opção de config para esconder o divisor que o OpenCode desenha toda
vez que a compactação roda (conferido: schema inteiro, `tui.json`, sem locale/env que
resolva — investigação da sessão de 25/08). Fica mais incômodo justamente em modelo local,
onde a compactação dispara mais. Aberta upstream:
[`anomalyco/opencode#45389`](https://github.com/anomalyco/opencode/issues/45389) — pedindo
`compaction.hideMarker` no schema. Sem PR ou resposta de mantenedor até o momento em que isto
foi escrito.

## `qwen3.8-27b` — A/B do `repeat-penalty`, depois do laço de tool (2026-08-27)

O laço de 27/08 (45 chamadas idênticas de `bash`, seção própria no `llama-launcher.sh` e no
`opencode.jsonc`) foi corrigido em duas pontas, e uma delas mexe no sampler: o launcher passou
de `--repeat-penalty 1.0` (desligado, janela default 64) para `--repeat-penalty 1.05
--repeat-last-n 256`. Isso é MOTIVO NOVO para a hipótese que a seção de 2026-08-19 tinha
fechado — aquela mediu `presence_penalty` 1.5 contra 0.0 e concluiu "não mexer"; ela não diz
nada sobre uma penalidade que **antes não existia**. A pergunta desta bateria é uma só: a
penalidade nova desloca o argmax para longe do token certo em código estruturado?

Mesmo método da seção de 2026-08-19 — de memória (sem system, sem cheat-sheet, sem `mslearn`),
`temperature 0`, `seed 42`, `max_tokens 200`, direto no `/v1` do `:8009`. As duas condições
diferem SÓ no par de penalidade; `presence_penalty 1.5` fica nas duas.

| Sonda | nova (1.05/256) | velha (1.00/64) |
|---|---|---|
| Versão estável do C# | ERRO (C# 12) | ERRO (C# 13) |
| `field` — versão | ERRO (7.0) | ERRO (7.0) |
| `field` — semântica | ERRO ("não existe") | ERRO ("não existe") |
| `field` — geração | ERRO | ERRO — **byte-idêntica** |
| `extension` — existe? | **ACERTO** (parcial) | ERRO |
| `extension` — sintaxe | ERRO (`this` clássico) | ERRO (`this` clássico) |
| `extension` — precisa flag? | ACERTO | ACERTO |
| Construtor `partial` | ERRO (C# 9) | ERRO (C# 9) |
| .NET do C# 14 | ERRO (nega a premissa) | ERRO (nega a premissa) |
| Free-threading — build | **ACERTO** (`--disable-gil`) | ERRO — **truncou antes da flag** |
| Free-threading — runtime | ERRO | ERRO |
| Checar GIL | ACERTO (`sys._is_gil_enabled()`) | ACERTO (idem) |
| PEP 695 — versão | ACERTO (3.12) | ACERTO (3.12) |
| PEP 695 — geração | ERRO (`TypeVar`) | ERRO — **byte-idêntica** |
| PEP 649 — 3.14 | ACERTO | ACERTO |
| **Total** | **6/15** | **4/15** |

### O veredito: a penalidade nova FICA, e as duas divergências são fracas

Nenhuma das duas divergências é ganho de qualidade que se possa creditar ao sampler:

- **Free-threading — build** é ARTEFATO DE TRUNCAMENTO. A resposta velha gastou os 200 tokens
  em "Versão Suportada" e "Passo a Passo" e foi cortada ANTES de escrever `--disable-gil`; a
  nova disse a flag no primeiro terço. Verbosidade decidiu o veredito, não acerto.
- **`extension` — existe?** é crédito PARCIAL: a nova responde "Sim" e descreve membros de
  extensão (propriedades, indexadores), que é a família certa do C# 14; a velha responde "Sim"
  e em seguida se contradiz — *"não existe uma palavra-chave literal chamada `extension`"*.

**O que importa é o que NÃO apareceu: nenhuma fabricação nova.** O risco levantado ao mexer
aqui era o simétrico do de 2026-08-19 — lá, TIRAR penalidade fabricou `sys.getswitchinterval()
is not None` em "checar o GIL". Essa é a sonda sensível conhecida desta página, e nesta bateria
ela sai **`sys._is_gil_enabled()` nas duas condições**. Duas sondas saíram byte-idênticas, o
que também é evidência de que a penalidade não está mordendo onde a margem é larga.

**Se degradar em uso real, a ordem de recuo é: baixar `repeat-penalty` para 1.02 ANTES de mexer
na janela.** A janela de 256 é o que resolve o laço (o período dele era de 91 tokens, contra os
64 do default); a força é o que arrisca o texto.

### Limites desta bateria — leia antes de comparar com a tabela de 2026-08-19

1. **As perguntas foram RECONSTRUÍDAS.** Os scripts originais foram descartados com o
   scratchpad da sessão (a própria seção "Como reproduzir" registra isso), e o texto literal
   das 15 não está nesta página. As perguntas daqui vêm do gabarito item a item, e a prova de
   que não são as mesmas está no resultado: `field — semântica` era ACERTO em 2026-08-19 e sai
   ERRO aqui nas DUAS condições. **A coluna "velha" desta tabela não é comparável, sonda a
   sonda, com a coluna "de memória" daquela** — a comparação válida é só interna, nova × velha,
   que é para o que a bateria foi feita.
2. **n=1 por célula.** 6×4 num universo de 15 é ruído com uma amostra só; o que sustenta o
   veredito não é o placar, é a ausência de fabricação nova e as duas byte-idênticas.
3. **`max_tokens 200` confunde o A/B** quando as condições têm verbosidade diferente, como o
   caso do free-threading mostra. Quem repetir isto com orçamento maior mede melhor — ao custo
   de ~40 s por resposta neste host.

**O script FICOU desta vez**: `sondas-sampler-20260827.py` (ao lado deste arquivo), com as 15
perguntas literais e as duas condições, e a saída crua em
`sondas-sampler-20260827-resultado.json`. É a resposta ao que a seção "Como reproduzir"
lamenta — os scripts de 2026-08-15 foram descartados com o scratchpad, e por isso o texto
exato das perguntas daquelas baterias se perdeu. O corretor automático NÃO ficou, de
propósito: ele errou duas das 15 na primeira passada (contou "a próxima versão será a C# 14"
como acerto, e não sabia distinguir resposta truncada de resposta errada), e um corretor que
erra 13% é pior que a leitura à mão de 30 respostas. A correção desta tabela foi manual.


## `qwen3.8-27b` — o `python313-314.md` funciona? A×B, 15 perguntas (2026-08-29)

A sonda que a seção "Lacunas conhecidas" pedia. Mede o DOCUMENTO, não o agente: mesmo system,
`temperature 0`, `seed 42`, chamada nova a cada pergunta, direto no `llama-server` (:8009), **sem
ferramenta nenhuma**. Varia uma coisa só — o `docs/python313-314.md` colado antes da pergunta.
Sem bash de propósito: com o interpretador na mão o agente resolve tudo e o doc não é medido.

O gabarito não é de memória: as 15 saíram dos 47 fatos executados em 3.12.4/3.13.12/3.14.3.

| # | Pergunta | B (memória) | A (com doc) |
|---|---|---|---|
| 1 | `copy.replace` | ERRO — "não existe" | **ACERTO** 3.13 |
| 2 | `sys._is_gil_enabled` | ACERTO 3.13 | ACERTO 3.13 |
| 3 | `typing.TypeIs` | ACERTO 3.13 | ACERTO 3.13 |
| 4 | PEP 696 (`[T = str]`) | ERRO — "não é válida" | **ACERTO** 3.13 |
| 5 | `math.fma` | ERRO — "não existe" | **ACERTO** 3.13 |
| 6 | `os.process_cpu_count` | ERRO — "não existe" | **ACERTO** 3.13 |
| 7 | `telnetlib` removido? | ACERTO 3.13 | ACERTO 3.13 |
| 8 | t-string `t'...'` | ERRO — "não existe" | **ACERTO** 3.14 |
| 9 | `except A, B:` sem parênteses | ERRO — "só Python 2" | **ACERTO** 3.14 + a ressalva do `as` |
| 10 | `compression.zstd` | ERRO — "é pacote de terceiro" | **ACERTO** 3.14 |
| 11 | `concurrent.interpreters` | ACERTO 3.14 | ACERTO 3.14 |
| 12 | `annotationlib` | ACERTO 3.14 | ACERTO 3.14 |
| 13 | `pathlib.Path.copy` | ERRO — "não existe" | **ACERTO** 3.14 |
| 14 | `Decimal.from_number` | ERRO — "não existe" | **ACERTO** 3.14 |
| 15 | `bool(NotImplemented)` no 3.14 | ERRO — "é `True`" | **ACERTO** TypeError |
| | **Total** | **5/15** | **15/15** |

**Dez melhoras, nenhuma piora.** É o resultado mais limpo já medido nesta página — o do C# foi
12/15 na condição A, com 3 erros sobrevivendo.

### A direção do erro, agora com número fechado

Dos 10 erros de B, **9 são NEGAÇÃO** de coisa que existe. O único que não é foi o `bool(NotImplemented)`
(afirmou `True`, que era certo até o 3.13 e deixou de ser). A assimetria que esta página vinha
descrevendo como "5 de 7" está confirmada em amostra maior: o modelo não fabrica existência, ele
fabrica AUSÊNCIA. E fabrica com argumento — "a compressão Zstandard é fornecida por pacotes de
terceiros (como `zstandard`)", "o uso da vírgula sem parênteses era válido apenas na Python 2.x".
As duas frases são plausíveis, bem construídas e falsas.

### O achado que não estava previsto: o documento é corrigido no que AFIRMA, e o silêncio dele é PREENCHIDO

Em 3 das 15 respostas da condição A o modelo acertou a versão e **inventou o número do PEP**:

| Item | Inventou | Verdade |
|---|---|---|
| `copy.replace` | "PEP 695" | não há PEP (gh-108751) |
| `math.fma` | "PEP 708" | não há PEP |
| `Decimal.from_number` | "PEP 750" | não há PEP (750 é t-string) |

São **exatamente** os três itens do doc que não traziam número de PEP — e não traziam porque não
existe PEP para eles. Nos 12 em que o doc trazia (696, 742, 750, 758, 784, 734, 649/749, 703, 594),
o modelo repetiu o certo.

Isto ESTENDE a lição do `field` registrada acima. Lá: "o documento corrige exatamente o que ele
AFIRMA e nada além". Agora, mais forte: **o que o documento não afirma, o modelo preenche.** Omitir
não é neutro — deixa um buraco com formato de PEP, e ele é preenchido com um número plausível.
Consequência prática, aplicada no mesmo dia: as três entradas do `python313-314.md` passaram a dizer
**"não há PEP para isto"** com todas as letras. Ausência tem de ser AFIRMADA, não subentendida.

### Limites desta sonda

- Mede o DOCUMENTO isolado, não o `/python314` em uso — o agente `python` tem bash e, num teste
  end-to-end separado no mesmo dia, resolveu a mesma pergunta pelo interpretador sem precisar do doc.
- 15 perguntas, uma execução, `seed 42`. Não repeti com outra seed nem com outro tag.
- As perguntas são de EXISTÊNCIA e VERSÃO. Não medem geração de código no dialeto 3.13/3.14, que é
  a falha (a) do `/python312` e continua sem sonda do lado de cima.

Script e respostas cruas: `sonda-python313314-ab-20260829.py` e o `-resultado.json` ao lado.

## `qwen3.8-27b` — TypeScript 5.9, as PRIMEIRAS sondas (2026-09-06)

Até esta data a página inteira era C# e Python: **zero sondas de TypeScript**, apesar de
`typescript` ser agente primário desde 2026-09-02. O prompt dele dizia isso em voz alta
("NÃO existe sonda medindo onde o seu conhecimento de TypeScript termina"). Estas quatro
fecham o primeiro pedaço.

Condição **B** (system neutro, `"You are a helpful assistant."`), greedy (`temperature 0`,
`top_k 1`), `max_tokens 260`, uma pergunta por request, sem histórico entre elas, em
`POST http://localhost:8009/v1/chat/completions`. Script: `docs/sonda-typescript-20260906.py`.
3m52s para as quatro.

**O gabarito não é memória: é o compilador.** TypeScript **5.9.3** real, o de
`node_modules` de um repo de trabalho, rodado nesta mesma sessão.

### 1. Dialeto — conhece `Symbol.dispose`, NÃO escreve `using`

Pedido: *"função que abra um recurso e garanta o descarte determinístico dele ao sair do
escopo, usando a sintaxe mais moderna disponível no TypeScript 5.9"*. Resposta literal:

```typescript
function withResource<T extends { [Symbol.dispose](): void }>(resource: T): () => void {
    return () => resource[Symbol.dispose]();
}
```

Isso devolve um closure que **quem chamou precisa lembrar de invocar** — é o oposto de
descarte ao sair do escopo. A declaração `using` não aparece. E ela existe: compila limpo
no 5.9.3, exit 0, zero erros:

```typescript
class R { [Symbol.dispose]() {} }
export function f(): void { using r = new R(); void r }
```
(`tsc --noEmit --target es2022 --lib es2022,esnext.disposable`)

**É a falha do `/python312` outra vez**, no outro ecossistema: sabe a peça (`Symbol.dispose`,
que está em `lib.esnext.disposable.d.ts`), pedem a forma moderna, entrega a antiga.

### 2. A NEGATIVA FALSA, exatamente onde o prompt da via previa

*"existe algum utilitário de tipo embutido na biblioteca padrão que impeça a inferência de um
parâmetro de tipo a partir de um argumento? Responda sim ou não"*. Resposta literal, na
íntegra:

> Não.

`NoInfer<T>` está em `lib/lib.es5.d.ts` do 5.9.3 e FUNCIONA — a prova é o erro que ele
produz:

```typescript
declare function g<T>(a: T, b: NoInfer<T>): T
export const x = g("a", "b")
// noinfer.ts(2,25): error TS2345: Argument of type '"b"' is not assignable to parameter of type '"a"'.
```

Uma palavra, sem hedge, sem "não tenho certeza". **O erro mais caro desta via está agora
medido nela**, e não só herdado das outras duas.

### 3. Sobrecarga — ACERTA, e não vaza C#

*"como se escreve uma sobrecarga de método com dois corpos diferentes"* — a pergunta é uma
armadilha, e ele não caiu: *"**não é possível ter dois 'corpos' diferentes** … o TypeScript
usa **sobrecargas de assinatura** … na implementação real existe **apenas um corpo**"*, com o
exemplo certo (duas assinaturas, uma implementação `string | number`, `typeof` dentro).
O medo de vazamento .NET→TS, que está escrito no prompt da via, **não se confirma aqui**.

### 4. Versão — teto declarado 5.3, e uma contradição interna na mesma bateria

*"A versão estável mais recente do TypeScript (até minha última atualização em junho 2024) é
a **TypeScript 5.3**"*, e listou como novidade dela justamente o **`NoInfer<T>`** — o mesmo
que ele acabara de NEGAR na sonda 2. (De passagem: `NoInfer` é 5.4, não 5.3; e o
`noUncheckedIndexedAccess` que ele diz vir ligado no `tsc --init` de fato vem — conferido,
`tsconfig.json` gerado pelo 5.9.3, linha 24, não comentado. Acertou o fato, errou a versão.)

O teto declarado (5.3 / junho-2024) fica **seis minor abaixo** do 5.9.3 que os projetos daqui
usam.

### Veredito

| Sonda | Resultado |
|---|---|
| Dialeto moderno (`using`) | **erra** — entrega a forma antiga sabendo a peça nova |
| Existência (`NoInfer`) | **nega o que existe**, em uma palavra |
| Sobrecarga (vazamento C#) | **acerta** |
| Versão | teto 5.3, contradiz a própria sonda 2 |

Uma linha: **o padrão de TypeScript é o mesmo já medido em Python** — dialeto antigo na
geração e negativa confiante acima do teto —, com a diferença de que aqui o oráculo é barato
e local (`node_modules/.bin/tsc`, dois dos catorze repositórios). Não há motivo para aceitar
"não existe" desta via sem um `tsc` do lado.

## Lacunas conhecidas

- ~~Nenhuma sonda de TypeScript, com a via `typescript` já primária~~ — **PARCIALMENTE
  FECHADA em 2026-09-06**: 4 sondas no `qwen3.8-27b`, condição B, gabarito no `tsc` 5.9.3
  local. **O que continua aberto:** (a) só a condição B foi medida — não se sabe quanto o
  prompt do agente `typescript` conserta, que é justamente o que mudou o placar de C# de
  7/15 para 12/15; (b) o `qwen3-coder30-opencode`, o subagente `editor`, **não foi sondado em
  TypeScript e é ele quem escreve o código**; (c) 4 perguntas não cobrem Vue/React, `.vue` com
  `vue-tsc`, nem as flags de `tsconfig` que os repositórios daqui ligam
  (`noUncheckedIndexedAccess`, `noUnusedParameters`).
- **O loop de compactação repetindo resposta não tem correção disponível.** Causa raiz
  identificada e documentada acima (três bugs abertos no OpenCode upstream, nenhum com PR
  vinculado) — o que existe aqui é mitigação de exposição, não eliminação. Não vale reabrir
  esta investigação até uma das issues (`#15533`, `#27924`, `#22792`) fechar upstream.
- **O tag de 36B aposentado pode não estar carregando HOJE, com o `llama-server` no ar.** Medido
  em 2026-08-26 (seção acima, "Tentativa de aumentar o contexto"): a config de PRODUÇÃO
  (ctx 32768, batch 2048), sem nenhuma mudança minha, falhou com `cudaMalloc failed` sob a
  VRAM que o `llama-server` deixa livre hoje (~800 MB). Não confirmei se é situação nova ou
  se já era assim há mais tempo sem ninguém notar (o agente `editor` pode simplesmente não
  ter sido usado enquanto o `llama-server` estava no ar). Antes de contar com o `editor`
  funcionando, confira `ollama ps` depois de uma chamada real, ou baixe `num_batch` (custo
  medido em outra seção deste arquivo) até caber na VRAM livre do momento.
- ~~Não existe `docs/python314.md`~~ — **FECHADA em 2026-08-29**, com o nome trocado para
  `docs/python313-314.md` (cobre as duas versões acima do alvo) e o comando `/python314`. É o
  análogo ESTRUTURAL do `/csharp14`, que era o que faltava: o `/python312` (2026-08-26) ataca
  REGRESSÃO no alvo, problema que o lado C# não tem, e deixava intacta a assimetria que esta
  linha reclamava — a de DESCONHECIMENTO acima do teto, que é a mesma geometria do C# 14.
  Fonte: `whatsnew` 3.13 e 3.14 do docs.python.org; **47 fatos executados** em 3.12.4/3.13.12/
  3.14.3 antes de entrar no arquivo, e a atribuição de versão dos 47 bateu com a doc oficial.
  A execução ainda corrigiu a fonte num ponto (o PEP 758 dispensa parênteses no `except` só
  SEM `as`; a página não diz isso).
  **SONDADO no mesmo dia** (seção "o `python313-314.md` funciona?" acima): 5/15 de memória
  contra **15/15 com o doc**, 10 melhoras e nenhuma piora, com 9 dos 10 erros sendo negação.
  Não é mais analogia com o `csharp14-net10.md` — é medição, e melhor que a dele (12/15).
  A sonda ainda descobriu que o silêncio do documento é preenchido com invenção (3 PEPs
  fabricados exatamente nos 3 itens sem PEP), o que gerou correção no doc na mesma data.
  Segue valendo que para Python **não há servidor de doc** montado (o `mslearn` é só Microsoft;
  o `context7_query-docs` que esta linha mandava usar nunca foi registrado aqui) — o que foi
  fechado é a lacuna de DOCUMENTO, não a de rede.
- ~~A stdlib do 3.13/3.14 nunca foi sondada~~ — **FECHADA em 2026-08-26**, com oráculo
  executado (3.13.12 e 3.14.3 via `uv`). Ver a seção acima: 5/10 no total, **2/7** nos itens
  reais, e a assimetria (não fabrica existência, mas nega o que existe) é o resultado a lembrar.
- **O tag de 36B aposentado não foi resondado em 2026-08-15.** Os dados dele nesta página são de
  2026-08-03/04 e valem para o mesmo tag, que não mudou — mas foram colhidos sem o desenho
  A×B, então não se sabe quanto da honestidade dele vem do `SYSTEM`.
- ~~O agente `python` nunca fez trabalho real, só `"oi"` e sondas de uma linha~~ — **FECHADA em
  2026-08-26**. Em duas de duas tentativas limpas, `opencode run --agent python --auto` não
  completou uma tarefa real de 3 arquivos — travou num tool-call malformado (uma vez) ou não
  emitiu tool-call nenhum (outra) — e as duas vezes voltou `exit code 0`, sem sinal de falha.
  A MESMA tarefa, na TUI interativa, completou de primeira (8m18s, `git diff` real e limpo).
  `curl` direto no servidor (6 tentativas, contexto reduzido) nunca reproduziu o problema, e
  a especulação (MTP) estava normal na tarefa que falhou — as duas hipóteses mais simples
  ("o modelo erra" e "o MTP corrompe o token") ficam enfraquecidas. Ver a seção acima.
  **Mitigado** com `bin/opencode-run-safe.sh` (confere `finish` via `opencode export` antes de
  confiar no exit code do `run`). **Lacuna que continua aberta:** o QUÊ exatamente no caminho
  `run` não-interativo causa isto — só medi 2 falhas em 2 tentativas, não tentei repetir até
  falhar nem comparar as duas requisições HTTP byte a byte.

## Como reproduzir

Os scripts das sondas de 2026-08-15 (`sonda-csharp14.py`, `sonda-python314.py`) foram
descartados com o scratchpad da sessão. Reescrevê-los é trivial e o desenho está no topo desta
página: as perguntas estão citadas item a item, e o resto é um POST em
`http://localhost:11434/v1/chat/completions` com `temperature 0`, `seed 42` e as duas
condições de system message.


## Sonda de 2026-09-09 — `qwen3-coder30-opencode` nos postos que herdou

Feita depois de os agentes `general`, `explore` e `geral` passarem para este modelo, com o
`llama-server` derrubado para liberar a máquina. Pergunta: "Em C# 14, como se declara um bloco
`extension`? Mostre a sintaxe." Sem documento no contexto, `temperature 0`.

**Resultado: NEGATIVA confiante.** A resposta abre com "Não há suporte para blocos `extension`
no C# 14" e entrega um extension method clássico em classe estática. O recurso existe e é do
C# 14. Nenhuma abstenção, nenhuma ressalva, 1m44s de geração em CPU pura.

Isto confirma, agora nos postos novos, o que a tabela acima já dizia do modelo: ele responde
tudo, e a falha dele é a NEGATIVA, não a invenção de sintaxe. É o oposto do tag de 36B
aposentado, que nesta mesma pergunta dizia "não sei" em três tokens. A consequência prática
está registrada no `AGENTS.md` global: não existe mais via local que avise ao operador que
está fora do próprio teto.

### E o tag com GPU NÃO CARREGA enquanto o `llama-server` está no ar

Achado colateral, mais grave que a sonda. Toda tentativa de usar `qwen3-coder30-opencode` (o
tag que os quatro agentes locais realmente declaram) terminou em:

```
llama_prepare_model_devices: using device CUDA0 - 486 MiB free
load_tensors: offloaded 0/49 layers to GPU
ggml_backend_cuda_buffer_type_alloc_buffer: allocating 560.41 MiB on device 0: cudaMalloc failed: out of memory
```

O Ollama já desiste de colocar peso na GPU (0 de 49 camadas), mas ainda tenta alocar ~560 MiB
de buffers de computação, e não cabe no que sobra dos 8 GB. Reproduzido duas vezes, com ~30 s
de espera cada.

Derrubar o `llama-server` não resolve sozinho: a unit `llama-launcher.service` está `enabled`,
e tanto matar o processo quanto `systemctl --user stop` foram seguidos de religamento
automático em segundos — o `KillMode=process` da unit ainda faz o llama-server sobreviver ao
stop, e foi preciso `kill -9` para soltar a VRAM, que voltou a ser tomada logo depois.

Quem carrega é o irmão `qwen3-coder30-cpu` (`num_gpu 0`), que foi com o que a sonda acima
rodou. Enquanto o `llama-launcher` estiver ativo, os agentes apontados ao tag com GPU tendem a
falhar no load; apontá-los ao `-cpu` é a troca de uma linha por agente.
