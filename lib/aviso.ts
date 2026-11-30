// Superfícies de aviso dos plugins do OpenCode: um log em arquivo (que fica) e um toast
// (que expira). É a ÚNICA forma correta de um plugin falar nesta configuração — a razão
// está medida abaixo, e este arquivo é o lugar canônico dela.
//
// FICA FORA DE `plugin/` DE PROPÓSITO: o OpenCode carrega sozinho todo `.ts` daquela pasta
// (é assim que o `llama-launcher.ts` roda sem estar declarado no `opencode.jsonc`). Um
// módulo de apoio lá dentro seria importado como se fosse plugin. Aqui é só um arquivo que
// os plugins importam por caminho relativo (`../lib/aviso.ts`), resolvido pelo Bun na hora
// do `import()` do próprio plugin.
//
// === POR QUE NENHUM PLUGIN PODE USAR `console.*` (medido em 2026-08-28) =================
// Até essa data os plugins logavam com `console.error`, e isso SUJAVA O TUI DE FORMA
// PERMANENTE. São duas coisas somadas, e nenhuma delas é do llama.cpp nem do modelo:
//   (a) o Bun COLORE `console.error` de vermelho (`\x1b[0m\x1b[31m…\x1b[0m`) sempre que
//       ANSI está ligado — medido com `FORCE_COLOR=1 bun -e 'console.error("x")'`. Não é o
//       OpenCode classificando a linha como erro: `console.warn` e `console.log` saem sem
//       cor nenhuma. Ou seja, até `modelo pronto em :8009` aparecia em VERMELHO.
//   (b) desde a 1.18 o TUI é o OpenTUI — TypeScript, NO MESMO processo Bun do servidor e
//       dos plugins — e ele desenha por DIFF contra um shadow buffer. Um write cru no fd 2
//       não passa por esse buffer: cai onde o cursor estiver (na prática, dentro da caixa
//       do prompt) e o renderer continua achando que aquelas células têm o conteúdo antigo,
//       então nunca as repinta. Reproduzido com um plugin de teste em tmux 110x30: a linha
//       seguia lá depois de 35 s parado, depois de o placeholder rotacionar POR BAIXO dela
//       e depois de digitar no prompt. Só um resize (repintura total) limpava.
// TROCAR PARA `console.log` NÃO RESOLVE: tira o vermelho e mantém o entulho, porque a causa
// é o write cru, não o nível. Daí as duas saídas deste módulo.
//
// DOSE — a regra que os três plugins seguem: TUDO vai para o log; para o toast vai só o que
// o operador precisa ver ENQUANTO acontece (uma mudança de estado que o deixa esperando, ou
// uma falha). Aviso repetido é como um aviso deixa de ser lido — e os plugins desenham
// todos na MESMA superfície, então a dose de um consome a atenção dos outros.

import { appendFileSync, mkdirSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

// As quatro variantes que o `tui.toast.show` do OpenCode aceita; qualquer outra é
// recusada no schema e o aviso some sem deixar rastro.
export type Variante = "info" | "success" | "warning" | "error"
export type Toast = (msg: string, variante: Variante, duracaoMs?: number) => void
export type Log = (msg: string) => void

// Tipo FROUXO de propósito: o `client` que o plugin recebe vem do `@opencode-ai/plugin`, e a
// versão instalada aqui (1.18.8) já esteve defasada do binário (1.18.21), o que obrigava a
// alargar o tipo de `session.compacted` à mão nos consumidores. Casar a assinatura exata faria
// este módulo quebrar a cada defasagem, para não ganhar checagem nenhuma em troca: o Bun
// apaga os tipos, e a chamada já é protegida por try/catch.
export type ClienteTui = { tui?: { showToast?: (opcoes: any) => any } }

// Diretório NEUTRO dos plugins. Não é dentro de `~/.local/share/opencode/log/` porque
// aquele é do OpenCode, que rotaciona e poda o que há lá — log de plugin sumiria junto sem
// avisar. Plugin que tenha um par natural de leitura (o `llama-launcher.ts` e o
// `llama-server-ud4xl.log`) passa o `dir` dele e grava ao lado do par.
export const DIR_PADRAO = join(homedir(), ".local", "share", "opencode-plugins")

// Síncrono porque são poucas linhas por sessão e ordem importa mais que latência num log de
// diagnóstico. Erro é ENGOLIDO: plugin que estoura porque não conseguiu escrever o próprio
// log seria pior que o log perdido — a mesma regra vale para o toast.
export function criarLog(nome: string, opcoes: { dir?: string; arquivo?: string } = {}): Log {
  const dir = opcoes.dir ?? DIR_PADRAO
  const caminho = join(dir, opcoes.arquivo ?? `${nome}.log`)
  return (msg: string) => {
    try {
      mkdirSync(dir, { recursive: true })
      appendFileSync(caminho, `${new Date().toISOString()} [${nome}] ${msg}\n`)
    } catch {
      /* ver acima */
    }
  }
}

// `client.tui.showToast` (POST /tui/show-toast) é desenhado PELO renderer, entra no shadow
// buffer como qualquer outro elemento e expira sozinho — é o oposto exato do defeito (b).
// Em `opencode run` não há TUI e a chamada falha: IGNORADO de propósito, porque a linha
// correspondente já foi para o log de qualquer forma.
export function criarToast(client: ClienteTui, titulo: string, duracaoPadraoMs = 6_000): Toast {
  return (msg, variante, duracaoMs = duracaoPadraoMs) => {
    try {
      const r = client?.tui?.showToast?.({
        body: { title: titulo, message: msg, variant: variante, duration: duracaoMs },
      })
      // `void` + `catch` vazio: o toast é fogo-e-esquece. Uma rejeição não tratada aqui
      // derrubaria o turno por causa de um aviso.
      void Promise.resolve(r).catch(() => {})
    } catch {
      /* sem TUI */
    }
  }
}

// Atalho para o caso comum: o mesmo nome serve de prefixo no log e de título no toast.
export function criarAviso(
  client: ClienteTui,
  nome: string,
  opcoes: { dir?: string; arquivo?: string; titulo?: string; duracaoPadraoMs?: number } = {},
): { log: Log; toast: Toast } {
  return {
    log: criarLog(nome, opcoes),
    toast: criarToast(client, opcoes.titulo ?? nome, opcoes.duracaoPadraoMs),
  }
}
