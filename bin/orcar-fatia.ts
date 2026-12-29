#!/usr/bin/env bun
// Orça uma fatia antes de mandá-la para o modelo local: mede o custo real em tokens
// (endpoint /tokenize do llama-server, não estimativa por bytes) e compara com o gatilho de
// compactação, que é o que decide entre "roda" e "entra em laço de releitura".
//
//   bun bin/orcar-fatia.ts <prompt.txt> [--escrita=N] <arquivo que a fatia vai ler>...
//
// Sai 0 se cabe, 1 se não cabe.
//
// POR QUE ISTO EXISTE (2026-09-04, sessão ses_f958eb96fffe): um pedido de uma linha
// — "Implemente a Fase 3 do plano Feed Alfa" — rodou 38 minutos, 71 passos e 4 compactações
// sem escrever nada. A evidência que a tarefa exigia (~50k tokens) não cabia na janela útil
// por ciclo (~26k), então a compactação disparava antes de qualquer edição e o modelo relia
// tudo para reconstruir o que perdera. Passado por aqui, o pedido original reprova em 130%
// ANTES de gastar os 38 minutos; as 8 fatias em que ele foi quebrado passam.
//
// O QUE ELE É E O QUE NÃO É. Como PORTÃO BINÁRIO ("cabe / não cabe") ele serve: pega com
// folga o caso grosseiro. Como PREVISÃO não: medido contra as fatias reais, errou 6% para
// baixo numa e 38% para baixo noutra, que fez 29 turnos com muita edição enquanto o modelo
// aqui conta UMA escrita. Não leia a porcentagem como estimativa de custo.
//
// `--escrita=N` diz quantos tokens a fatia vai GERAR. Sem ele o pior caso assumido é
// reescrever tudo que leu, o que superestima demais uma fatia que só edita algumas linhas.

const CFG = `${process.env.HOME}/.config/opencode/opencode.jsonc`
const ENDPOINT = 'http://localhost:8009/tokenize'

// Piso pós-compactação medido nas sessões de 2026-09-04: prefixo estável do
// agente `typescript` (system + tools + AGENTS.md) e saída típica do resumo.
const PREFIXO_AGENTE = 9239
const RESUMO = 2500

function lerConfig(): { input: number; output: number; cauda: number } {
  const bruto = require('fs').readFileSync(CFG, 'utf8').replace(/^\s*\/\/.*$/gm, '')
  const cfg = JSON.parse(bruto)
  const m = cfg.provider.llamacpp.models['qwen3.8-27b-think'].limit
  return { input: m.input, output: m.output, cauda: cfg.compaction.preserve_recent_tokens }
}

async function tokens(texto: string): Promise<number> {
  const r = await fetch(ENDPOINT, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ content: texto }),
  })
  if (!r.ok) throw new Error(`tokenize devolveu ${r.status}`)
  return ((await r.json()) as { tokens: number[] }).tokens.length
}

const args = process.argv.slice(2)
const flagEscrita = args.find((a) => a.startsWith('--escrita='))
const escritaDeclarada = flagEscrita ? Number(flagEscrita.split('=')[1]) : null
const [promptPath, ...arquivos] = args.filter((a) => !a.startsWith('--'))
if (!promptPath) {
  console.error('uso: bun orcar.ts <prompt.txt> <arquivo a ler>...')
  process.exit(2)
}

const { input, output, cauda } = lerConfig()
const gatilho = input - output
const piso = PREFIXO_AGENTE + RESUMO + cauda
const janela = gatilho - piso

const fs = require('fs')
const custoPrompt = await tokens(fs.readFileSync(promptPath, 'utf8'))
let custoLeitura = 0
const linhas: string[] = []
for (const f of arquivos) {
  const t = await tokens(fs.readFileSync(f, 'utf8'))
  custoLeitura += t
  linhas.push(`  ${String(t).padStart(6)}  ${f}`)
}

// A escrita entra duas vezes: os tokens gerados e o eco do resultado da tool.
// Sem --escrita, assume o pior caso (reescrever tudo que leu), o que superestima
// muito uma fatia que só EDITA algumas linhas.
const escrita = (escritaDeclarada ?? Math.min(output, custoLeitura)) * 2
const total = PREFIXO_AGENTE + custoPrompt + custoLeitura + escrita

console.log(`config: input=${input} output=${output} cauda=${cauda}`)
console.log(`gatilho de compactação .... ${gatilho}`)
console.log(`piso pós-compactação ...... ${piso}  (prefixo ${PREFIXO_AGENTE} + resumo ${RESUMO} + cauda ${cauda})`)
console.log(`janela útil por ciclo ..... ${janela}`)
console.log('')
console.log(`prefixo do agente ......... ${PREFIXO_AGENTE}`)
console.log(`prompt da fatia ........... ${custoPrompt}`)
console.log('leituras:')
for (const l of linhas) console.log(l)
console.log(`escrita (gerada + eco) .... ${escrita}${escritaDeclarada === null ? '  [pior caso; use --escrita=N se a fatia só edita]' : ''}`)
console.log(`TOTAL ..................... ${total} de ${gatilho}  (${Math.round((total / gatilho) * 100)}%)`)

if (escritaDeclarada !== null && escritaDeclarada > output) {
  console.log(`\nNÃO CABE: a escrita declarada (${escritaDeclarada}) passa do teto de saída (${output}) e sai truncada.`)
  process.exit(1)
}
if (escritaDeclarada === null && custoLeitura > output * 4) {
  console.log(`\nAVISO: leitura (${custoLeitura}) muito maior que o teto de saída (${output}).`)
  console.log('Se a fatia precisa REESCREVER tudo que lê, ela não cabe numa tool call.')
}
if (total > gatilho) {
  console.log('\nNÃO CABE: vai compactar antes de terminar. Fatie menor.')
  process.exit(1)
}
console.log('\nCABE.')
