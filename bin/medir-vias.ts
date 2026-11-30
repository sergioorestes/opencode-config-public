// Quanto tempo de parede cada via consumiu, e a que taxa. Somente leitura do opencode.db.
//
// Existe porque a decisão que ele alimenta é recorrente ("qual via recebe o trabalho") e o
// número envelhece: o alias passou a fixar Opus em 2026-09-16, então a fatia local cai
// sozinha e a tabela de `docs/vias-onde-o-trabalho-roda-20260916.md` precisa ser refeita
// antes de ser citada de novo.
//
// `horas` é PAREDE (time.completed - time.created), não geração pura: inclui fila e espera.
// Serve para comparar vias entre si; não serve para auditar um modelo isolado.
//
//   bun run bin/medir-vias.ts [dias]      (padrão: 30)
import { Database } from "bun:sqlite";

const dias = Number(process.argv[2] ?? 30);
const db = new Database(`${process.env.HOME}/.local/share/opencode/opencode.db`, { readonly: true });
const corte = Date.now() - dias * 24 * 3600 * 1000;

type Via = { turnos: number; seg: number; out: number; abortos: number; custo: number };
const por: Record<string, Via> = {};

for (const r of db.query(`SELECT data FROM message WHERE time_created > ?`).all(corte) as any[]) {
  const d = JSON.parse(r.data);
  if (d.role !== "assistant" || !d.providerID) continue;
  const via = (por[`${d.providerID}/${d.modelID}`] ??= { turnos: 0, seg: 0, out: 0, abortos: 0, custo: 0 });
  via.turnos++;
  const t = d.time ?? {};
  if (t.completed && t.created) via.seg += (t.completed - t.created) / 1000;
  via.out += d.tokens?.output ?? 0;
  via.custo += d.cost ?? 0;
  if (d.error?.name === "MessageAbortedError") via.abortos++;
}

console.log(`janela: ${dias} dia(s)`);
console.log("modelo".padEnd(32) + "turnos  horas  tok/s  abortos  %abort   custo US$");
for (const [nome, v] of Object.entries(por).sort((a, b) => b[1].turnos - a[1].turnos)) {
  if (v.turnos < 5) continue;
  console.log(
    nome.padEnd(32) +
      String(v.turnos).padStart(6) +
      (v.seg / 3600).toFixed(1).padStart(7) +
      (v.seg > 0 ? v.out / v.seg : 0).toFixed(1).padStart(7) +
      String(v.abortos).padStart(9) +
      ((100 * v.abortos) / v.turnos).toFixed(1).padStart(8) +
      v.custo.toFixed(2).padStart(12),
  );
}
