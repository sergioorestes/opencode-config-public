import { expect, test } from "bun:test"
import Servidor from "../plugins/pr-da-branch/server.ts"
import Tui, { FALHA, criarAtualizadorPr, localizacaoDaSessao, type Pr, type ResultadoPr } from "../plugins/pr-da-branch/tui.tsx"

test("pr-da-branch expõe servidor mínimo e componente TUI com o mesmo id", () => {
  expect(Servidor.id).toBe("local.pr-da-branch")
  expect(Tui.id).toBe("local.pr-da-branch")
})

test("pr-da-branch usa a localização da sessão exibida", () => {
  const ctx = {
    location: { directory: "/fallback" },
    data: {
      session: { get: (id: string) => id === "ses_alvo" ? { location: { directory: "/sessao" } } : undefined },
      location: { default: () => ({ directory: "/padrao" }) },
    },
  } as any

  expect(localizacaoDaSessao(ctx, "ses_alvo").directory).toBe("/sessao")
  expect(localizacaoDaSessao(ctx, "ses_ausente").directory).toBe("/fallback")
})

test("pr-da-branch sincroniza o VCS e descarta resposta atrasada", async () => {
  const aplicados: Array<Pr | null> = []
  const liberar: Array<(pr: ResultadoPr) => void> = []
  let sincronizacoes = 0
  const atualizador = criarAtualizadorPr({
    sincronizar: async () => { sincronizacoes++ },
    branchAtual: (location) => location.directory,
    buscar: () => new Promise((resolve) => liberar.push(resolve)),
    aplicar: (pr) => aplicados.push(pr),
  })
  const primeira = atualizador.executar({ directory: "branch-antiga" })
  await Promise.resolve()
  const segunda = atualizador.executar({ directory: "branch-nova" })
  await Promise.resolve()

  const nova = { number: 2, title: "Nova", state: "OPEN", isDraft: false, url: "https://pr/2" }
  liberar[1](nova)
  await segunda
  liberar[0]({ number: 1, title: "Antiga", state: "OPEN", isDraft: false, url: "https://pr/1" })
  await primeira

  expect(sincronizacoes).toBe(2)
  expect(aplicados).toEqual([nova])
})

test("pr-da-branch mantém o PR exibido quando a consulta falha na mesma branch", async () => {
  const aplicados: Array<Pr | null> = []
  const respostas: ResultadoPr[] = []
  const pr = { number: 7, title: "Sete", state: "OPEN", isDraft: false, url: "https://pr/7" }
  const atualizador = criarAtualizadorPr({
    sincronizar: async () => {},
    branchAtual: (location) => location.directory,
    buscar: async () => respostas.shift()!,
    aplicar: (p) => aplicados.push(p),
  })

  respostas.push(pr, FALHA)
  await atualizador.executar({ directory: "feat/x" })
  await atualizador.executar({ directory: "feat/x" })
  expect(aplicados).toEqual([pr])

  respostas.push(FALHA)
  await atualizador.executar({ directory: "feat/y" })
  expect(aplicados).toEqual([pr, null])

  respostas.push(null)
  await atualizador.executar({ directory: "feat/y" })
  expect(aplicados).toEqual([pr, null, null])
})

test("idioma-pt-br: regra de português vai para o fim do system", async () => {
  const { IdiomaPtBrLegado, REGRA_IDIOMA } = await import("../plugin/idioma-pt-br.ts")
  const hooks = await IdiomaPtBrLegado({} as any)
  const output = { system: ["base"] }
  await hooks["experimental.chat.system.transform"]({ sessionID: "s" }, output)
  expect(output.system).toEqual(["base", REGRA_IDIOMA])
  expect(REGRA_IDIOMA).toContain("entre chamadas de ferramenta")
})
