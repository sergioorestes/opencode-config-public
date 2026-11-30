import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"
import { criarLog } from "../lib/aviso.ts"

// ── LISTA DE TAREFAS ESTAGNADA — 2026-09-10 ──────────────────────────────────
// Fala com o MODELO quando o `todowrite` para de ser reescrito com itens ainda pendentes,
// para que o PAINEL volte a mostrar o progresso em vez do plano.
//
// ── O TOAST SAIU — 2026-09-22 ────────────────────────────────────────────────
// O canal do OPERADOR foi REMOVIDO a pedido dele: o aviso "N item(ns) em aberto e a lista
// não é reescrita há X ferramentas" interrompia a leitura para cobrar algo que só o modelo
// pode fazer. O que ficou é o canal que age — a injeção no resultado da ferramenta — mais o
// `lista-estagnada.log`, que continua registrando tudo para quem for medir. Reverter: o
// `criarToast` ainda existe em `lib/aviso.ts` e o estado anterior está em
// `plugin/lista-estagnada.ts.bak-antes-tirar-toast-20260922`.
//
// POR QUE NÃO É NO PROMPT, e isto está medido duas vezes. A regra já existe, na versão mais
// explícita possível, nos prompts `dotnet`, `python` e `typescript`: ela cita a medição das
// dez sessões, o mecanismo (`não existe todoread`, reenviar a lista INTEIRA), o momento
// (`completed` no ato) e a restrição (um `in_progress` por vez). Em 2026-09-10 a sessão
// `ses_f7481506d…` (`--agent typescript`, `llamacpp/qwen3.8-27b`) chamou `todowrite` UMA vez,
// às 14:00:56, e seguiu por mais 206 ações sem tocar na lista — os seis itens foram todos
// executados e nenhum foi marcado. Ou seja: a instrução estava presente e foi atravessada.
// Reescrever o parágrafo seria repetir o experimento; e a config está a ~2 KB do teto de pipe
// que o bloco do `conferir-config.sh` afere, então texto novo em três prompts tem custo real.
//
// O QUE ELE FAZ: conta ferramentas desde a última escrita da lista. Passando de `TETO` com
// item ainda `pending`/`in_progress`, anexa o lembrete ao resultado da ferramenta e registra
// no `lista-estagnada.log` (o toast saiu em 22/09, ver o bloco acima). Rearma
// depois de outro `TETO` para não virar ruído — aviso que repete a cada turno treina o
// operador a ignorá-lo, que é o oposto do objetivo (mesmo raciocínio do
// `avisa-compactacao.sh`, que guarda o hash do achado para não gritar duas vezes).
//
// DE ONDE VEM O TETO DE 7 — 2026-09-22, e agora é MEDIÇÃO, não palpite. O valor era 15,
// escolhido como "~7% da sessão de 207 ações" com a ressalva escrita de que era palpite
// informado. O banco respondeu: em 137 sessões com `todowrite`, o modelo seguiu trabalhando
// depois da ÚLTIMA escrita da lista em 116 delas, com mediana de 7 ferramentas (p90 57,
// máx 205). Ou seja, no caso TÍPICO de abandono o gatilho de 15 nunca chegava a disparar —
// só as caudas eram alcançadas, e o painel mentia calado no resto. Com 7, o primeiro aviso
// cai em cima da mediana e o escalonamento (`TETO * (avisos+1)`) põe o segundo em 14 e o
// terceiro em 21, onde ficava o primeiro de antes.
//
// COMO SABER SE ERROU PARA BAIXO: o sinal de teto curto demais é aviso em investigação
// legítima — sete leituras seguidas antes de concluir um item é trabalho normal. Se o
// `lista-estagnada.log` encher de AVISO (1º) seguido de lista reescrita sem mudança de
// status, suba. O número está aqui em cima de propósito, para ser mexido sem ler o código.
// ── INJEÇÃO NO RESULTADO DA FERRAMENTA — 2026-09-10 ──────────────────────────
// O bloco acima diz "não corrige o modelo e não pretende". Isso continua verdade para o
// TOAST, que é do operador. O que entra agora é um segundo canal, e ele fala com o MODELO:
// além de avisar, o plugin anexa uma linha ao texto que a ferramenta devolve.
//
// POR QUE ISSO É DIFERENTE DE MEXER NO PROMPT, que já foi medido e falhou duas vezes: a regra
// do prompt é lida uma vez, no começo, e some da atenção depois de dezenas de turnos — e some
// de vez na compactação. MEDIDO na `ses_f7259d621ffe` em 2026-09-10: a lista congelou às
// 20:40:52 com um item `in_progress`, houve compactação às 20:49:33 cujo registro NÃO
// menciona a lista, e o modelo seguiu por 28 chamadas de bash sem tocar nela. Como não existe
// `todoread`, depois da compactação ele nem sabe mais que havia lista. O resultado da
// ferramenta, ao contrário, é reinjetado a cada chamada e sobrevive à compactação, porque é
// conteúdo novo do turno atual.
//
// O QUE É ANEXADO: a contagem em aberto, a ordem de reenviar a lista inteira E OS ITENS,
// um por linha, com status e texto.
//
// ►► OS ITENS ENTRARAM DEPOIS, no mesmo dia, e isto CORRIGE o parágrafo que estava aqui.
//    Ele dizia "não vai o conteúdo dos itens — o modelo os tem", para poupar token. Esse
//    argumento vale ANTES da compactação e se desfaz exatamente no caso que motivou a
//    injeção: depois de compactar, o contexto virou resumo, o resumo não menciona a lista e
//    não existe `todoread`. Mandar "reenvie a lista INTEIRA" para quem não lembra dos itens
//    convida a inventar ou a reenviar um pedaço — e o que não for reenviado SOME. O painel
//    sairia de desatualizado para errado, que é pior que o problema original. O plugin tem
//    os itens em memória (`args.todos` traz `content`, `status` e `priority`), então o dado
//    já estava à mão. ◄◄
//
// CUSTO REAL, para a economia não virar argumento vago: no máximo `MAX_INJECOES` vezes por
// rodada de teimosia, com as listas medidas nesta máquina entre 4 e 6 itens curtos. O corte
// de `LIMITE_ITENS`/`LIMITE_TEXTO` existe para que uma lista anômala não vire um despejo.
//
// ── O TETO DE 3 INJEÇÕES VIROU DECRESCENTE — 2026-09-16 ─────────────────────
// O bloco abaixo dizia "se três não bastarem, o problema não é lembrança, é o modelo", e o
// log mostrou que a premissa estava errada: com o gatilho escalonado (`TETO * (avisos+1)`),
// as três injeções acabam aos 45 tools de silêncio, e as sequências REAIS vão muito além.
// MEDIDO no `lista-estagnada.log`, sessão de 16/09, uma única sequência:
//     01:23 AVISO (1º) .. 15 ferramentas .. injecao (1/3)
//     01:27 AVISO (2º) .. 30 ferramentas .. injecao (2/3)
//     01:31 AVISO (3º) .. 45 ferramentas .. injecao (3/3)
//     01:36 AVISO (4º) .. 60 ferramentas .. (silêncio para o modelo)
//     ...
//     02:42 AVISO (11º) . 165 ferramentas . (silêncio para o modelo)
//     02:55 lista reescrita — 84 min e ~120 chamadas depois da última injeção
// Ou seja o canal que fala com o OPERADOR continuou vivo e o que fala com o MODELO morreu
// justamente no trecho longo, que é onde o painel mais mente.
//
// O CONSERTO NÃO É TIRAR O TETO, é decrescer: as três primeiras injeções seguem completas,
// com os itens (que é o que sobrevive à compactação, o motivo de existirem); da quarta em
// diante vai uma linha só, que lembra sem repetir a lista. Assim nunca há silêncio e o custo
// fica declarado: numa sequência de 165 ferramentas são 11 avisos = 3 completas (~100 tokens
// cada) + 8 curtas (~30), ~540 tokens no total, contra 20-30 min de painel desatualizado.
//
// REVERTER: `const INJECOES_COMPLETAS = Infinity` restaura o comportamento de nunca encurtar;
// a versão anterior está em `plugin/lista-estagnada.ts.bak-antes-injecao-decrescente-20260916`.
const INJECOES_COMPLETAS = 3
const LIMITE_ITENS = 12
const LIMITE_TEXTO = 120

const TETO = 7

// Cobrança no fim do turno (session.idle) desligada a pedido em 2026-10-01 e removida no port v2 — a versão antiga de `plugin/lista-estagnada.ts`.

type Item = { status?: string; content?: string; priority?: string }

type Estado = {
  itens: Item[]
  desde: number // ferramentas executadas desde a última escrita da lista
  avisos: number
  injecoes: number
}

const ZERADO: Omit<Estado, "itens"> = { desde: 0, avisos: 0, injecoes: 0 }

export const ListaEstagnada: PluginLegado = async () => {
  const log = criarLog("lista-estagnada")

  // Em memória, por sessão. NÃO vai para disco: o estado só interessa enquanto a sessão vive,
  // e persistir criaria a pergunta de quando limpar — sem ganho nenhum para um aviso.
  const porSessao = new Map<string, Estado>()
  // Code Mode: chamada entre execute.before/after é interna e só o resultado do execute chega ao modelo.
  // booleano, não contador: execute abortado sem `after` se desfaz no próximo execute
  const executeAberto = new Map<string, boolean>()

  function pendentes(itens: Item[]): number {
    return itens.filter((i) => i?.status === "pending" || i?.status === "in_progress").length
  }

  // O item que está EM EXECUÇÃO, que é o que o lembrete precisa nomear — 2026-09-22. Sem
  // nomeá-lo, o texto pedia "reescreva a lista" e deixava para o modelo decidir o que mudou;
  // com ele, o pedido vira uma pergunta fechada ("este terminou?"). Preferência: o
  // `in_progress` (o contrato é um só por vez); na falta dele, o primeiro `pending`, que é o
  // próximo a entrar.
  function itemCorrente(itens: Item[]): { item: Item; indice: number } | null {
    const emCurso = itens.findIndex((i) => i?.status === "in_progress")
    const indice = emCurso >= 0 ? emCurso : itens.findIndex((i) => i?.status === "pending")
    if (indice < 0) return null
    return { item: itens[indice]!, indice }
  }

  // Uma linha por item, na ORDEM em que o modelo enviou — é a ordem que ele tem de reproduzir.
  function renderizar(itens: Item[]): string {
    const mostrados = itens.slice(0, LIMITE_ITENS).map((i) => {
      const texto = String(i?.content ?? "(sem texto)").slice(0, LIMITE_TEXTO)
      return `  - [${i?.status ?? "pending"}] ${texto}`
    })
    const resto = itens.length - mostrados.length
    if (resto > 0) mostrados.push(`  - (+${resto} item(ns) não listados aqui; reenvie TODOS)`)
    return mostrados.join("\n")
  }

  function reescrever(sessionID: string, itens: Item[]) {
    porSessao.set(sessionID, { itens, ...ZERADO })
  }

  return {
    "tool.execute.before": async (input) => {
      if (input.tool === "execute") executeAberto.set(input.sessionID, true)
    },

    "tool.execute.after": async (input, output) => {
      if (input.tool === "execute") executeAberto.set(input.sessionID, false)
      const est = porSessao.get(input.sessionID) ?? { itens: [], ...ZERADO }

      if (input.tool === "todowrite") {
        // `args` traz a lista INTEIRA a cada chamada — é o mesmo contrato que o prompt
        // descreve ("o que você não reenviar some"), então basta guardar o último envio.
        const itens: Item[] = Array.isArray(input.args?.todos) ? input.args.todos : []
        const abertos = pendentes(itens)
        reescrever(input.sessionID, itens)
        log(`${input.sessionID}: lista reescrita: ${itens.length} item(ns), ${abertos} em aberto`)
        return
      }

      if (input.tool !== "execute") est.desde += 1
      const abertos = pendentes(est.itens)
      const interna = executeAberto.get(input.sessionID) === true

      // Sem lista, ou com tudo concluído, não há o que avisar. O caso "nunca abriu lista"
      // fica DE FORA de propósito: exigir lista de toda sessão transformaria o aviso em ruído
      // nas perguntas de uma linha, e o prompt já condiciona a lista a "pedido de 3+ passos".
      if (est.itens.length === 0 || abertos === 0 || interna || !output) {
        porSessao.set(input.sessionID, est)
        return
      }

      if (est.desde >= TETO * (est.avisos + 1)) {
        est.avisos += 1
        log(
          `${input.sessionID}: AVISO (${est.avisos}º): ${abertos} item(ns) em aberto e a lista ` +
            `não é reescrita há ${est.desde} ferramentas.`,
        )

        // Segundo canal: o texto que o MODELO lê. `output.output` é mutável neste hook.
        // Envolvido em try/catch porque um plugin que estoura aqui derruba o resultado da
        // ferramenta — o custo de falhar seria maior que o do lembrete perdido.
        try {
          est.injecoes += 1
          const completa = est.injecoes <= INJECOES_COMPLETAS
          const corrente = itemCorrente(est.itens)
          const alvo = corrente
            ? `O item ${corrente.indice + 1} é o corrente: [${corrente.item.status ?? "pending"}] ` +
              `${String(corrente.item.content ?? "(sem texto)").slice(0, LIMITE_TEXTO)}. ` +
              `Se o trabalho dele já terminou, marque-o \`completed\` e ponha o próximo em ` +
              `\`in_progress\` na MESMA chamada; se ainda não, mantenha-o \`in_progress\`.`
            : ""
          output.output = completa
            ? `${output.output}\n\n[lista de tarefas] ${abertos} item(ns) ainda em aberto e ` +
              `a lista não é reescrita há ${est.desde} ferramentas. Este é o último envio, ` +
              `que é o estado que o painel mostra:\n${renderizar(est.itens)}\n${alvo}\n` +
              `Chame \`todowrite\` AGORA com a lista INTEIRA, atualizando os status: o que ` +
              `não for reenviado some, e não existe \`todoread\` para reler. Um único ` +
              `\`in_progress\` por vez; \`completed\` só após verificar.`
            : `${output.output}\n\n[lista de tarefas] ${abertos} em aberto há ${est.desde} ` +
              `ferramentas sem reescrever a lista. ${alvo} Chame \`todowrite\` com a lista ` +
              `INTEIRA.`
          log(
            `${input.sessionID}: injecao ${est.injecoes} (${completa ? "completa" : "curta"}) ` +
              `anexada ao resultado de ${input.tool}`,
          )
        } catch (e) {
          log(`${input.sessionID}: falha ao injetar no resultado de ${input.tool}: ${String(e).slice(0, 120)}`)
        }
      }
      porSessao.set(input.sessionID, est)
    },
  }
}

export default definirPluginV2("local.lista-estagnada", ListaEstagnada)
