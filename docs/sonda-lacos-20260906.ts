// Varredura do `opencode.db` que derivou os degraus dos guardas de laço (2026-09-06).
// Ver a seção "Os três laços de 04–06/09" em `calibracao-modelos-locais.md`.
//
//   bun docs/sonda-lacos-20260906.ts
//
// Não escreve nada: abre o banco em `readonly`. Roda em ~20 s com 285 sessões raiz.
//
// O QUE ELE MEDE, por sessão:
//   - `seq`  = maior sequência de compactações consecutivas SEM nenhuma escrita entre elas.
//              Compactação é a mensagem com `summary === true`; escrita é uma part de tool
//              `edit`/`write`/`patch`. Os dois eventos entram na MESMA linha do tempo, por
//              `time_created`, e é por isso que a conta é de sequência e não de total.
//   - `rep`  = fração das chamadas de leitura (`read`/`bash`/`grep`/`glob`) cujo tool+input
//              já tinha aparecido antes na sessão. É a métrica do segundo eixo do corte no
//              `guarda-recontexto.ts` — trocar o conjunto de ferramentas muda a taxa, e os
//              30% de lá valem para ESTE conjunto.
//
// CUIDADO AO COMPARAR COM O `guarda-recontexto.ts` EM EXECUÇÃO: aqui a taxa é da sessão
// FECHADA, vista de fora e inteira. O plugin decide com o que acumulou ATÉ o momento da
// compactação, então uma sessão que só passa a reler no fim tem taxa alta aqui e baixa lá.
// Este número serve para escolher o limiar, não para prever a atuação chamada a chamada.
import { Database } from "bun:sqlite"

const db = new Database(`${process.env.HOME}/.local/share/opencode/opencode.db`, { readonly: true })

const ESCRITA = new Set(["edit", "write", "patch"])
const LEITURA = new Set(["read", "bash", "grep", "glob"])

type Linha = { max: number; taxa: number; leituras: number; agente: string; min: number; titulo: string }

const linhas: Linha[] = []

for (const s of db
  .query("select id,title,agent,time_created,time_updated from session where parent_id is null")
  .all() as any[]) {
  const eventos: Array<[number, 0 | 1]> = []
  const vistas = new Set<string>()
  let leituras = 0
  let repetidas = 0

  for (const m of db.query("select id,data from message where session_id=?").all(s.id) as any[]) {
    const d = JSON.parse(m.data)
    if (d.summary === true) eventos.push([m.time_created ?? d.time?.created ?? 0, 1])
    for (const p of db.query("select data,time_created from part where message_id=?").all(m.id) as any[]) {
      const pd = JSON.parse(p.data)
      if (pd.type !== "tool") continue
      if (ESCRITA.has(pd.tool)) eventos.push([p.time_created, 0])
      if (LEITURA.has(pd.tool)) {
        leituras++
        const chave = `${pd.tool}:${JSON.stringify(pd.state?.input ?? {})}`
        if (vistas.has(chave)) repetidas++
        else vistas.add(chave)
      }
    }
  }

  // Sessão que nunca compactou não diz nada sobre este eixo.
  if (!eventos.some((e) => e[1] === 1)) continue

  eventos.sort((a, b) => a[0] - b[0])
  let corrida = 0
  let max = 0
  for (const [, tipo] of eventos) {
    if (tipo === 1) {
      corrida++
      if (corrida > max) max = corrida
    } else corrida = 0
  }

  linhas.push({
    max,
    taxa: leituras > 0 ? repetidas / leituras : 0,
    leituras,
    agente: s.agent,
    min: Math.round((s.time_updated - s.time_created) / 60000),
    titulo: (s.title ?? "").slice(0, 45),
  })
}

const dist: Record<number, number> = {}
for (const l of linhas) dist[l.max] = (dist[l.max] ?? 0) + 1

console.log(`sessões com ao menos uma compactação: ${linhas.length}`)
console.log("distribuição da maior sequência sem escrita:", JSON.stringify(dist))

const regra = (l: Linha, seqSozinha: number, seqComRep: number, rep: number) =>
  l.max >= seqSozinha || (l.max >= seqComRep && l.taxa >= rep)

console.log("\ntaxa de disparo por regra candidata:")
for (const [a, b, r] of [
  [3, 3, 0],
  [4, 4, 0],
  [5, 5, 0],
  [6, 3, 0.2],
  [6, 3, 0.3],
  [6, 4, 0.2],
] as Array<[number, number, number]>) {
  const n = linhas.filter((l) => regra(l, a, b, r)).length
  const desc = r === 0 ? `seq>=${a} sozinho` : `seq>=${a} OU (seq>=${b} e rep>=${Math.round(r * 100)}%)`
  console.log(`  ${desc.padEnd(38)} -> ${n}/${linhas.length}`)
}

console.log("\nsessões com seq>=3, por taxa de repetição:")
for (const l of linhas.filter((x) => x.max >= 3).sort((a, b) => b.taxa - a.taxa)) {
  console.log(
    `  seq=${String(l.max).padStart(2)} rep=${String(Math.round(l.taxa * 100)).padStart(3)}% ` +
      `(${String(l.leituras).padStart(4)} leituras) ${l.agente.padEnd(10)} ${String(l.min).padStart(4)}min | ${l.titulo}`,
  )
}
