import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"
import { criarAviso } from "../lib/aviso.ts"

// Laço "edita, roda, mesmo erro" (`ses_e87a2ffb7ffe…`, 2026-10-27): edição zera o guarda-recontexto, o erro recorrente não.
// K=4 por replay no opencode.db (140 sessões com 2+ compactações): 2 redirecionadas, 1 cortada — a do laço, 5h antes do operador.
const CICLOS = 4
const MAX_SESSOES = 32
const SHELL = new Set(["shell", "bash"])
const ERRO = /^\s*((?:[A-Za-z_][\w.]*?(?:Error|Exception)|error|ERROR|Error|erro)(?:\s+[A-Z]{2,}\d+)?\s*:\s*\S.*)$|:\s(error\s[A-Z]{2,}\d+:.*)$/gm
// `error: 'below_minimum',` vindo de sed/grep em código-fonte não é erro de execução.
const CODIGO = /[,;{(\[]$|===|!==|=>/
const SO_CONTINUE = /^\s*(continu[ea]r?|prossiga|siga|segue|go on|keep going)\s*[.!]*\s*$/i

type Estado = {
  noCiclo: Set<string>
  ciclos: Map<string, number> // ciclos de compactação, desde o último pedido humano, em que cada erro apareceu
  alvo?: string
  cortada: boolean
  compactando: boolean
}

function assinaturaDeErro(texto: string): string | undefined {
  for (const m of texto.matchAll(ERRO)) {
    const linha = (m[1] ?? m[2] ?? "").trim()
    if (CODIGO.test(linha)) continue
    return linha
      .replace(/\b(?=[0-9A-Fa-f]*\d)[0-9A-Fa-f]{4,}\b/g, "#")
      .replace(/\d+/g, "#")
      .slice(0, 200)
  }
  return undefined
}

const instrucao = (alvo: string, ciclos: number) =>
  `ERRO PERSISTENTE: "${alvo}" voltou em ${ciclos} ciclos de compactação apesar das suas edições — ` +
  `elas não atacam a causa, e a hipótese que você está seguindo está errada. Pare de editar às cegas. ` +
  `Leia o stack trace inteiro da última execução e localize a chamada que lança o erro; depois confira o ` +
  `que o seu próprio código faz ANTES dela (estado alterado por um caso anterior, ordem dos casos, dados ` +
  `das sondas). Escreva a nova hipótese na resposta antes de qualquer edição. Se não tiver uma, pare e ` +
  `pergunte ao operador.`

export const GuardaErroPersistenteLegado = (async ({ client }) => {
  const { log, toast } = criarAviso(client, "guarda-erro-persistente")
  const sessoes = new Map<string, Estado>()

  const estadoDe = (id: string): Estado => {
    let e = sessoes.get(id)
    if (!e) {
      e = { noCiclo: new Set(), ciclos: new Map(), cortada: false, compactando: false }
      sessoes.set(id, e)
      if (sessoes.size > MAX_SESSOES) sessoes.delete(sessoes.keys().next().value as string)
    }
    return e
  }

  const zerar = (st: Estado) => {
    st.noCiclo.clear()
    st.ciclos.clear()
    st.alvo = undefined
    st.cortada = false
  }

  return {
    "tool.execute.after": async (input: { tool: string; sessionID: string }, output: { output: string } | undefined) => {
      if (!SHELL.has(input.tool) || !output) return
      const erro = assinaturaDeErro(output.output ?? "")
      if (erro) estadoDe(input.sessionID).noCiclo.add(erro)
    },

    "chat.message": async (input: { sessionID: string }, output: { parts?: readonly unknown[] }) => {
      const st = sessoes.get(input.sessionID)
      if (!st) return
      const partes = (output.parts ?? []) as { type?: string; text?: string; synthetic?: boolean; metadata?: { compaction_continue?: boolean } }[]
      if (partes.some((p) => p.synthetic === true || p.metadata?.compaction_continue === true)) return
      const texto = partes.map((p) => (p.type === "text" ? (p.text ?? "") : "")).join(" ")
      // "Continue" seco só religa o piloto automático; depois do corte, é gente rearmando.
      if (SO_CONTINUE.test(texto) && !st.cortada) return
      zerar(st)
    },

    "experimental.session.compacting": async (input: { sessionID: string }) => {
      const st = sessoes.get(input.sessionID)
      if (st) st.compactando = true
    },

    "experimental.compaction.autocontinue": async (input: { sessionID: string }, output: { enabled: boolean }) => {
      const st = sessoes.get(input.sessionID)
      if (!st) return
      st.compactando = false
      const ciclo = st.noCiclo
      st.noCiclo = new Set()
      for (const erro of ciclo) st.ciclos.set(erro, (st.ciclos.get(erro) ?? 0) + 1)
      if (st.cortada) return

      if (st.alvo === undefined) {
        const alvo = [...ciclo].find((erro) => st.ciclos.get(erro)! >= CICLOS)
        if (!alvo) return
        st.alvo = alvo
        const msg = `"${alvo}" em ${st.ciclos.get(alvo)} ciclos de compactação — a sessão segue um ciclo com ordem de rever a hipótese; se o erro voltar, o auto-continue é cortado.`
        log(`${input.sessionID}: ${msg}`)
        toast(msg, "warning", 20_000)
        return
      }

      if (!ciclo.has(st.alvo)) return
      output.enabled = false
      st.cortada = true
      const msg =
        `auto-continue CORTADO: "${st.alvo}" voltou depois da ordem de rever a hipótese ` +
        `(${st.ciclos.get(st.alvo)} ciclos). Nada se perdeu — a sessão está no disco com o resumo. ` +
        `Mande um pedido com a causa ou a direção; um "Continue" seco rearma.`
      log(`${input.sessionID}: ${msg}`)
      toast(msg, "error", 30_000)
    },

    "experimental.chat.system.transform": async (input: { sessionID?: string }, output: { system: string[] }) => {
      if (!input.sessionID) return
      const st = sessoes.get(input.sessionID)
      if (!st?.alvo || st.compactando) return
      output.system.push(instrucao(st.alvo, st.ciclos.get(st.alvo)!))
    },
  }
}) satisfies PluginLegado

export default definirPluginV2("local.guarda-erro-persistente", GuardaErroPersistenteLegado)
