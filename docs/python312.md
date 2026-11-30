# Python 3.12 — o dialeto que os modelos locais SABEM e não escrevem

<!--
Carregado sob demanda pelo comando `/python312` (ver `command` no `~/.config/opencode/opencode.jsonc`).
NÃO entra no AGENTS.md: aquilo custa em TODA mensagem, e aqui o custo só é pago quando alguém pede.
É a mesma divisão do `csharp14-net10.md`, nesta pasta — mas o PROBLEMA que os dois atacam é
diferente, e por isso o formato também é.

O IRMÃO ATACA DESCONHECIMENTO; ESTE ATACA REGRESSÃO. Em C# o alvo (C# 14) fica ACIMA do teto dos
modelos locais (C# 12): eles não sabem, e o doc ensina. Em Python o alvo desta máquina É o teto —
tudo aqui roda 3.12 (interpretador do sistema 3.12.3; os venvs existentes são 3.12.3/3.12.4). Não
há o que ensinar sobre versão. O que há está medido em `calibracao-modelos-locais.md`:

  RECALL ≠ GERAÇÃO. Perguntados em que versão entrou o PEP 695, os modelos respondem "3.12".
  Mandados escrever "a sintaxe de parâmetro de tipo mais moderna disponível", entregam
  `TypeVar('T')` com `List[T]`. TRÊS tags reproduziram isso, e as duas condições de sampler
  (presence_penalty 1.5 e 0.0) deram saída IDÊNTICA — não é temperatura, não é penalidade.

E o estrago é SILENCIOSO: o dialeto velho roda, passa no teste, não acusa em lugar nenhum. Ao
contrário de sintaxe inventada, que o interpretador pega na hora. Por isso este arquivo é uma
folha de DIALETO — a forma certa, afirmada — e não um changelog de "o que mudou na 3.12".

POR QUE AFIRMATIVO: está medido neste repositório que o documento corrige exatamente o que ele
AFIRMA, e nada além. No caso do `field` do C#, o modelo leu o doc, absorveu a semântica e manteve
o prior sobre a VERSÃO — porque a seção explicava o comportamento e não declarava a versão. Só
passou a acertar quando o título ganhou "C# 14". Aqui, então: cada forma é afirmada, com a versão
ao lado, sem rodeio.

TUDO ABAIXO FOI EXECUTADO em 3.12.3 nesta máquina, em 2026-08-26, antes de ser escrito. O que não
passou no interpretador não está aqui — e o que falhou virou a seção "O que NÃO existe aqui".
-->

Alvo desta máquina: **Python 3.12**. Escreva no dialeto abaixo em código NOVO. Em arquivo que já
usa a forma antiga, siga o arquivo — consistência local vence, e trocar dialeto no meio de um
módulo é diff gratuito.

## 1. Genéricos: `def f[T]`, `class C[T]`, `type X =` (**PEP 695, 3.12**)

Esta é a regressão nº 1 medida. Escreva:

```python
def primeiro[T](itens: list[T]) -> T:
    return itens[0]

class Caixa[T]:
    def __init__(self, valor: T) -> None:
        self.valor = valor

type Json = dict[str, "Json"] | list["Json"] | str | int | float | bool | None
```

Com restrição ou limite, os dois na mesma sintaxe:

```python
def soma[T: (int, float)](a: T, b: T) -> T:   # restrito a int OU float
    return a + b
```

**NÃO escreva** `T = TypeVar('T')` seguido de `def f(x: List[T])`. É o dialeto pré-3.12: roda,
e não é o que se pediu. `TypeVar` só sobrevive onde o arquivo ao redor já o usa.

## 2. União com `|`, embutidos no lugar de `typing` (**3.10 / 3.9**)

```python
def busca(id: int, nome: str | None = None) -> dict[str, int] | None: ...
def agrega(xs: list[int], m: dict[str, int]) -> tuple[int, ...]: ...
```

**NÃO**: `Optional[str]`, `Union[A, B]`, `List`, `Dict`, `Tuple`, `Set` de `typing`.

## 3. `@override` (**3.12**)

```python
from typing import override

class Base:
    def rodar(self) -> None: ...

class Filha(Base):
    @override
    def rodar(self) -> None: ...
```

Erro de digitação no nome do método vira erro do type checker em vez de método órfão silencioso.
O `pyright` desta máquina entende.

## 4. `tomllib` da stdlib (**3.11**)

```python
import tomllib
with open("pyproject.toml", "rb") as f:   # binário, não texto
    cfg = tomllib.load(f)
```

**NÃO** adicione `toml` ou `tomli` como dependência para LER. (Para ESCREVER não há stdlib —
`tomllib` é só leitura.)

## 5. `asyncio.TaskGroup` e `except*` (**3.11**)

```python
async with asyncio.TaskGroup() as tg:      # cancela as irmãs se uma falhar
    tg.create_task(baixa(1))
    tg.create_task(baixa(2))
```

**NÃO** use `asyncio.gather(..., return_exceptions=True)` como padrão para isso. Para tratar o
`ExceptionGroup` que o TaskGroup levanta:

```python
try:
    ...
except* TimeoutError as eg:
    log.warning("timeouts: %d", len(eg.exceptions))
```

## 6. `Self` (**3.11**)

```python
from typing import Self

class Consulta:
    def onde(self, **kw: object) -> Self:   # subclasse devolve a própria classe
        return self
```

**NÃO** use `TypeVar("T", bound="Consulta")` para isto.

## 7. `datetime.UTC` e `StrEnum` (**3.11**)

```python
from datetime import UTC, datetime
from enum import StrEnum

agora = datetime.now(UTC)                  # não `utcnow()`, que é naive e está deprecada
class Estado(StrEnum):
    ABERTO = "aberto"                      # compara com str direto
```

## 8. Coisas menores que evitam dependência ou laço na mão

```python
from itertools import batched                     # 3.12
for lote in batched(itens, 100): ...              # não escreva o slicing na mão

from pathlib import Path
for raiz, dirs, arqs in Path(".").walk(): ...     # 3.12, no lugar de os.walk

from typing import TypedDict, NotRequired         # 3.11
class Linha(TypedDict):
    id: int
    obs: NotRequired[str]

from dataclasses import dataclass
@dataclass(slots=True, frozen=True)               # slots: 3.10
class Ponto:
    x: float
    y: float
```

F-string com a MESMA aspa por dentro é válido (**PEP 701, 3.12**): `f"{d["chave"]}"`. Não
reescreva para aspas alternadas achando que é erro de sintaxe.

## O que não existe NO ALVO — e negar o contrário é invenção igual

Estas são de 3.13/3.14 e **falham no alvo 3.12**, conferido:

- `sys._is_gil_enabled()` → `AttributeError` no 3.12. Existe do 3.13 em diante.
- `import annotationlib` (PEP 649/749) → `ModuleNotFoundError`. É 3.14.
- Free-threading (`-X gil=0`, `PYTHON_GIL=0`) exige build 3.13+ com `--disable-gil`.
- JIT (`PYTHON_JIT=1`) exige build 3.13+ com `--enable-experimental-jit`.

As quatro EXISTEM na versão delas. As sondas registram os modelos locais **negando** as duas
últimas com argumento ("não há API pública para isso") — e negação é invenção igual, com o
agravante de fazer desistir de um recurso real sem que nada acuse. Aqui a resposta certa não é
"não existe", é **"não existe NESTE alvo, que é 3.12"**.

**O TÍTULO DESTA SEÇÃO MUDOU EM 2026-08-26, e o motivo é uma lição em si.** Ela dizia "o que não
existe AQUI" e "falham NESTA MÁQUINA" — verdade quando foi escrita, falsa poucas horas depois,
porque a sonda de stdlib daquele mesmo dia INSTALOU 3.13.12 e 3.14.3 nesta máquina. Ou seja:
quem invalidou a frase foi o próprio trabalho que a citava. `sys._is_gil_enabled()` responde
`True` no 3.13 daqui; o que ele não faz é rodar no ALVO. "Aqui" é ambíguo entre máquina e alvo,
e a ambiguidade custou correção — prefira nomear o alvo.

## Como CONFERIR em vez de acreditar

O interpretador está na máquina e responde em milissegundos. Use o venv do projeto quando houver
(`.venv/bin/python`), senão `python3`:

```bash
python3 -c "import sys; print(sys.version_info)"          # qual alvo é este
python3 -c "from itertools import batched"                # o símbolo existe?
python3 -c "import inspect, pathlib; print(inspect.signature(pathlib.Path.walk))"
python3 -c "def f[T](x: list[T]) -> T: return x[0]"       # a sintaxe compila?
pyright --outputjson arquivo.py                           # ~/.local/bin, ~0,5 s
```

E para o que está ACIMA do alvo, o oráculo passou a existir em 2026-08-26: **3.13.12 e 3.14.3
estão instalados** aqui (`uv python list`). Stdlib acima do 3.12 deixou de ser matéria de memória
— e a sonda daquela data mostrou que a memória erra **5 de 7**, sempre para o lado de NEGAR o que
existe:

```bash
uv run --python 3.13 --no-project python -c "import copy; copy.replace"      # entrou no 3.13
uv run --python 3.14 --no-project python -c "from compression import zstd"   # entrou no 3.14
```

Antes de escrever "não existe em nenhuma versão", rode uma dessas duas linhas. "Não existe no
alvo 3.12 deste projeto" você pode dizer; a outra frase é sobre o 3.13/3.14, e você só a sabe
depois de rodar.

Uma linha de shell fecha a pergunta que você ia responder de memória. Se está prestes a escrever
"não existe" ou "foi adicionado em", rode antes.
