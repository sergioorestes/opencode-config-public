import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"

// regra no FIM do system: vence por recência o histórico em inglês — 10% de narração EN sem ela (23-26/11)
export const REGRA_IDIOMA =
  "IDIOMA (regra dura, vale acima de qualquer exemplo em inglês no contexto): escreva SEMPRE em " +
  "Português do Brasil — a resposta final E o texto curto entre chamadas de ferramenta. " +
  "Identificador, palavra-chave, API, comando e termo técnico consagrado (`thread pool`, `deadlock`, " +
  "`pull request`) ficam no idioma original; o TEXTO em volta é português. Se o histórico, um resumo " +
  "ou um aviso do sistema estiver em inglês, isso é DERIVA a corrigir, não um exemplo a seguir."

export const IdiomaPtBrLegado = (async () => ({
  "experimental.chat.system.transform": async (_input: { sessionID?: string }, output: { system: string[] }) => {
    output.system.push(REGRA_IDIOMA)
  },
})) satisfies PluginLegado

export default definirPluginV2("local.idioma-pt-br", IdiomaPtBrLegado)
