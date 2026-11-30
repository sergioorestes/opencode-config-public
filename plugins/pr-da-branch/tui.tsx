/** @jsxImportSource @opentui/solid */
// Mostra na sidebar da sessão o PR da branch atual, lido com `gh pr view <branch>`.
//
// Plugin de TUI: entra pelo `cli.json` como pacote local. O host v2 exige o `server.ts`
// mínimo do pacote, enquanto este arquivo contém toda a funcionalidade visual.
//
// Cada sidebar resolve a localização da própria sessão. Atualiza ao montar, quando a branch
// muda (`vcs.branch.updated`) e a cada 60s, para pegar PR aberto, mergeado ou fechado sem
// troca de branch. `gh` é chamada de rede, por isso o intervalo não é menor.
//
// Falha de rede NÃO apaga o PR exibido. Medido em 2026-11-08: a rota até o api.github.com
// oscilava (TCP de 1–2 s, TLS de até 4,6 s, uma consulta de 13,7 s), e com o timeout antigo
// de 5 s mais `falha → null` o painel sumia mesmo para branch com PR aberto. Agora só
// "no pull requests found" ou troca de branch limpam o painel; o resto espera o próximo ciclo.
import { Plugin } from "@opencode/plugin/tui"
import type { LocationRef } from "@opencode/client"
import { createSignal, onCleanup, onMount, Show } from "solid-js"
import { execFile } from "node:child_process"
import { criarLog } from "../../lib/aviso.ts"

export type Pr = { number: number; title: string; state: string; isDraft: boolean; url: string }
/** `null` = a branch não tem PR; `FALHA` = não deu para saber (rede, timeout, resposta inválida). */
export const FALHA = "falha" as const
export type ResultadoPr = Pr | null | typeof FALHA

const INTERVALO_MS = 60_000
const TIMEOUT_GH_MS = 20_000
const SEM_PR = /no pull requests found/i
const log = criarLog("pr-da-branch")

export function buscarPr(dir: string, branch: string): Promise<ResultadoPr> {
  return new Promise((resolve) => {
    execFile(
      "gh",
      ["pr", "view", branch, "--json", "number,title,state,isDraft,url"],
      { cwd: dir, timeout: TIMEOUT_GH_MS },
      (err, stdout, stderr) => {
        if (err) {
          if (SEM_PR.test(stderr)) return resolve(null)
          const motivo = (err as { killed?: boolean }).killed ? `timeout de ${TIMEOUT_GH_MS} ms` : stderr.trim() || err.message
          log(`falha ao consultar ${branch}: ${motivo}`)
          return resolve(FALHA)
        }
        try {
          resolve(JSON.parse(stdout) as Pr)
        } catch (erro) {
          log(`resposta inválida para ${branch}: ${String(erro)}`)
          resolve(FALHA)
        }
      },
    )
  })
}

export function localizacaoDaSessao(ctx: Plugin.Context, sessionID: string): LocationRef {
  return ctx.data.session.get(sessionID)?.location ?? ctx.location ?? ctx.data.location.default()
}

type DependenciasAtualizacao = {
  sincronizar: (location: LocationRef) => Promise<void>
  branchAtual: (location: LocationRef) => string | undefined
  buscar: (dir: string, branch: string) => Promise<ResultadoPr>
  aplicar: (pr: Pr | null) => void
}

export function criarAtualizadorPr(deps: DependenciasAtualizacao) {
  let seq = 0
  let branchExibida: string | undefined

  return {
    async executar(location: LocationRef, sincronizar = true) {
      const n = ++seq
      if (sincronizar) await deps.sincronizar(location)
      if (n !== seq) return

      const branch = deps.branchAtual(location)
      const resultado = branch ? await deps.buscar(location.directory, branch) : null
      if (n !== seq) return
      if (resultado === FALHA) {
        // Mesma branch: mantém o que está na tela. Branch nova: o PR exibido é de outra branch.
        if (branch !== branchExibida) {
          branchExibida = undefined
          deps.aplicar(null)
        }
        return
      }
      branchExibida = branch
      deps.aplicar(resultado)
    },
    cancelar() {
      seq++
    },
  }
}

function PrSection(props: { ctx: Plugin.Context; sessionID: string }) {
  const [pr, setPr] = createSignal<Pr | null>(null)
  const atualizador = criarAtualizadorPr({
    sincronizar: (location) => props.ctx.data.location.vcs.sync(location),
    branchAtual: (location) => props.ctx.data.location.vcs.info(location)?.branch.current,
    buscar: buscarPr,
    aplicar: setPr,
  })

  const atualizar = (sincronizar = true) =>
    atualizador.executar(localizacaoDaSessao(props.ctx, props.sessionID), sincronizar)

  onMount(() => {
    const pararVcs = props.ctx.data.on("vcs.branch.updated", (event) => {
      const location = localizacaoDaSessao(props.ctx, props.sessionID)
      if (!event.location || event.location.directory === location.directory) void atualizar(false)
    })
    const timer = setInterval(() => void atualizar(), INTERVALO_MS)
    void atualizar()

    onCleanup(() => {
      atualizador.cancelar()
      pararVcs()
      clearInterval(timer)
    })
  })

  const cor = (p: Pr) =>
    p.isDraft
      ? props.ctx.theme.text.muted
      : p.state === "OPEN"
        ? props.ctx.theme.text.feedback.success.base
        : p.state === "MERGED"
          ? props.ctx.theme.text.feedback.info.base
          : props.ctx.theme.text.feedback.error.base

  return (
    <Show when={pr()}>
      {(p) => (
        <box>
          <box flexDirection="row" gap={1}>
            <text fg={props.ctx.theme.text.base}>
              <b>PR #{p().number}</b>
            </text>
            <text fg={cor(p())}>{p().isDraft ? "DRAFT" : p().state}</text>
          </box>
          <text fg={props.ctx.theme.text.muted}>{p().title}</text>
          <text fg={props.ctx.theme.text.muted}>{p().url}</text>
        </box>
      )}
    </Show>
  )
}

export default Plugin.define({
  id: "local.pr-da-branch",
  setup(ctx) {
    return ctx.ui.slot({
      append: "sidebar.content",
      render: ({ sessionID }) => <PrSection ctx={ctx} sessionID={sessionID} />,
    })
  },
})
