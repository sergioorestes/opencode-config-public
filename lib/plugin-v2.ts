import { Plugin } from "@opencode/plugin"
import type { Context } from "@opencode/plugin/promise/plugin"
import type { PluginInput } from "@opencode-ai/plugin"

const $ = (globalThis as typeof globalThis & { Bun: { $: PluginInput["$"] } }).Bun.$

type LegacyHook = (...args: any[]) => any

type LegacyHooks = {
  [name: string]: LegacyHook | undefined
  config?: LegacyHook
  event?: (input: { event: any }) => any
  "tool.execute.before"?: (input: any, output: any) => any
  "tool.execute.after"?: (input: any, output: any) => any
  "chat.message"?: (input: any, output: any) => any
  "chat.params"?: (input: any, output: any) => any
  "experimental.chat.system.transform"?: (input: any, output: any) => any
  "experimental.chat.messages.transform"?: (input: any, output: any) => any
  "experimental.session.compacting"?: (input: any, output: any) => any
  "experimental.compaction.autocontinue"?: (input: any, output: any) => any
  "experimental.text.complete"?: (input: any, output: any) => any
}

export type PluginLegado = (input: { client: any; $: PluginInput["$"] }) => Promise<LegacyHooks> | LegacyHooks
export type ConfigurarPluginV2 = (ctx: Context) => Promise<void> | void

function dados<T = any>(value: any): T {
  return (value?.data ?? value) as T
}

function textoDoResultado(result: any): string {
  if (typeof result?.content === "string") return result.content
  if (Array.isArray(result?.content))
    return result.content.filter((item: any) => item?.type === "text").map((item: any) => item.text ?? "").join("")
  return typeof result?.output === "string" ? result.output : result?.output == null ? "" : JSON.stringify(result.output)
}

function clienteLegado(ctx: Context) {
  return {
    session: {
      messages: async ({ path }: any) => ctx.session.context({ sessionID: path.id }),
      message: async ({ path }: any) => {
        const messages = await ctx.session.context({ sessionID: path.id })
        return messages.find((message: any) => message?.info?.id === path.messageID || message?.id === path.messageID)
      },
      prompt: async ({ path, body }: any) =>
        ctx.session.prompt({
          sessionID: path.id,
          text: (body?.parts ?? []).filter((part: any) => part?.type === "text").map((part: any) => part.text ?? "").join("\n"),
        }),
      abort: async ({ path }: any) => ctx.session.interrupt({ sessionID: path.id, resume: false }),
    },
    // Toasts agora pertencem ao plugin de TUI. As guardas continuam gravando no log; uma
    // ponte visual separada pode consumir esses avisos sem acoplar o servidor ao terminal.
    tui: { showToast: async () => {} },
  }
}

async function configurarLegado(ctx: Context, hooks: LegacyHooks) {
  if (!hooks.config) return
  try {
    const compaction = dados<any>(await ctx.agent.get({ agentID: "compaction" }))
    const model = compaction?.model
    await hooks.config({
      agent: {
        compaction: {
          model: model?.providerID && model?.id ? `${model.providerID}/${model.id}` : "",
        },
      },
    })
  } catch {
    await hooks.config({ agent: { compaction: { model: "" } } })
  }
}

/**
 * Ponte de migração restrita aos hooks usados pelos plugins locais do OpenCode 1.
 * O estado e as decisões continuam nos módulos originais; aqui só muda o transporte v2.
 */
export function definirPluginV2(id: string, carregar: PluginLegado, configurarV2?: ConfigurarPluginV2) {
  return Plugin.define({
    id,
    async setup(ctx) {
      const hooks = await carregar({ client: clienteLegado(ctx), $ })
      await configurarLegado(ctx, hooks)
      await configurarV2?.(ctx)

      if (hooks["tool.execute.before"])
        await ctx.tool.hook("execute.before", async (event) => {
          const output = { args: event.input }
          await hooks["tool.execute.before"]!(
            { tool: event.tool, sessionID: event.sessionID, args: event.input },
            output,
          )
          event.input = output.args
        })

      if (hooks["tool.execute.after"])
        await ctx.tool.hook("execute.after", async (event) => {
          const input = { tool: event.tool, sessionID: event.sessionID, args: event.input }
          if (event.status === "error") {
            await hooks["tool.execute.after"]!(input, undefined)
            return
          }
          const output = {
            title: "",
            output: textoDoResultado(event.result),
            metadata: event.result.metadata,
          }
          await hooks["tool.execute.after"]!(input, output)
          event.result = { ...event.result, content: output.output, metadata: output.metadata }
        })

      if (hooks["chat.message"])
        await ctx.session.hook("prompt", async (event) => {
          await hooks["chat.message"]!(
            { sessionID: event.sessionID },
            { parts: [{ type: "text", text: event.prompt.text }] },
          )
        })

      if (hooks["experimental.chat.system.transform"])
        await ctx.session.hook("context", async (event) => {
          const output = { system: [] as string[] }
          await hooks["experimental.chat.system.transform"]!({ sessionID: event.sessionID }, output)
          event.system.push(...output.system.map((text) => ({ type: "text" as const, text })))
        })

      if (hooks["chat.params"]) {
        const models = dados<any[]>(await ctx.model.list()) ?? []
        const params = async (event: any, agent = event.agent ?? "") => {
          const info = models.find((model: any) => model.providerID === event.model.providerID && model.id === event.model.id)
          await hooks["chat.params"]!({
            sessionID: event.sessionID,
            agent,
            model: { ...event.model, limit: info?.limit },
          }, event.options)
        }
        await ctx.session.hook("context", (event) => params(event))
        await ctx.session.hook("compaction", (event) => params(event, "compaction"))
        await ctx.session.hook("generate", (event) => params(event))
        await ctx.session.hook("title", (event) => params(event, "title"))
      }

      // O par delta + text.complete do v1 não tem equivalente direto. Aplicar só a metade
      // que pede um delta apagaria o histórico; portanto esse par falha para o lado seguro.
      if (hooks["experimental.session.compacting"] && !hooks["experimental.text.complete"])
        await ctx.session.hook("compaction", async (event) => {
          const output = { context: [] as string[], prompt: undefined as string | undefined }
          await hooks["experimental.session.compacting"]!({ sessionID: event.sessionID }, output)
          const adicionais = output.prompt ? [...output.context, output.prompt] : output.context
          event.system.push(...adicionais.map((text) => ({ type: "text" as const, text })))
        })

      const precisaEventos = hooks.event || hooks["experimental.compaction.autocontinue"]
      if (!precisaEventos) return

      const controller = new AbortController()
      void (async () => {
        try {
          for await (const original of ctx.event.subscribe({ signal: controller.signal })) {
            const event: any = original
            const legado = { ...event, properties: (event as any).data }
            if (hooks.event) await hooks.event({ event: legado })
            if (event.type !== "session.compacted" || !hooks["experimental.compaction.autocontinue"]) continue
            const output = { enabled: true }
            await hooks["experimental.compaction.autocontinue"]!({ sessionID: event.data.sessionID }, output)
            if (!output.enabled) await ctx.session.interrupt({ sessionID: event.data.sessionID, resume: false })
          }
        } catch {
          // O abort do descarregamento encerra o iterador com erro em algumas versões.
        }
      })()
      return () => controller.abort()
    },
  })
}
