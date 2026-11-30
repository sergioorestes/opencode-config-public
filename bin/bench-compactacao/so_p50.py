"""Roda SO o payload p50 do bench de compactacao, com rotulo por rodada.

POR QUE EXISTE: o `bench.py` faz p50 E p90 em sequencia, e o p90 e caro --
40 min e um estouro de timeout na medicao de 2026-09-09, com a taxa caindo de
27,8 para 11,4 tok/s conforme o KV cresce. Nas rodadas daquele dia eu sempre
matava o processo depois do p50; ao deixar um loop chamar o bench inteiro, uma
estimativa de 15 min virou 100 e a medicao teve de ser refeita.

Use este quando a pergunta for sobre QUALIDADE do resumo (secoes, merge,
repetibilidade), que o p50 ja responde. Use o `bench.py` inteiro so quando a
pergunta for sobre o comportamento em entrada grande.

  BENCH_BASE=http://127.0.0.1:8010/v1/chat/completions \\
    python3 so_p50.py <dir-dos-payloads> <modelo> <timeout_s> <rotulo>

O <rotulo> nomeia a saida (`saida_p50_<rotulo>.md`), para varias rodadas nao se
sobrescreverem -- que e o minimo para falar de repetibilidade em vez de n=1.
"""

import sys, json
from pathlib import Path
sys.path.insert(0, str(Path.home()/".config/opencode/bin/bench-compactacao"))
from bench import SISTEMA, monta_usuario, pedir, SECOES
from difflib import SequenceMatcher

d = Path(sys.argv[1]); modelo = sys.argv[2]; timeout = int(sys.argv[3]); rot = sys.argv[4]
pl = json.loads((d/"payload_p50.json").read_text(encoding="utf-8"))
seg, dados = pedir(modelo, SISTEMA, monta_usuario(pl), timeout)
msg = dados["choices"][0]["message"].get("content") or ""
uso = dados.get("usage") or {}
falta = [p[0] for p in SECOES if not any(v in msg for v in p)]
ratio = SequenceMatcher(None, pl["resumo_anterior"], msg).ratio()
print(f"[{rot}] tempo={seg:.1f}s completion={uso.get('completion_tokens')} chars={len(msg)} "
      f"secoes_faltando={falta or 'NENHUMA'} sim_anterior={ratio:.3f}", flush=True)
(d/f"saida_p50_{rot}.md").write_text(msg, encoding="utf-8")
