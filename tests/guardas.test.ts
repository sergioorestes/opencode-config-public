// Regressão dos guardas contra o laço de 2026-09-21 (`ses_f3a51d91effe…`): o 27B
// rodou o mesmo `ls` 46 vezes, com saída truncada, atravessando três resumos copiados, e nenhum
// guarda agiu. Os três consertos de 2026-09-22 dependem do FORMATO de coisas que são do
// OpenCode (o texto do truncamento, o `tool_<id>` do caminho, as mensagens de resumo), e é
// isso que este arquivo prende: se o formato mudar, o guarda volta a emudecer sem erro nenhum.
//
// Fixtures SINTÉTICAS de propósito — o repo é publicado, e a sessão real tinha conteúdo de
// projeto. O que importa é a forma, copiada da saída real: `...output truncated...`, linha em
// branco, `Full output saved to: <dir>/tool_<id>`, linha em branco, a cauda.
//
// Roda com `HOME=$(mktemp -d /tmp/guardas-test-XXXX) bun test tests/guardas.test.ts`, chamado pelo
// bloco (4g) do `conferir-config.sh`.
import { beforeAll, expect, setSystemTime, test } from "bun:test"
import { homedir } from "node:os"

// Os plugins gravam em `~/.local/share/opencode-plugins/`, e o Bun resolve o `homedir()` NA
// SUBIDA: trocar `process.env.HOME` aqui dentro não muda nada (medido — a primeira versão fez
// isso e sujou os logs reais). Quem chama passa `HOME` temporário; sem ele, o teste recusa
// rodar em vez de misturar linha de teste no log que o diagnóstico de laço lê.
if (!homedir().includes("guardas-test-")) {
  throw new Error("rode com HOME=$(mktemp -d /tmp/guardas-test-XXXX) — ver o bloco (4g) do conferir-config.sh")
}

let laco: any
let recontexto: any
let ciclo: any
let resumos: any[] = []
const toasts: any[] = []
const client: any = {
  tui: { showToast: async (toast: any) => { toasts.push(toast) } },
  session: { abort: async () => {}, messages: async () => ({ data: resumos }) },
}

beforeAll(async () => {
  laco = await (await import("../plugin/guarda-laco-tool.ts")).GuardaLacoToolLegado({ client } as any)
  recontexto = await (await import("../plugin/guarda-recontexto.ts")).GuardaRecontextoLegado({ client } as any)
  ciclo = await (await import("../plugin/guarda-ciclo.ts")).GuardaCicloLegado({ client } as any)
})

const CAUDA = Array.from({ length: 40 }, (_, i) => `src/routes/rota${i}.ts`).join("\n")
const truncada = (id: string) =>
  `...output truncated...\n\nFull output saved to: /tmp/opencode/tool-output/tool_${id}\n\n${CAUDA}\n`
const IDS = ["0c60e16fe001CDHBx17CvRKm9y", "0c60e6552001ojg15kuUNo2WoS", "0c60eb1f9001eaTjcKMc5vRBz1",
  "0c60ef0aa001AbCdEfGhIjKlMn", "0c60f3c1b001OpQrStUvWxYz01", "0c60f7d2c001ZyXwVuTsRqPoNm"]

test("saída truncada com caminho novo a cada chamada ainda conta como repetição", async () => {
  const args = { command: "ls src/routes/*.ts" }
  const sessionID = "ses_teste_laco"
  const vistos: string[] = []
  for (const id of IDS) {
    try {
      await laco["tool.execute.before"]({ tool: "bash", sessionID }, { args })
    } catch {
      vistos.push("recusada")
      continue
    }
    const o = { title: "", output: truncada(id), metadata: {} }
    await laco["tool.execute.after"]({ tool: "bash", sessionID, args }, o)
    vistos.push(o.output.includes("ATENÇÃO: esta é a") ? "aviso" : "executou")
  }
  expect(vistos).toEqual(["executou", "aviso", "aviso", "aviso", "recusada", "recusada"])
})

// Laço de 2026-09-23 (`ses_f2f8c2cf1ffe…`): mesma chamada, saída que só difere
// em PID, geometria, relógio e id de thread em hex. Forma copiada da saída real.
test("saída que só muda em números e hex conta como repetição", async () => {
  const args = { command: "app --gui & sleep 4; xdotool search --name App getwindowgeometry %@" }
  const sessionID = "ses_teste_numeros"
  const saida = (i: number) =>
    `Window ${60817419 + i}\n  Position: ${28 + i * 97},${172 + i * 31} (screen: 0)\n  Geometry: 600x900\n` +
    `2026-09-23 20:5${i}:0${i}.${400 + i} (   0.02${i}s) [        ${(0x87cda780 + i * 4099).toString(16).toUpperCase()}]` +
    `  AcpiUtils.cpp:229    ERR| Failed to parse ACPI output\n`
  const vistos: string[] = []
  for (let i = 0; i < 6; i++) {
    try {
      await laco["tool.execute.before"]({ tool: "bash", sessionID }, { args })
    } catch {
      vistos.push("recusada")
      continue
    }
    const o = { title: "", output: saida(i), metadata: {} }
    await laco["tool.execute.after"]({ tool: "bash", sessionID, args }, o)
    vistos.push(o.output.includes("ATENÇÃO: esta é a") ? "aviso" : "executou")
  }
  expect(vistos).toEqual(["executou", "aviso", "aviso", "aviso", "recusada", "recusada"])
})

test("saída truncada ganha o caminho do arquivo completo; saída curta fica intacta", async () => {
  const o = { title: "", output: truncada(IDS[0]), metadata: {} }
  await laco["tool.execute.after"]({ tool: "bash", sessionID: "ses_teste_trunc", args: { command: "x" } }, o)
  expect(o.output).toContain(`SAÍDA TRUNCADA: acima veio só o FIM. A saída completa está em /tmp/opencode/tool-output/tool_${IDS[0]}`)

  const curta = { title: "", output: "curta\n", metadata: {} }
  await laco["tool.execute.after"]({ tool: "bash", sessionID: "ses_teste_trunc", args: { command: "y" } }, curta)
  expect(curta.output).toBe("curta\n")
})

const resumo = (texto: string) => ({ info: { role: "assistant", summary: true }, parts: [{ type: "text", text: texto }] })

// O EIXO DE SEQUÊNCIA do `guarda-recontexto` (`REDIRECIONA`) não tinha teste — nem antes nem depois
// de 2026-09-25, quando ele desceu de 6 para 5. O caso do `Continue` logo abaixo PARECE cobri-lo
// e não cobre: as 3 leituras dele têm `args` idênticos, o que dá 67% de repetição e dispara pelo
// OUTRO eixo (`compactacoes >= 3 && taxa >= 30%`). Com `PARAR` em 6, em 5 ou em 9 aquele caso
// passa igual.
//
// O que isola o eixo é variar o `args` de cada leitura: a taxa de repetição cai a 0% e só a
// contagem de compactações sem escrita pode redirecionar. O par prende o degrau nos dois sentidos —
// subir para 6 quebra o primeiro caso, descer para 4 quebra o segundo. Descer importa: na
// simulação sobre as 557 sessões do `opencode.db`, `PARAR=4` dobra os cortes prematuros (4 -> 8)
// e `PARAR=5` os mantém em 4 com 27% mais cobertura, que é o motivo do valor escolhido.
// O que o guarda decidiu no fim de uma compactação: seguir calado ou seguir com a instrução de
// escrever injetada no system prompt. `corta` abaixo é sentinela para qualquer regressão.
const decisao = async (sessionID: string) => {
  const o = { enabled: true }
  await recontexto["experimental.compaction.autocontinue"]({ sessionID, overflow: false }, o)
  if (!o.enabled) return "corta"
  return (await instruido(sessionID)) ? "redireciona" : "segue"
}
const instruido = async (sessionID: string) => {
  const s = { system: ["base"] }
  await recontexto["experimental.chat.system.transform"]({ sessionID, model: { id: "qwen3.8-27b-think" } }, s)
  return s.system.some((t: string) => t.includes("LAÇO DE RECONTEXTO"))
}
const compactou = async (sessionID: string) => {
  await recontexto["experimental.session.compacting"]({ sessionID }, { context: [] })
  const d = await decisao(sessionID)
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID } } })
  return d
}
const porSequencia = async (sessionID: string, compactacoes: number) => {
  resumos = []
  for (let i = 0; i < 6; i++) {
    await recontexto["tool.execute.after"]({ tool: "read", sessionID, args: { filePath: `src/modulo${i}.ts` } })
  }
  for (let i = 0; i < compactacoes; i++) {
    await recontexto.event({ event: { type: "session.compacted", properties: { sessionID } } })
  }
  return decisao(sessionID)
}

test("5 compactações sem escrita redirecionam (não cortam) mesmo sem releitura", async () => {
  expect(await porSequencia("ses_teste_seq_corta", 5)).toBe("redireciona")
})

test("4 compactações sem escrita e sem releitura ainda não agem", async () => {
  expect(await porSequencia("ses_teste_seq_passa", 4)).toBe("segue")
})

// O DEGRAU TERMINAL, reposto em 2026-10-10. Este teste afirmava o oposto ("continua
// redirecionada") desde 2026-10-05, e foi exatamente o que a `ses_ede682211ffe…`
// cobrou: onze compactações e 5h30 de GPU depois do único empurrão, sem uma linha escrita.
test("redirecionada e sem escrever no ciclo seguinte: corta o auto-continue", async () => {
  const id = "ses_teste_redir_corta"
  await porSequencia(id, 5)
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID: id } } })
  expect(await compactou(id)).toBe("corta")
})

// Depois do corte quem digita é gente, e negar o rearme puniria a retomada — o mesmo motivo do
// `chat.message` zerar com mensagem humana. Sem isto a sessão retomada cairia no corte na
// primeira compactação seguinte, com a sequência inteira anterior à chegada do operador.
test("'Continue' do operador APÓS o corte rearma a sequência", async () => {
  const id = "ses_teste_redir_rearma"
  await porSequencia(id, 5)
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID: id } } })
  expect(await compactou(id)).toBe("corta")
  await recontexto["chat.message"]({ sessionID: id }, { parts: [{ type: "text", text: "Continue" }] })
  expect(await instruido(id)).toBe(false)
  expect(await compactou(id)).toBe("segue")
})

test("redirecionada e escreveu: a instrução some e a sessão segue", async () => {
  const id = "ses_teste_redir_escreve"
  await porSequencia(id, 5)
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID: id } } })
  expect(await instruido(id)).toBe(true)
  await recontexto["tool.execute.after"]({ tool: "write", sessionID: id, args: { filePath: "docs/99.md" } })
  expect(await instruido(id)).toBe(false)
  expect(await compactou(id)).toBe("segue")
  expect(await compactou(id)).toBe("segue")
})

test("a instrução não vai para o prompt do compactor", async () => {
  const id = "ses_teste_redir_compactor"
  await porSequencia(id, 5)
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID: id } } })
  await recontexto["experimental.session.compacting"]({ sessionID: id }, { context: [] })
  expect(await instruido(id)).toBe(false)
})

test("'Continue' do operador não zera a sequência; mensagem com direção zera", async () => {
  resumos = []
  const sessionID = "ses_teste_continue"
  const retomada = async (texto: string) => {
    for (let i = 0; i < 4; i++) await recontexto.event({ event: { type: "session.compacted", properties: { sessionID } } })
    for (let i = 0; i < 3; i++) await recontexto["tool.execute.after"]({ tool: "read", sessionID, args: { f: "a" } })
    await recontexto["chat.message"]({ sessionID }, { parts: [{ type: "text", text: texto }] })
    return decisao(sessionID)
  }
  expect(await retomada("Continue")).toBe("redireciona")
  expect(await retomada("continue com o item 3 do plano")).toBe("segue")
})

test("aumento de itens concluídos no todowrite conta como progresso", async () => {
  const sessionID = "ses_teste_progresso_todo"
  resumos = []
  expect(await porSequencia(sessionID, 5)).toBe("redireciona")
  await recontexto.event({ event: { type: "session.compacted", properties: { sessionID } } })

  await recontexto["tool.execute.after"]({
    tool: "todowrite",
    sessionID,
    args: { todos: [{ content: "analisar", status: "in_progress", priority: "high" }] },
  })
  await recontexto["tool.execute.after"]({
    tool: "todowrite",
    sessionID,
    args: { todos: [{ content: "analisar", status: "completed", priority: "high" }] },
  })

  expect(await compactou(sessionID)).toBe("segue")
  expect(await compactou(sessionID)).toBe("segue")
})

test("releitura por `shell`, o `bash` do v2, conta na taxa de repetição", async () => {
  const sessionID = "ses_teste_shell_v2"
  resumos = []
  for (let i = 0; i < 4; i++) {
    await recontexto["tool.execute.after"]({ tool: "shell", sessionID, args: { command: "sed -n '1,80p' src/modulo.ts" } })
  }
  for (let i = 0; i < 3; i++) await recontexto.event({ event: { type: "session.compacted", properties: { sessionID } } })
  expect(await decisao(sessionID)).toBe("redireciona")
})

// ── guarda-ciclo ────────────────────────────────────────────────────────────────
// O laço de 2026-09-29 (`ses_f1219d176ffe…`): três chamadas alternando em
// quatro voltas, quinze minutos, zero escrita. O `guarda-laco-tool` chegou a 3x e não
// travou (TRAVA=4, e a compactação zerou 16 registros no meio); o `guarda-recontexto` viu
// UMA compactação contra AVISA=2; o `guarda-sem-producao` viu 40 chamadas contra LIMIAR=150.
// Estes testes prendem o critério que cobre o vão: baixa diversidade na janela recente.
const CICLO = [
  { tool: "grep", args: { pattern: "QuoteSocketHub|new QuoteSocketConnection", path: "/p/tests" } },
  { tool: "read", args: { filePath: "/p/src/Program.cs", offset: 105, limit: 40 } },
  { tool: "read", args: { filePath: "/p/ts/server.ts", offset: 3330, limit: 200 } },
]

// Chamada EXECUTADA: passa pelo `before` e pelo `after`, como no opencode.
const passo = async (sessionID: string, p: { tool: string; args: any }, saida = "") => {
  await ciclo["tool.execute.before"]({ tool: p.tool, sessionID }, { args: p.args })
  await ciclo["tool.execute.after"]({ tool: p.tool, sessionID, args: p.args }, { title: "", output: saida, metadata: {} })
}

// Saída diferente a cada chamada, para os testes da concentração não caírem na volta repetida.
// Letras, não dígitos: dígito é mascarado no digest.
let saidas = 0
const unica = () => "x".repeat(++saidas)

// A ORDEM DOS HOOKS É A DA PASTA, não a do `opencode.jsonc` (2026-09-29): na config resolvida o
// `guarda-ciclo` vem antes do `guarda-leitura`. Quando este recusa, só o `before` do ciclo rodou —
// e a repetição que a própria recusa pede ("peça de novo") parecia um ciclo de dois alvos.
test("ciclo: leitura recusada por outra guarda depois deste não conta", async () => {
  const sessionID = "ses_ciclo_recusada"
  for (let i = 0; i < 12; i++) {
    await ciclo["tool.execute.before"]({ tool: "read", sessionID }, { args: CICLO[i % 2]!.args })
  }
})

test("ciclo: três alvos alternando travam na volta que fecha a janela", async () => {
  const sessionID = "ses_ciclo"
  let recusas = 0
  for (let volta = 0; volta < 4; volta++) {
    for (const p of CICLO) {
      try {
        await passo(sessionID, p, unica())
      } catch (err) {
        expect(String(err)).toContain("tocaram só")
        recusas++
      }
    }
  }
  // 8 leituras enchem a janela; da 9ª em diante a concentração em 3 alvos dispara a recusa.
  expect(recusas).toBeGreaterThan(0)
})

test("ciclo: escrita no meio limpa a sequência e nada trava", async () => {
  const sessionID = "ses_ciclo_escreve"
  for (let volta = 0; volta < 4; volta++) {
    for (const p of CICLO) await passo(sessionID, p)
    await passo(sessionID, {
      tool: "edit",
      args: { filePath: "/p/src/QuoteSocketHub.cs", oldString: `a${volta}`, newString: `b${volta}` },
    })
  }
})

test("ciclo: exploração com alvos distintos não é tocada", async () => {
  const sessionID = "ses_ciclo_diverso"
  for (let i = 0; i < 12; i++) {
    await passo(sessionID, { tool: "read", args: { filePath: `/p/src/Arquivo${i}.cs` } })
  }
})

test("ciclo: paginação do mesmo arquivo não conta como ciclo", async () => {
  const sessionID = "ses_ciclo_pagina"
  for (let i = 0; i < 12; i++) {
    await passo(sessionID, { tool: "read", args: { filePath: "/p/src/Grande.cs", offset: i * 200, limit: 200 } })
  }
})

test("ciclo: trava periodicamente sem nunca prender a sessão", async () => {
  // A trava zera a sequência, então a recusa seguinte só pode vir depois de outras 8
  // leituras cíclicas: pressão constante, nenhuma sessão presa. Em 24 chamadas em ciclo
  // o modelo leva mais de uma recusa, e a maioria das chamadas passa.
  const sessionID = "ses_ciclo_dose"
  let recusas = 0
  let passaram = 0
  for (let volta = 0; volta < 8; volta++) {
    for (const p of CICLO) {
      try {
        await passo(sessionID, p, unica())
        passaram++
      } catch (err) {
        expect(String(err)).toContain("tocaram só")
        recusas++
      }
    }
  }
  expect(recusas).toBeGreaterThan(1)
  expect(passaram).toBeGreaterThan(recusas)
})

test("ciclo: apply_patch do GPT limpa a sequência como write/edit", async () => {
  const sessionID = "ses_ciclo_apply_patch"
  for (let volta = 0; volta < 4; volta++) {
    for (const p of CICLO) await passo(sessionID, p)
    await passo(sessionID, { tool: "apply_patch", args: { patchText: `*** Begin Patch ${volta}` } })
  }
})

test("ciclo: regravar o mesmo arquivo não mascara uma volta mista de question, shell e write", async () => {
  const sessionID = "ses_ciclo_pr_ja_mergeado"
  const volta = [
    { tool: "question", args: { questions: [{ question: "Como prosseguir?" }] } },
    { tool: "bash", args: { command: "git add src/StreamClient.cs" } },
    { tool: "write", args: { path: "/p/.pr-body.md", content: "PR já mergeado" } },
    { tool: "bash", args: { command: "gh pr create --base main --head feat/item-30" } },
  ]
  let recusada = false
  for (let i = 0; i < 3 && !recusada; i++) {
    for (const p of volta) {
      try {
        await passo(sessionID, p, "mesmo resultado")
      } catch (err) {
        expect(String(err)).toContain("mesma volta")
        recusada = true
        break
      }
    }
  }
  expect(recusada).toBe(true)
})

test("ciclo: volta de `shell`, o `bash` do v2, trava como a de `bash`", async () => {
  const sessionID = "ses_ciclo_shell_v2"
  const volta = [
    { tool: "shell", args: { command: "grep -n search_path node_modules/postgres/src/index.js" } },
    { tool: "shell", args: { command: "sed -n '500,540p' node_modules/postgres/src/index.js" } },
  ]
  let recusada = false
  for (let i = 0; i < 3 && !recusada; i++) {
    for (const p of volta) {
      try {
        await passo(sessionID, p, "mesmo resultado")
      } catch (err) {
        expect(String(err)).toContain("mesma volta")
        recusada = true
        break
      }
    }
  }
  expect(recusada).toBe(true)
})

test("resumo terminal corta o auto-continue; trabalho ativo continua", async () => {
  const terminal = [
    "## Objective", "Concluído: integrar o item 30.", "", "## Work State", "### Completed",
    "- PR mergeado.", "### Active", "- (none)", "### Blocked", "- (none)", "",
    "## Next Move", "1. (none)",
  ].join("\n")
  resumos = [resumo(terminal)]
  const encerrado = { enabled: true }
  await recontexto["experimental.compaction.autocontinue"]({ sessionID: "ses_resumo_terminal" }, encerrado)
  expect(encerrado.enabled).toBe(false)

  resumos = [resumo(terminal.replace("### Active\n- (none)", "### Active\n- Rodar o build"))]
  const ativo = { enabled: true }
  await recontexto["experimental.compaction.autocontinue"]({ sessionID: "ses_resumo_ativo" }, ativo)
  expect(ativo.enabled).toBe(true)
  resumos = []
})

test("ciclo: uma leitura de ruído no meio das voltas não desarma o guarda", async () => {
  // A sequência que derrubou a primeira versão (limite de alvos distintos): A,B,C,A,B,D,C,C,A,B,C,A,B,C.
  const sessionID = "ses_ciclo_ruido"
  const [A, B, C] = CICLO
  const D = { tool: "read", args: { filePath: "/p/src/QuoteSocketConnection.cs" } }
  let recusas = 0
  for (const p of [A, B, C, A, B, D, C, C, A, B, C, A, B, C]) {
    try {
      await passo(sessionID, p!, unica())
    } catch (err) {
      expect(String(err)).toContain("tocaram só")
      recusas++
    }
  }
  expect(recusas).toBeGreaterThan(0)
})

// O laço de 2026-10-08 (`ses_ee2e4c1a3ffe…`): seis `bash` em volta, a mesma saída a
// cada volta, até o operador abortar. Seis alvos espalham a janela de 8 (nenhum chega a 3) e o
// `guarda-laco-tool` estaciona em "3ª vez" com a janela de 16: nenhum dos dois travava.
const VOLTA_LONGA = Array.from({ length: 6 }, (_, i) => ({ tool: "bash", args: { command: `grep -n alvo${i} docs/plano.md` } }))

// Quantas chamadas passam antes da primeira recusa; `null` se nenhuma é recusada.
const ateRecusar = async (
  sessionID: string,
  voltas: number,
  saida: (volta: number, i: number) => string,
  entreVoltas?: (volta: number) => Promise<void>,
) => {
  let passaram = 0
  for (let volta = 0; volta < voltas; volta++) {
    await entreVoltas?.(volta)
    for (const [i, p] of VOLTA_LONGA.entries()) {
      try {
        await passo(sessionID, p, saida(volta, i))
      } catch (err) {
        expect(String(err)).toContain("mesma volta")
        return passaram
      }
      passaram++
    }
  }
  return null
}

test("ciclo: volta de seis chamadas repetida com a mesma saída trava ao abrir a 3ª volta", async () => {
  expect(await ateRecusar("ses_ciclo_volta_longa", 4, (_, i) => `achado do alvo ${"abcdef"[i]}`)).toBe(12)
})

test("ciclo: a mesma chamada repetida em sequência fica com o guarda-laco-tool", async () => {
  // `A A A A` casa com uma volta de 2; recusar aqui adiaria o abort por vetos do outro guarda.
  // Vale também quando a saída alterna (`docker ps` com o container caindo e voltando).
  for (let i = 0; i < 7; i++) await passo("ses_ciclo_volta_unica", VOLTA_LONGA[0]!, "mesma saída")
  for (let i = 0; i < 7; i++) await passo("ses_ciclo_volta_alterna", VOLTA_LONGA[0]!, "ab"[i % 2]!)
})

test("ciclo: a mesma volta com saída nova a cada vez não trava", async () => {
  // Releitura que traz informação nova (estado de CI, log que cresce) não é laço.
  expect(await ateRecusar("ses_ciclo_volta_muda", 4, (volta, i) => `estado ${"abcd"[volta]} do alvo ${i}`)).toBeNull()
})

test("ciclo: volta repetida através da compactação só trava na 2ª volta depois do corte", async () => {
  // Reler a volta logo depois de compactar pode ser recuperação: o resultado saiu do contexto.
  const sessionID = "ses_ciclo_volta_compacta"
  const compacta = async (volta: number) => {
    if (volta === 1) await ciclo.event({ event: { type: "session.compacted", properties: { sessionID } } })
  }
  expect(await ateRecusar(sessionID, 4, () => "mesma saída", compacta)).toBe(18)
})

const mensagem = (sessionID: string, texto: string, extra: object = {}) =>
  ciclo["chat.message"]({ sessionID }, { parts: [{ type: "text", text: texto, ...extra }] })

test("ciclo: pedido novo do operador zera a volta; 'continue' e o auto-continue não", async () => {
  const pede = (sessionID: string, texto: string, extra?: object) => async (volta: number) => {
    if (volta === 1) await mensagem(sessionID, texto, extra)
  }
  const sid = ["ses_ciclo_volta_pedido", "ses_ciclo_volta_continue", "ses_ciclo_volta_auto"]
  expect(await ateRecusar(sid[0]!, 4, () => "mesma saída", pede(sid[0]!, "agora confira o outro serviço"))).toBe(18)
  expect(await ateRecusar(sid[1]!, 4, () => "mesma saída", pede(sid[1]!, "Continue."))).toBe(12)
  const auto = pede(sid[2]!, "Continue if you have next steps", { synthetic: true, metadata: { compaction_continue: true } })
  expect(await ateRecusar(sid[2]!, 4, () => "mesma saída", auto)).toBe(12)
})

test("ciclo: volta repetida fora da janela de tempo não trava", async () => {
  // As duas voltas têm de caber em `JANELA_MS` (15 min), como na concentração.
  const sessionID = "ses_ciclo_volta_lenta"
  const inicio = Date.now()
  const pula = async (volta: number) => setSystemTime(new Date(inicio + volta * 16 * 60_000))
  try {
    expect(await ateRecusar(sessionID, 3, () => "mesma saída", pula)).toBeNull()
  } finally {
    setSystemTime()
  }
})

// ── todo arquivo de plugin exporta UMA definição v2 ─────────────────────────────
//
// O OpenCode 2 não chama mais cada função exportada: exige exatamente um `default` que seja
// uma definição `{ id, setup }`. As funções nomeadas abaixo são o núcleo legado coberto pelos
// testes; o carregador ignora essas exportações e executa somente a definição padrão.
test("todo arquivo de plugin exporta uma definição v2 padrão", async () => {
  const { readdirSync, readFileSync } = await import("node:fs")
  const { join } = await import("node:path")
  const raiz = join(import.meta.dir, "..")
  const ids = new Set<string>()
  for (const pasta of ["plugin", "plugins"]) {
    for (const nome of readdirSync(join(raiz, pasta))) {
      if (!/\.(ts|js)$/.test(nome)) continue
      const texto = readFileSync(join(raiz, pasta, nome), "utf8")
      expect(texto.match(/^export\s+default\b/gm)?.length ?? 0).toBe(1)
      const definicao = (await import(join(raiz, pasta, nome))).default
      expect(typeof definicao).toBe("object")
      expect(typeof definicao?.id).toBe("string")
      expect(typeof definicao?.setup).toBe("function")
      expect(ids.has(definicao.id)).toBe(false)
      ids.add(definicao.id)
    }
  }
})

// ── lista-estagnada: em Code Mode o lembrete vai para o `execute` (2026-10-20) ─────────
// Na v2 todo `todowrite` roda aninhado num `execute` (554 aninhados, 0 em primeiro nível até 2026-10-20); o resultado de
// uma chamada interna volta para o script, e só o do `execute` chega ao modelo.
const LISTA = [
  { content: "feito", status: "completed", priority: "high" },
  { content: "corrigir os testes", status: "in_progress", priority: "high" },
]
const todowrite = (sessionID: string, todos: any[]) =>
  [{ tool: "todowrite", sessionID, args: { todos } }, { title: "", output: "", metadata: {} }] as const
const saidaLista = () => ({ title: "", output: "ok", metadata: {} })
const listaNova = async () => (await import("../plugin/lista-estagnada.ts")).ListaEstagnada({ client } as any)

test("lista: em Code Mode o lembrete vai para o execute, não para as chamadas internas", async () => {
  const lista = await listaNova()
  const sessionID = "ses_lista_codemode"
  const execute = { tool: "execute", sessionID, args: {} }
  await lista["tool.execute.before"](execute, { args: {} })
  await lista["tool.execute.after"](...todowrite(sessionID, LISTA))
  await lista["tool.execute.after"](execute, saidaLista())
  await lista["tool.execute.before"](execute, { args: {} })
  const internas = Array.from({ length: 7 }, saidaLista)
  for (const o of internas) await lista["tool.execute.after"]({ tool: "read", sessionID, args: {} }, o)
  const externo = saidaLista()
  await lista["tool.execute.after"](execute, externo)
  expect(internas.map((o) => o.output)).toEqual(Array(7).fill("ok"))
  expect(externo.output).toContain("[lista de tarefas]")
  expect(externo.output).toContain("corrigir os testes")
})

test("lista: execute abortado sem after não emudece a guarda", async () => {
  const lista = await listaNova()
  const sessionID = "ses_lista_execute_abortado"
  const execute = { tool: "execute", sessionID, args: {} }
  await lista["tool.execute.before"](execute, { args: {} })
  await lista["tool.execute.after"](...todowrite(sessionID, LISTA))
  await lista["tool.execute.after"](execute, saidaLista())
  await lista["tool.execute.before"](execute, { args: {} })
  await lista["tool.execute.before"](execute, { args: {} })
  for (let i = 0; i < 7; i++) await lista["tool.execute.after"]({ tool: "read", sessionID, args: {} }, saidaLista())
  const externo = saidaLista()
  await lista["tool.execute.after"](execute, externo)
  expect(externo.output).toContain("[lista de tarefas]")
})

test("lista: lista toda concluída não gera lembrete", async () => {
  const lista = await listaNova()
  const sessionID = "ses_lista_concluida"
  await lista["tool.execute.after"](...todowrite(sessionID, LISTA.map((i) => ({ ...i, status: "completed" }))))
  const saidas = Array.from({ length: 10 }, saidaLista)
  for (const o of saidas) await lista["tool.execute.after"]({ tool: "read", sessionID, args: {} }, o)
  expect(saidas.map((o) => o.output)).toEqual(Array(10).fill("ok"))
})

test("lista: sem Code Mode o lembrete continua no resultado da própria ferramenta", async () => {
  const lista = await listaNova()
  const sessionID = "ses_lista_sem_codemode"
  await lista["tool.execute.after"](...todowrite(sessionID, LISTA))
  const saidas = Array.from({ length: 7 }, saidaLista)
  for (const o of saidas) await lista["tool.execute.after"]({ tool: "read", sessionID, args: {} }, o)
  expect(saidas.slice(0, 6).map((o) => o.output)).toEqual(Array(6).fill("ok"))
  expect(saidas[6]!.output).toContain("[lista de tarefas]")
})

// ── plugin que RELIGA a sessão tem de respeitar o abort ─────────────────────────
//
// O laço de 2026-09-30 nasceu de um plugin desfazendo o abort de outro: o `guarda-laco` parou a
// sessão e a cobrança do `lista-estagnada` a religou 0,5 s depois. Abort — do operador (Esc) ou
// de um guarda — quer a sessão PARADA. Todo plugin que manda prompt por conta própria tem de
// olhar o `MessageAbortedError` antes; conferência estática, como a de cima, para pegar o
// próximo plugin que nascer sem isso.
test("plugin que chama session.prompt trata MessageAbortedError", async () => {
  const { readdirSync, readFileSync } = await import("node:fs")
  const { join } = await import("node:path")
  const raiz = join(import.meta.dir, "..")
  for (const pasta of ["plugin", "plugins"]) {
    for (const nome of readdirSync(join(raiz, pasta))) {
      if (!/\.(ts|js)$/.test(nome)) continue
      const texto = readFileSync(join(raiz, pasta, nome), "utf8")
      if (!/session\.(prompt|promptAsync)\s*\(/.test(texto)) continue
      expect({ arquivo: `${pasta}/${nome}`, trataAbort: texto.includes("MessageAbortedError") })
        .toEqual({ arquivo: `${pasta}/${nome}`, trataAbort: true })
    }
  }
})

// ── llama-launcher: a compactação redecide os threads do compactor (2026-10-07) ──────────────
// A instância que serviu as compactações #5 e #6 da `ses_ee8f0d464ffe…` nasceu `4 4` num título.
// O que se prende aqui é o lado do plugin: compactação chama `/reavaliar/compactor` mesmo com o
// servidor de pé; título não chama o launcher; launcher sem a rota (404) cai no `/start`.
test("llama-launcher: compactação pede a reavaliação; título com o servidor de pé não chama o launcher", async () => {
  const original = globalThis.fetch
  const chamadas: string[] = []
  let reavaliarResponde = 200
  let compactorNoAr = true
  globalThis.fetch = (async (url: any, init?: any) => {
    const u = String(url)
    chamadas.push(`${init?.method ?? "GET"} ${u.replace(/^http:\/\/127\.0\.0\.1:/, "")}`)
    if (u.endsWith("/reavaliar/compactor")) return new Response("{}", { status: reavaliarResponde })
    if (u.endsWith(":8010/health")) return new Response("{}", { status: compactorNoAr ? 200 : 503 })
    return new Response("{}", { status: 200 })
  }) as any
  try {
    const plugin = await (await import("../plugin/llama-launcher.ts")).LlamaLauncherLegado({ $: {} as any, client } as any)
    const params = (agent: string) =>
      plugin["chat.params"]!({ sessionID: "s", agent, model: { providerID: "compactor", id: "qwen35-9b-q4km" } } as any, {} as any)

    await params("title")
    expect(chamadas).toEqual(["GET 8010/health"])

    chamadas.length = 0
    await params("compaction")
    expect(chamadas).toEqual(["POST 8011/reavaliar/compactor", "GET 8010/health"])

    chamadas.length = 0
    reavaliarResponde = 404
    compactorNoAr = false
    setTimeout(() => { compactorNoAr = true }, 50)
    await params("compaction")
    expect(chamadas.slice(0, 3)).toEqual(["POST 8011/reavaliar/compactor", "GET 8010/health", "POST 8011/start/compactor"])
  } finally {
    globalThis.fetch = original
  }
})

test("llama-launcher v2: mantém Qwen local, escolhe Haiku para Opus e Luna low para Terra e Sol", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  expect(modulo.modeloCompactadorV2({ providerID: "llamacpp", id: "qwen3.8-27b-think" })).toBeUndefined()
  expect(modulo.modeloCompactadorV2({ providerID: "claude-agent", id: "opus" })).toEqual({
    providerID: "claude-agent", id: "haiku",
  })
  expect(modulo.modeloCompactadorV2({ providerID: "openai", id: "gpt-6.1-terra" })).toEqual({
    providerID: "openai", id: "gpt-6-luna", variant: "low",
  })
  expect(modulo.modeloCompactadorV2({ providerID: "openai", id: "gpt-6.2-sol" })).toEqual({
    providerID: "openai", id: "gpt-6-luna", variant: "low",
  })
  expect(modulo.modeloCompactadorV2({ providerID: "claude-agent", id: "haiku" })).toBeUndefined()
})

test("llama-launcher v2: compactação dedicada devolve resumo e pula o modelo da sessão", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const chamadas: any[] = []
  const evento: any = {
    model: { providerID: "claude-agent", id: "opus" },
    messages: [{ role: "user", content: [{ type: "text", text: "Editei src/Program.cs" }] }],
  }
  await modulo.compactarEmModeloDedicadoV2(evento, async (input: any) => {
    chamadas.push(input)
    return { text: "## Estado do trabalho\n- Program.cs editado" }
  })
  expect(chamadas).toHaveLength(1)
  expect(chamadas[0].model).toEqual({ providerID: "claude-agent", id: "haiku" })
  expect(chamadas[0].prompt).toContain("Editei src/Program.cs")
  expect(evento.result).toEqual({ summary: "## Estado do trabalho\n- Program.cs editado" })
})

test("llama-launcher v2: caminho legado do compactador local continua sem ferramentas nem envelope XML", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const promptNativo = [
    "You MUST use this format for your response (you may omit sections that aren't applicable). Do not include the <template> tags in your response.",
    "<template>",
    "## Objective",
    "- objetivo",
    "## Work State",
    "### Active",
    "- trabalho",
    "## Next Move",
    "1. continuar",
    "</template>",
  ].join("\n")
  const evento: any = {
    model: { providerID: "llamacpp", id: "qwen3.8-27b-think" },
    system: [{ type: "text", text: "base" }],
    messages: [
      { role: "user", content: [{ type: "text", text: "A tag <template> citada pelo usuário fica." }] },
      { role: "user", content: [{ type: "text", text: promptNativo }] },
    ],
    tools: { shell: {} },
    options: {},
  }
  modulo.prepararCompactacaoV2(evento)
  expect(evento.system[0].text).toContain("somente o resumo estruturado")
  expect(evento.system[0].text).toContain("sem chamar ferramentas")
  expect(evento.system[0].text).toContain("sem delimitadores XML")
  expect(evento.messages[0].content[0].text).toContain("<template>")
  expect(evento.messages[1].content[0].text).not.toContain("<template>")
  expect(evento.messages[1].content[0].text).not.toContain("</template>")
  expect(evento.messages[1].content[0].text).not.toContain("Do not include the <template>")
  expect(evento.messages[1].content[0].text).toContain("## Objective")
  expect(evento.messages[1].content[0].text).toContain("## Work State")
  expect(evento.messages[1].content[0].text).toContain("## Next Move")
  expect(evento.tools).toEqual({})
  expect(evento.options.temperature).toBe(0.2)

  const original = globalThis.fetch
  globalThis.fetch = (async (url: any) =>
    new Response("{}", { status: String(url).endsWith(":8010/health") ? 200 : 200 })) as any
  try {
    const request: any = { kind: "compaction", model: evento.model, baseURL: "http://127.0.0.1:8009/v1" }
    await modulo.rotearCompactacaoV2(request)
    expect(request.baseURL).toBe("http://127.0.0.1:8010/v1")

    const normal: any = { kind: "primary", model: evento.model, baseURL: "http://127.0.0.1:8009/v1" }
    await modulo.rotearCompactacaoV2(normal)
    expect(normal.baseURL).toBe("http://127.0.0.1:8009/v1")
  } finally {
    globalThis.fetch = original
  }
})

test("llama-launcher v2: remove o envelope do corpo HTTP final da compactação", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const promptNativo = [
    "You MUST use this format for your response (you may omit sections that aren't applicable). Do not include the <template> tags in your response.",
    "<template>",
    "## Objective",
    "- objetivo",
    "## Work State",
    "### Active",
    "- trabalho",
    "## Next Move",
    "1. continuar",
    "</template>",
  ].join("\n")
  const evento: any = {
    kind: "compaction",
    model: { providerID: "llamacpp", id: "qwen3.8-27b-think" },
    request: new Request("http://127.0.0.1:8010/v1/chat/completions", {
      method: "POST",
      headers: { "content-type": "application/json", "content-length": "999" },
      body: JSON.stringify({
        messages: [
          { role: "user", content: "A tag <template> citada pelo usuário fica." },
          { role: "user", content: [{ type: "text", text: promptNativo }] },
        ],
      }),
    }),
  }

  await modulo.limparRequisicaoCompactacaoV2(evento)

  const corpo: any = await evento.request.json()
  expect(corpo.messages[0].content).toContain("<template>")
  expect(corpo.messages[1].content[0].text).not.toContain("<template>")
  expect(corpo.messages[1].content[0].text).not.toContain("</template>")
  expect(corpo.messages[1].content[0].text).not.toContain("Do not include the <template>")
  expect(corpo.messages[1].content[0].text).toContain("## Objective")
  expect(evento.request.headers.has("content-length")).toBe(false)

  const { readFileSync, statSync } = await import("node:fs")
  expect(readFileSync(modulo.CAMINHO_ULTIMA_COMPACTACAO, "utf8")).toBe(JSON.stringify(corpo))
  expect(statSync(modulo.CAMINHO_ULTIMA_COMPACTACAO).mode & 0o777).toBe(0o600)
})

test("llama-launcher v2: sistema da compactação local fica só com a instrução do plugin", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const preparo: any = { model: { providerID: "llamacpp", id: "qwen3.8-27b-think" }, system: [], messages: [], tools: {}, options: {} }
  modulo.prepararCompactacaoV2(preparo)
  const sistema: string = preparo.system[0].text
  const evento: any = requisicaoCompactacao([
    { role: "system", content: `${sistema}\nResponda SEMPRE em Português do Brasil. Você é a via .NET…` },
    { role: "user", content: "conversa" },
  ])

  await modulo.limparRequisicaoCompactacaoV2(evento)

  const corpo: any = await evento.request.json()
  expect(corpo.messages[0].content).toBe(sistema)
  expect(corpo.messages[1].content).toBe("conversa")
})

test("llama-launcher v2: registra a sessão dona do 27B e da compactação local", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const { readFileSync, existsSync, rmSync } = await import("node:fs")
  const { join } = await import("node:path")
  const local = { providerID: "llamacpp", id: "qwen3.8-27b-think" }
  for (const f of ["dono-27b", "dono-compactor"]) rmSync(join(modulo.DIR_DONOS, f), { force: true })

  modulo.registrarDono({ sessionID: "ses_a", kind: "primary", model: local })
  modulo.registrarDono({ sessionID: "ses_b", kind: "compaction", model: local })
  modulo.registrarDono({ sessionID: "ses_c", kind: "title", model: local })
  modulo.registrarDono({ sessionID: "ses_d", kind: "primary", model: { providerID: "claude-agent", id: "opus" } })

  expect(readFileSync(join(modulo.DIR_DONOS, "dono-27b"), "utf8")).toBe("ses_a")
  expect(readFileSync(join(modulo.DIR_DONOS, "dono-compactor"), "utf8")).toBe("ses_b")
  expect(existsSync(join(modulo.DIR_DONOS, "dono-title"))).toBe(false)
})

test("llama-launcher v2: sistema sem a instrução do plugin não é podado", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const evento: any = requisicaoCompactacao([{ role: "system", content: "prompt alheio" }, { role: "user", content: "c" }])
  await modulo.limparRequisicaoCompactacaoV2(evento)
  expect((await evento.request.json()).messages[0].content).toBe("prompt alheio")
})

// ses_eb8678711ffe (2026-10-17): read de 52.400 chars levou o prompt a 65.462 tokens no 9B de
// janela 65.536 — 74 tokens de resumo, `truncated = 1`, falha idêntica a cada nova tentativa.
const contadorPorChars = (razao: number) => ({
  mensagens: async (ms: any[]) => Math.ceil(ms.reduce((s, m) => s + JSON.stringify(m.content).length, 0) / razao),
  texto: async (t: string) => Math.ceil(t.length / razao),
})
const requisicaoCompactacao = (messages: any[]) => ({
  kind: "compaction",
  model: { providerID: "llamacpp", id: "qwen3.8-27b-think" },
  request: new Request("http://127.0.0.1:8010/v1/chat/completions", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ messages }),
  }),
})

test("llama-launcher v2: prompt de compactação acima da janela do 9B encolhe a maior saída de ferramenta", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const leitura = "# roteiro\n" + "linha do roteiro de itens abertos\n".repeat(1600)
  const evento: any = requisicaoCompactacao([
    { role: "system", content: "resuma" },
    { role: "user", content: "histórico ".repeat(13000) },
    { role: "tool", tool_call_id: "1", content: "saída curta" },
    { role: "tool", tool_call_id: "2", content: leitura },
  ])
  const contador = contadorPorChars(2.8)
  expect(await contador.mensagens(JSON.parse(await evento.request.clone().text()).messages)).toBeGreaterThan(61440)

  await modulo.limparRequisicaoCompactacaoV2(evento, contador)

  const corpo: any = await evento.request.json()
  expect(await contador.mensagens(corpo.messages)).toBeLessThanOrEqual(65536 - 4096)
  expect(corpo.messages[3].content.startsWith("# roteiro\n")).toBe(true)
  expect(corpo.messages[3].content).toContain("saída cortada para caber na janela do compactador")
  expect(corpo.messages[1].content).toBe("histórico ".repeat(13000))
  expect(corpo.messages[2].content).toBe("saída curta")
})

test("llama-launcher v2: corte converge mesmo com 1 caractere por token", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const { messages, antes, depois } = await modulo.cortarParaCaber(
    [{ role: "user", content: "x".repeat(20000) }, { role: "tool", content: "a1b2c3".repeat(12000) }],
    contadorPorChars(1),
  )
  expect(antes).toBeGreaterThan(61440)
  expect(depois).toBeLessThanOrEqual(61440)
  expect(messages[0]!.content).toBe("x".repeat(20000))
})

test("llama-launcher v2: saída no piso não é recortada e o aviso cita o tamanho original", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const chamadas: string[] = []
  const contador = {
    mensagens: async (ms: any[]) => (chamadas.push("m"), Math.ceil(ms.reduce((s, m) => s + String(m.content).length, 0) / 2)),
    texto: async (t: string) => (chamadas.push("t"), Math.ceil(t.length / 2)),
  }
  const { messages } = await modulo.cortarParaCaber(
    [{ role: "user", content: "h".repeat(200000) }, { role: "tool", content: "r".repeat(52400) }],
    contador,
  )
  expect(String(messages[1]!.content)).toContain("2000 de 52400 caracteres")
  expect(String(messages[1]!.content).match(/saída cortada/g)?.length).toBe(1)
  expect(chamadas.length).toBeLessThanOrEqual(4)
})

test("llama-launcher v2: muitas saídas médias convergem abaixo do teto", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const messages = [
    { role: "user", content: "u".repeat(10000) },
    ...Array.from({ length: 20 }, (_, i) => ({ role: "tool", content: String(i).padEnd(4000, "z") })),
  ]
  const r = await modulo.cortarParaCaber(messages, contadorPorChars(1))
  expect(r.antes).toBeGreaterThan(61440)
  expect(r.depois).toBeLessThanOrEqual(61440)
})

test("llama-launcher v2: argumentos grandes de tool_calls não pulam a contagem", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  let consultas = 0
  const contador = { mensagens: async () => (consultas++, 1000), texto: async () => 1 }
  const evento: any = requisicaoCompactacao([
    { role: "user", content: "pedido" },
    { role: "assistant", content: "", tool_calls: [{ id: "1", type: "function", function: { name: "write", arguments: JSON.stringify({ content: "w".repeat(100000) }) } }] },
  ])
  await modulo.limparRequisicaoCompactacaoV2(evento, contador)
  expect(consultas).toBeGreaterThan(0)
})

test("llama-launcher v2: prompt de compactação que cabe na janela não é tocado", async () => {
  const modulo = await import("../plugin/llama-launcher.ts")
  const messages = [{ role: "user", content: "pedido" }, { role: "tool", content: "y".repeat(40000) }]
  const r = await modulo.cortarParaCaber(messages, contadorPorChars(3))
  expect(r.messages).toBe(messages)
  expect(r.depois).toBe(r.antes)
})

// ── guarda-erro-persistente: edita, roda, mesmo erro (`ses_e87a2ffb7ffe…`, 2026-10-27) ──
const erroNovo = async () =>
  (await import("../plugin/guarda-erro-persistente.ts")).GuardaErroPersistenteLegado({ client } as any)
const PERSISTENTE = (n: number) =>
  `[vec34] C2 sondas: {"eqId":0}\n47 |   if (!(await store.select()).length) throw new AlfaCredentialChanged()\n` +
  `error: alfa_credential_scope_changed\n      at assertAlfaCredentialCurrent (/p/escopo.ts:47:${n})\n`
const COMPILACAO = (linha: number) =>
  `src/Service/Guard.cs(${linha},9): error CS0103: The name 'pin' does not exist in the current context [/p/Service.csproj]\n`
const cicloDeErro = async (g: any, sessionID: string, saida: string) => {
  await g["tool.execute.after"]({ tool: "shell", sessionID, args: { command: "bun gen.ts" } }, { title: "", output: saida, metadata: {} })
  await g["tool.execute.after"]({ tool: "edit", sessionID, args: { path: "/p/gen.ts" } }, { title: "", output: "ok", metadata: {} })
  const o = { enabled: true }
  await g["experimental.compaction.autocontinue"]({ sessionID }, o)
  if (!o.enabled) return "corta"
  const s = { system: [] as string[] }
  await g["experimental.chat.system.transform"]({ sessionID }, s)
  return s.system.some((t) => t.includes("ERRO PERSISTENTE")) ? "redireciona" : "segue"
}

test("erro persistente: intercalado com outros, redireciona no 4º ciclo e corta quando volta", async () => {
  const g = await erroNovo()
  const id = "ses_erro_persistente"
  const ciclos = [PERSISTENTE(182), COMPILACAO(12), PERSISTENTE(190), PERSISTENTE(201), COMPILACAO(40), PERSISTENTE(203), PERSISTENTE(207)]
  const decisoes = []
  for (const saida of ciclos) decisoes.push(await cicloDeErro(g, id, saida))
  expect(decisoes).toEqual(["segue", "segue", "segue", "segue", "segue", "redireciona", "corta"])
})

test("erro persistente: erro de compilação com linha diferente a cada ciclo é o mesmo erro", async () => {
  const g = await erroNovo()
  const decisoes = []
  for (const linha of [12, 14, 19, 23]) decisoes.push(await cicloDeErro(g, "ses_erro_compilacao", COMPILACAO(linha)))
  expect(decisoes.at(-1)).toBe("redireciona")
})

test("erro persistente: `error:` em código-fonte lido por sed não é erro de execução", async () => {
  const g = await erroNovo()
  const codigo = "  if (r.code === 'x') return {\n    error: 'below_minimum',\n    error: r.error,\n  }\n"
  const decisoes = []
  for (let i = 0; i < 6; i++) decisoes.push(await cicloDeErro(g, "ses_erro_codigo", codigo))
  expect(decisoes.every((d) => d === "segue")).toBe(true)
})

test("erro persistente: 'Continue' não zera; pedido com direção zera; após o corte, 'Continue' rearma", async () => {
  const g = await erroNovo()
  const id = "ses_erro_retomada"
  const fala = (text: string) => g["chat.message"]({ sessionID: id }, { parts: [{ type: "text", text }] })
  for (let i = 0; i < 3; i++) await cicloDeErro(g, id, PERSISTENTE(i))
  await fala("Continue")
  expect(await cicloDeErro(g, id, PERSISTENTE(9))).toBe("redireciona")
  await fala("o C2 rotaciona o segredo antes do D1; restaure depois do C2")
  expect(await cicloDeErro(g, id, PERSISTENTE(10))).toBe("segue")
  for (let i = 0; i < 3; i++) await cicloDeErro(g, id, PERSISTENTE(i))
  expect(await cicloDeErro(g, id, PERSISTENTE(4))).toBe("corta")
  await fala("Continue")
  expect(await cicloDeErro(g, id, PERSISTENTE(5))).toBe("segue")
})

test("erro persistente: a instrução não vai para o prompt do compactor", async () => {
  const g = await erroNovo()
  const id = "ses_erro_compactor"
  for (let i = 0; i < 4; i++) await cicloDeErro(g, id, PERSISTENTE(i))
  await g["experimental.session.compacting"]({ sessionID: id }, { context: [] })
  const s = { system: [] as string[] }
  await g["experimental.chat.system.transform"]({ sessionID: id }, s)
  expect(s.system).toEqual([])
})
