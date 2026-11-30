# C# 14 / .NET 10 — o que os modelos locais NÃO sabem

<!--
Carregado sob demanda pelo comando `/csharp14` (ver `command` no `~/.config/opencode/opencode.jsonc`).
NÃO é incluído no AGENTS.md de propósito: aquilo entra em TODA mensagem da sessão e a janela
útil dos modelos locais é ~16k tokens depois do system prompt. Aqui o custo só é pago quando
alguém pede.

Existe porque as sondas mediram o teto de TODOS os modelos locais no C# 12 — o `qwen35`
(removido em 2026-08-15) associava C# 14 ao .NET 9 e inventava a semântica do `field`, e o
`qwen3-coder30-opencode`, que escreve o código hoje, inventa os blocos `extension`. A evidência está em
`calibracao-modelos-locais.md`, nesta mesma pasta. Este arquivo é o mínimo para escrever o
dialeto certo sem depender da memória deles.

E ele é a ÚNICA trava que funciona: está medido que o `SYSTEM` do Modelfile do `editor` NÃO
produz recusa. Injetar este doc não é zelo, é o mecanismo.

ESCOPO: sintaxe da LINGUAGEM, que é fechada e cabe aqui. NÃO é changelog de BCL — para API de
biblioteca use `/mslearn` (tools `mslearn_microsoft_docs_search` / `mslearn_microsoft_docs_fetch`,
com o prefixo do servidor no nome), que serve documentação oficial e versionada.

CORRIGIDO EM 2026-08-26: este parágrafo mandava usar `context7_query-docs` / `/context7`, e
aquele servidor NUNCA foi registrado nesta máquina — nome de tool inexistente volta como
`invalid`, a chamada não acontece e o turno é perdido. Era a última sobra da dívida que o
AGENTS.md já manda não citar; a irmã dela, `lsp_diagnostics` no `/diag`, caiu no mesmo dia.

O IRMÃO DESTE ARQUIVO é `python312.md`, nesta pasta — mesma ideia, problema DIFERENTE: lá o
alvo (3.12) É o teto do modelo, então aquilo é folha de dialeto contra regressão, não contra
desconhecimento.
-->

C# 14 é a linguagem do **.NET 10** (LTS, nov/2025, suporte até nov/2028). O SDK 10 já usa
C# 14 por padrão em `net10.0` — não é preciso `<LangVersion>`.

## 1. `field` — o campo de apoio da própria propriedade (**C# 14**)

```csharp
public string Nome
{
    get;
    set => field = value ?? throw new ArgumentNullException(nameof(value));
}

public List<Order> Ordens => field ??= new();
```

- **`field` é do C# 14** — não do C# 13. Isto está aqui porque está MEDIDO: em 2026-08-19 o
  `qwen3.8-27b` LEU esta seção, acertou a semântica abaixo e mesmo assim respondeu *"introduzida
  no C# 13"*, contradizendo até o `prompt` do agente `dotnet`, que corrige o ponto com todas as
  letras. O prior de treino só cede onde o TEXTO afirma; onde o texto cala, ele vence. Por isso
  a versão agora está escrita, e não só implícita no título do arquivo.
- `field` é o backing field que o compilador gera para **ESTA** propriedade. Não é campo da
  classe base, não é `this.field`, não alcança outra propriedade. **"Acessa campo da classe
  base" é invenção — foi o que o `qwen35-opencode` e o `qwen3-coder-opencode` produziam.**
  Exceção medida em 2026-08-15: o `qwen3-coder30-opencode` (o `editor` atual) ACERTA o `field`
  sem este doc. Ele erra é o bloco `extension` da seção seguinte, onde inventa sintaxe
  "experimental" e uma flag `/langversion:preview` que não existe.
- Serve para validar/normalizar no `set` ou fazer lazy no `get` sem declarar campo à mão.
- **Quebra de compatibilidade:** se já existir um campo chamado `field` no escopo, dentro do
  corpo do acessor o novo significado VENCE. Para o campo antigo, escreva `this.field` ou `@field`.

## 2. Membros de extensão — bloco `extension`

```csharp
public static class ContaExtensions
{
    // receptor de INSTÂNCIA: o nome do parâmetro (aqui `conta`) é o receptor. NÃO se usa `this`.
    extension(PerfilConfig conta)
    {
        public bool EhSecundaria => !conta.IsMaster;                       // PROPRIEDADE de extensão
        public bool CopiaDe(string master) => conta.WhiteList.Master.Contains(master);
    }

    // receptor de TIPO (sem nome de parâmetro): membros ESTÁTICOS de extensão
    extension(PerfilConfig)
    {
        public static PerfilConfig Vazia => new();
    }

    // genérico
    extension<T>(IEnumerable<T> fonte)
    {
        public bool Vazio => !fonte.Any();
    }
}
```

- O que é NOVO: propriedades de extensão e membros **estáticos** de extensão. O método de
  extensão clássico (`static bool EhSecundaria(this PerfilConfig conta)`) existe desde o C# 3,
  continua válido e **não** é "extension members" — confundir os dois é o outro erro típico dos
  modelos locais.
- Dentro do bloco, o receptor é o parâmetro declarado; `this` não se refere a ele.

## 3. Atribuição condicional a nulo

```csharp
conta?.PerfilRegras = null;      // só atribui se `conta` != null
posicao?.Quantidade += 5;          // vale para composto também
lista?[0] = ordem;
```

**Armadilha:** com o alvo nulo, o lado DIREITO não chega a ser avaliado. Se o RHS tem efeito
colateral (contador, envio, `Interlocked`), ele simplesmente não acontece.

## 4. Modificadores em parâmetro de lambda sem tipo explícito

```csharp
TryParse<int> parse = (texto, out resultado) => int.TryParse(texto, out resultado);
```

`ref`, `out`, `in`, `scoped` e `ref readonly` podem aparecer sem repetir o tipo do parâmetro.

## 5. `nameof` com genérico não vinculado

```csharp
_ = nameof(ConcurrentDictionary<,>);   // "ConcurrentDictionary"
_ = nameof(List<>);                    // "List"
```

## 6. Operador de atribuição composta definido pelo usuário

```csharp
public void operator +=(Vetor outro) { X += outro.X; Y += outro.Y; }   // muta no lugar
public void operator ++() { ... }                                      // idem para ++ / --
```

Instância, retorno `void`, muta o próprio objeto — evita a alocação do `a = a + b`. Sem isso, o
compilador continua desaçucarando `+=` para `+` seguido de atribuição.

## 7. `partial` para construtores de instância e eventos

Completa o que o C# 13 fez com propriedades e indexadores parciais: uma parte declara, outra
implementa. Uso prático é gerador de código.

## 8. Conversões implícitas de span

`Span<T>` e `ReadOnlySpan<T>` viraram cidadãos de primeira classe na resolução de sobrecarga e
na inferência de genérico: array → `Span<T>` → `ReadOnlySpan<T>` convertem implicitamente, e
método de extensão sobre span passa a valer com genérico. Na prática, menos `.AsSpan()` explícito.

---

## .NET 10 — só o que aparece no dia a dia daqui

Esta seção é **curta de propósito** e não tenta ser changelog. Para qualquer API de biblioteca,
pergunte ao `mslearn_microsoft_docs_search` (comando `/mslearn`) em vez de confiar em memória
(sua ou deste arquivo).

- **ASP.NET Core 10 — validação nativa em Minimal API**: `AddValidation()` no DI faz os
  `DataAnnotations` dos parâmetros de handler valerem sem filtro escrito à mão.
- **OpenAPI 3.1** é o padrão do `Microsoft.AspNetCore.OpenApi`, com saída YAML disponível.
- **Server-Sent Events** com `TypedResults.ServerSentEvents(...)`.
- **JIT**: desvirtualização de métodos de interface sobre array, alocação em pilha de arrays
  pequenos e de valores boxeados que não escapam, suporte a AVX10.2. Nada disso muda código —
  muda o que faz sentido micro-otimizar à mão.

## Como CONFERIR em vez de acreditar

1. `<TargetFramework>` e `<LangVersion>` do `.csproj` (e `global.json`) dizem o que o compilador
   aceita — não o que você sabe escrever. Alvo novo não é confirmação de nada.
2. **O compilador é o oráculo.** Depois de editar, `roslyn_get_diagnostics` — que existe onde o
   MCP `roslyn` está registrado (repos de trabalho). Sem ele, `dotnet build` pelo `bash`; NÃO existe
   uma tool `lsp_diagnostics` (conferido no corpo real da requisição em 2026-08-26). Um erro `CS`
   real vale mais que qualquer memória de modelo.
3. Recurso que não está neste arquivo: `mslearn_microsoft_docs_search`. Não improvise sintaxe —
   dizer "não sei" é a saída barata; API inventada compila na sua cabeça e falha na do compilador.
4. Na dúvida, escreva no subconjunto do **C# 12**: código C# 12 válido é C# 14 válido.
