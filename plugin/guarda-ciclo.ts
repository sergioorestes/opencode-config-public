import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"
import { criarLog, criarToast } from "../lib/aviso.ts"

// Trava o CICLO de ferramentas — o laço que alterna poucas chamadas sem produzir nada.
//
// POR QUE EXISTE (2026-09-29, `ses_f1219d176ffe…`, `llamacpp/qwen3.8-27b`,
// agente `dotnet`, tarefa "ataque a Etapa A"): o modelo entrou num ciclo de três chamadas
// — `grep` nos testes, `read Program.cs:105`, `read server.ts:3330` — e deu quatro voltas
// idênticas em quinze minutos. O texto de cada volta terminava em "Falta ver X antes de
// escrever", e os três X apontavam circularmente um para o outro. Quarenta chamadas de
// ferramenta, ZERO `write`, zero `edit`. A sessão foi morta pelo operador.
//
// O VÃO ENTRE OS TRÊS GUARDAS, que é a razão deste quarto existir:
//
//   `guarda-laco-tool.ts`     conta repetição da MESMA chave com a MESMA saída, TRAVA=4.
//                             Num ciclo de três chaves alternadas cada uma repete devagar;
//                             chegou a 3x e não travou. Pior: a compactação das 16:30 zerou
//                             16 registros (de propósito, e o motivo dele está certo), e a
//                             contagem recomeçou do zero numa sessão que compactava a cada
//                             poucos minutos por estar com tok_in=64403 contra limite 61.440.
//   `guarda-recontexto.ts`    conta COMPACTAÇÕES sem escrita: AVISA=2, REDIRECIONA=5 (3 com
//                             repetição). A sessão tinha UMA. Nem avisou.
//   `guarda-sem-producao.ts`  LIMIAR=150 leituras sem escrita. A sessão tinha 40.
//
// Ou seja: curto demais para o eixo de compactação, diluído demais para o eixo de repetição
// idêntica, pequeno demais para o eixo de volume. O sinal que sobra — e que nenhum dos três
// olha — é a BAIXA DIVERSIDADE: oito leituras seguidas tocando três alvos.
//
// O CRITÉRIO é de CONCENTRAÇÃO, não de diversidade absoluta: nas últimas `JANELA` chamadas
// de leitura, os `ALVOS_DO_CICLO` alvos mais frequentes respondem por `CONCENTRACAO`+ delas,
// algum alvo aparece `MIN_REPETICOES`+ vezes, e tudo cabe em `JANELA_MS`. Aí a próxima
// leitura é recusada.
//
// A PRIMEIRA VERSÃO DESTE GUARDA EXIGIA "no máximo 3 alvos distintos na janela" e NÃO
// pegava o laço que o motivou — medido na sonda com a sequência real: o modelo tinha
// intercalado UMA leitura de outro arquivo no meio das voltas (A,B,C,A,B,D,C,C,A,B,C,A,B,C),
// e esse único passo de ruído levava a diversidade da janela a 4, desarmando o guarda por
// oito passos. Laço real quase nunca é limpo. Contar quanto do tráfego se concentra no
// núcleo do ciclo absorve o ruído; contar alvos distintos não.
//
// Paginação não cai aqui (offset diferente é chave diferente, e 8 páginas dão 8 alvos);
// exploração legítima também não (alvos novos diluem a concentração).
//
// ESCRITA NOVA E BEM-SUCEDIDA LIMPA A SEQUÊNCIA. Repetir a mesma escrita, com os mesmos argumentos,
// não muda estado e entra na volta como qualquer outra chamada. Essa distinção cobre o incidente de
// 2026-10-24 (`ses_e90d35146ffe…`): depois de um resumo terminal, o modelo regravou o
// mesmo `.pr-body.md` entre tentativas idênticas de recriar um PR já mergeado. A versão anterior
// limpava a guarda em toda regravação e tornava o ciclo invisível.
//
// A COMPACTAÇÃO NÃO ZERA A CONCENTRAÇÃO, e aqui está a diferença deliberada para o
// `guarda-laco-tool.ts`. Lá o zeramento conserta um falso positivo real: logo depois de um
// corte de contexto, reler é recuperação, não repetição. Só que é exatamente esse zeramento
// que desarma o guarda na sessão que mais precisa dele, porque a sessão em laço é a que
// compacta sem parar. Um ciclo que ATRAVESSA a compactação é o sinal, não o ruído. O que
// protege o caso legítimo aqui é `JANELA_MS`: depois de compactar o modelo relê cada alvo
// UMA vez, o que não chega perto de `MIN_REPETICOES` dentro da janela.
//
// O SEGUNDO CRITÉRIO, A VOLTA REPETIDA (2026-10-08, `ses_ee2e4c1a3ffe…`, 27B,
// agente `dotnet`): logo depois de uma compactação o modelo entrou numa volta de SEIS `bash` e
// deu três voltas iguais em onze minutos, com a mesma saída em todas, até o operador abortar.
// A concentração não vê volta longa: seis alvos espalham a janela de 8, nenhum chega a
// `MIN_REPETICOES`, e ela só pega período até 3. O `guarda-laco-tool.ts` também não: com 16
// chamadas na janela, um período 6 deixa no máximo duas repetições anteriores, e o aviso
// estaciona em "3ª vez" sem nunca chegar a `TRAVA` (ele só trava período até 4). Volta de cinco
// chamadas ou mais girava sem fim.
//
// O critério é a REPETIÇÃO LITERAL: as últimas 2p leituras são a mesma volta de p chamadas duas
// vezes seguidas, com a MESMA saída (mascarada como no `guarda-laco-tool.ts`), para p de
// `PERIODO_MIN` a `PERIODO_MAX`, com ao menos duas chamadas distintas na volta e tudo dentro de
// `JANELA_MS`. A saída entra porque releitura que traz informação nova (CI andando, log
// crescendo) não é laço. Período 1 fica com o `guarda-laco-tool.ts`. As notas que ele e o
// `lista-estagnada.ts` anexam ao resultado saem antes do digest: a ordem dos hooks vem da
// leitura da pasta, não é garantida, e com a nota a 1ª volta diferiria da 2ª.
//
// A VOLTA ZERA NA COMPACTAÇÃO E NA MENSAGEM DO OPERADOR, ao contrário da concentração: duas
// voltas bastam, a primeira volta depois de um corte de contexto pode ser recuperação, e a que
// vem depois de um pedido novo é outra tarefa. "Continue" e o auto-continue não zeram.
// Para o que o replay mediu, ver `docs/replay-volta-repetida-20261008.py` e a seção 6.11 do guia
// de plugins. O ponto que ele deixou de fora: o laço SINCRONIZADO com a compactação (um corte a
// cada volta, `ses_fbf9d6c4cffe…`, p=6) zera antes de juntar 2p leituras e nunca
// trava aqui; esse eixo é do `guarda-recontexto.ts`. No laço de origem a trava teria vindo às
// 17:23:35, na 3ª volta, contra o abort do operador às 17:24:29; sem o critério, nada travaria.
//
// LOG: `~/.local/share/opencode-plugins/guarda-ciclo.log`.

const JANELA = 8              // quantas leituras recentes entram na conta
const ALVOS_DO_CICLO = 3      // quantos alvos formam o núcleo de um ciclo
const CONCENTRACAO = 6        // quantas das `JANELA` chamadas o núcleo tem de cobrir
const MIN_REPETICOES = 3      // algum alvo tem de aparecer este tanto de vezes
const JANELA_MS = 15 * 60_000 // tudo tem de caber neste intervalo
const PERIODO_MIN = 2         // a volta repetida mais curta que o segundo critério olha
const PERIODO_MAX = 8         // e a mais longa (o replay achou até 6)
const MAX_SESSOES = 32

// `shell` é o `bash` do v2 (2026-10-12); sem ele, 0 travas no v2 contra 5 em 4 sessões do 27B no replay.
const LEITURA = new Set(["read", "grep", "glob", "list", "bash", "shell", "webfetch"])
// `apply_patch` é como o GPT escreve (323 chamadas em 14 dias); sem ele aqui, a escrita do GPT
// não limpava a sequência e o replay do `opencode.db` dava 3 travas falsas em sessões dele.
const ESCRITA = new Set(["write", "edit", "patch", "apply_patch"])
// `question` fez parte do ciclo de 2026-10-24; junto das leituras e escritas repetidas, forma a
// sequência operacional que a guarda precisa enxergar. Ferramentas fora daqui continuam neutras.
const OBSERVADA = new Set([...LEITURA, ...ESCRITA, "question"])

type Passo = { chave: string; quando: number }
// A `volta` guarda também a saída; zera ainda na compactação e na mensagem do operador.
type Leitura = Passo & { saida: string }
type Estado = { passos: Passo[]; volta: Leitura[]; travas: number; escritas: Set<string> }

const log = criarLog("guarda-ciclo")
const estados = new Map<string, Estado>()
const avisadas = new Set<string>()

// Mesma chave do `guarda-laco-tool.ts`, e pela mesma razão: `read` do mesmo arquivo com o
// mesmo offset é o mesmo passo; com offset diferente, não é.
function chaveDe(tool: string, args: unknown): string {
  let s = ""
  try {
    s = JSON.stringify(args ?? {})
  } catch {
    s = String(args)
  }
  return `${tool}:${hash(s)}`
}

// Notas que outros guardas anexam ao resultado; saem do digest (ver o cabeçalho).
const NOTAS = ["\n\n[guarda-laco]", "\n\n[lista de tarefas]"]
// "Continue" do operador não é pedido novo: mesma regra e mesma expressão do `guarda-recontexto.ts`.
const SO_CONTINUE = /^\s*(continu[ea]r?|prossiga|siga|segue|go on|keep going)\s*[.!]*\s*$/i

// Mesma máscara do `guarda-laco-tool.ts`: o caminho da saída truncada, hex e números mudam a
// cada chamada sem trazer informação nova.
function saidaDe(texto: string): string {
  for (const nota of NOTAS) {
    const i = texto.indexOf(nota)
    if (i >= 0) texto = texto.slice(0, i)
  }
  return hash(
    texto
      .replace(/tool_[0-9A-Za-z]+/g, "tool_*")
      .replace(/\b(?=[0-9A-Fa-f]*\d)[0-9A-Fa-f]{4,}\b/g, "#")
      .replace(/\d+/g, "#"),
  )
}

function hash(s: string): string {
  let h = 0
  for (let i = 0; i < s.length; i++) h = (Math.imul(31, h) + s.charCodeAt(i)) | 0
  return (h >>> 0).toString(36)
}

function estado(sessionID: string): Estado {
  let e = estados.get(sessionID)
  if (!e) {
    e = { passos: [], volta: [], travas: 0, escritas: new Set() }
    estados.set(sessionID, e)
    // Mesma poda do `guarda-laco-tool.ts`: processo longo não acumula sessão para sempre.
    if (estados.size > MAX_SESSOES) {
      const antiga = estados.keys().next().value as string
      estados.delete(antiga)
      avisadas.delete(antiga)
    }
  }
  return e
}

/** Devolve as chaves do núcleo quando a janela recente está concentrada, senão `null`. */
function cicloDetectado(passos: Passo[], agora: number): string[] | null {
  if (passos.length < JANELA) return null
  const recentes = passos.slice(-JANELA)
  if (agora - recentes[0]!.quando > JANELA_MS) return null

  const contagem = new Map<string, number>()
  for (const p of recentes) contagem.set(p.chave, (contagem.get(p.chave) ?? 0) + 1)

  const ordenados = [...contagem.entries()].sort((a, b) => b[1] - a[1])
  const nucleo = ordenados.slice(0, ALVOS_DO_CICLO)
  const cobertura = nucleo.reduce((n, [, c]) => n + c, 0)
  if (cobertura < CONCENTRACAO) return null
  if (nucleo[0]![1] < MIN_REPETICOES) return null
  return nucleo.map(([chave]) => chave)
}

/** Devolve o período quando as últimas 2p leituras são a mesma volta duas vezes, senão `null`. */
function voltaRepetida(volta: Leitura[], agora: number): number | null {
  for (let p = PERIODO_MIN; p <= PERIODO_MAX && 2 * p <= volta.length; p++) {
    const cauda = volta.slice(-2 * p)
    if (agora - cauda[0]!.quando > JANELA_MS) break
    // Volta de uma chamada só (`A A A A` casa com p=2), com saída igual ou não, é do
    // `guarda-laco-tool.ts`, que tem o abort depois de três vetos seguidos. De 2 a 4 chamadas os
    // dois se sobrepõem: este recusa primeiro e o abort de lá vem um pouco depois, sem sumir.
    if (new Set(cauda.slice(0, p).map((l) => l.chave)).size < 2) continue
    const igual = (l: Leitura, i: number) => l.chave === cauda[i - p]!.chave && l.saida === cauda[i - p]!.saida
    if (cauda.every((l, i) => i < p || igual(l, i))) return p
  }
  return null
}

export const GuardaCicloLegado = (async ({ client }) => {
  // Desligável por sessão de bancada, como o `guarda-leitura-sem-achado.ts`.
  if (process.env.OPENCODE_SEM_GUARDA_CICLO === "1") return {}
  const mostrar = criarToast(client, "guarda-ciclo", 8_000)

  return {
    "tool.execute.before": async (input: { tool: string; sessionID: string }, output: { args: any }) => {
      const e = estado(input.sessionID)
      const chave = chaveDe(input.tool, output.args)
      // A primeira execução desta escrita pode produzir estado novo. Ela só limpa a sequência no
      // `after`, quando o OpenCode confirma sucesso; tentativa recusada ou falha não é progresso.
      if (ESCRITA.has(input.tool) && !e.escritas.has(chave)) return
      if (!OBSERVADA.has(input.tool)) return

      const agora = Date.now()
      const ciclo = cicloDetectado(e.passos, agora)
      const periodo = ciclo ? null : voltaRepetida(e.volta, agora)

      if (ciclo || periodo) {
        e.travas++
        const inicio = ciclo ? e.passos.slice(-JANELA)[0]! : e.volta.slice(-2 * periodo!)[0]!
        const seg = Math.round((agora - inicio.quando) / 1000)
        const motivo = ciclo
          ? `suas últimas ${JANELA} ações tocaram só ${ciclo.length} alvos`
          : `suas últimas ${2 * periodo!} ações foram a mesma volta de ${periodo} chamadas ` +
            `duas vezes seguidas, com o mesmo resultado`
        log(
          ciclo
            ? `TRAVOU ${input.tool} em ${input.sessionID}: ${JANELA} leituras concentradas em ` +
              `${ciclo.length} alvos em ${seg}s (trava ${e.travas} da sessão) — ${ciclo.join(", ")}`
            : `TRAVOU ${input.tool} em ${input.sessionID}: volta de ${periodo} leituras repetida ` +
              `com a mesma saída em ${seg}s (trava ${e.travas} da sessão)`,
        )
        if (!avisadas.has(input.sessionID)) {
          avisadas.add(input.sessionID)
          mostrar(
            ciclo
              ? `ciclo de ferramentas travado: ${JANELA} chamadas em ${ciclo.length} alvos`
              : `ciclo de ferramentas travado: a mesma volta de ${periodo} chamadas duas vezes`,
            "error",
          )
        }
        // A SEQUÊNCIA SAI DO CAMINHO, e é isto que impede o guarda de virar o laço que ele
        // combate: zerada, a próxima trava só pode vir depois de outras `JANELA` leituras
        // cíclicas, ou de mais duas voltas iguais. O modelo que insiste leva uma recusa a cada
        // oito chamadas (2p na volta) — dose que pressiona sem nunca prender a sessão —, e o que
        // muda de rumo não vê mais nada.
        // Por isso aqui não há teto de vetos: não há o que liberar.
        e.passos = []
        e.volta = []
        throw new Error(
          `guarda-ciclo: ${motivo}, ` +
          `em ${seg}s, sem nenhuma escrita nova no meio — você está num ciclo, não avançando. ` +
          `O que falta para decidir NÃO está nesses arquivos: se estivesse, as voltas ` +
          `anteriores já teriam resolvido. Pare de ler. Escreva a decisão com o que você já ` +
          `tem, e diga explicitamente o que ficou por confirmar. Se a decisão depender mesmo ` +
          `de um dado que você não achou, PERGUNTE ao operador em vez de reabrir os mesmos ` +
          `arquivos. Esta chamada foi recusada de propósito.`,
        )
      }

    },

    // O passo só entra DEPOIS de executado. A ordem dos hooks é a da pasta `plugin/`, não a do
    // `opencode.jsonc`, e o `guarda-leitura` roda depois deste: registrar no `before` contava a
    // leitura que ele recusa — e a repetição que a recusa pede virava um "ciclo" de dois alvos.
    "tool.execute.after": async (
      input: { tool: string; sessionID: string; args: any },
      output: { output: string } | undefined,
    ) => {
      const e = estado(input.sessionID)
      const chave = chaveDe(input.tool, input.args)
      if (ESCRITA.has(input.tool) && !output) return
      if (ESCRITA.has(input.tool) && !e.escritas.has(chave)) {
        // Só escrita concluída conta como produção. Guarda as chaves recentes para distinguir
        // alteração nova de regravação idêntica sem deixar o Set crescer durante sessões longas.
        e.escritas.add(chave)
        if (e.escritas.size > 64) e.escritas.delete(e.escritas.values().next().value as string)
        e.passos = []
        e.volta = []
        return
      }
      if (!OBSERVADA.has(input.tool)) return
      const agora = Date.now()
      e.passos.push({ chave, quando: agora })
      if (e.passos.length > JANELA * 4) e.passos = e.passos.slice(-JANELA * 2)
      // `output` pode chegar indefinido (o caso está no `guarda-laco-tool.ts`, onde ele derrubava
      // o laço da sessão); aqui o passo entra com saída vazia.
      e.volta.push({ chave, saida: saidaDe(output?.output ?? ""), quando: agora })
      if (e.volta.length > 2 * PERIODO_MAX) e.volta.shift()
    },

    // A volta zera na compactação e no pedido novo do operador; a concentração não (o porquê
    // está no cabeçalho). Injetada = o auto-continue da compactação, mesma marca que o
    // `guarda-recontexto.ts` lê.
    "chat.message": async (input: { sessionID: string }, output: { parts?: readonly unknown[] }) => {
      const e = estados.get(input.sessionID)
      if (!e) return
      const partes = (output.parts ?? []) as { type?: string; text?: string; synthetic?: boolean; metadata?: { compaction_continue?: boolean } }[]
      if (partes.some((p) => p.synthetic === true || p.metadata?.compaction_continue === true)) return
      const texto = partes.map((p) => (p.type === "text" ? (p.text ?? "") : "")).join(" ")
      if (!SO_CONTINUE.test(texto)) e.volta = []
    },

    event: async ({ event }) => {
      if (event.type !== "session.compacted") return
      const e = estados.get(event.properties.sessionID)
      if (e) e.volta = []
    },
  }
}) satisfies PluginLegado

export default definirPluginV2("local.guarda-ciclo", GuardaCicloLegado)
