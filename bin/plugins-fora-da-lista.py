#!/usr/bin/env python3
"""Lista os arquivos de plugin/ e plugins/ que o OpenCode carrega sem estarem declarados nem na lista
de carga automática intencional. Um por linha, caminho relativo ao repo; nada impresso = tudo certo.

É a regra (4e) do `bin/conferir-config.sh`, tirada de lá em 2026-10-01 para ter UMA fonte com dois
leitores: o pre-commit, que reprova, e o `bin/avisa-plugin-quebrado.sh`, de hora em hora, que grava a
marca impressa pelo `bin/opencode` na subida de toda sessão. O motivo do segundo leitor é o
`plugins/cbm-augment.ts`: o `codebase-memory-mcp install`/`update` o REGRAVA, e o OpenCode o carrega na
sessão seguinte. Só o commit percebia, e até lá o 27B recebia a ordem de usar seis tools que não tem.

QUAIS ARQUIVOS CARREGAM, medido com sondas no-op e `opencode debug config` em 2026-09-17: o nível de
cima de `plugin/` e de `plugins/`, `.ts` e `.js`. Subpasta não carrega. `.mjs`, `.cjs` e `.tsx` não
foram medidos: se aparecer um no nível de cima, sonde antes de confiar nesta lista.

Uso: python3 bin/plugins-fora-da-lista.py [REPO]
"""
import json
import re
import sys
from pathlib import Path

# Carga automática INTENCIONAL. No OpenCode v2, caminhos configurados precisam apontar para
# diretórios de pacote; os arquivos soltos desta pasta são carregados pela descoberta nativa.
# A lista explícita preserva a diferença entre plugin ativo e arquivo esquecido por acidente.
# Fora desde 2026-10-01: `plugin/guarda-sem-producao.ts` e `plugins/cbm-augment.ts` (em
# `plugin-desligado/`).
SO_PELA_PASTA = {
    "plugin/guarda-ciclo.ts": "impede ciclos de compactação sem progresso",
    "plugin/guarda-erro-persistente.ts": "corta o auto-continue quando o mesmo erro volta ciclo após ciclo",
    "plugin/guarda-laco-tool.ts": "guarda anti-laço; os limiares AVISA/TRAVA são conferidos no conferir-config",
    "plugin/guarda-recontexto.ts": "protege a recontextualização depois da compactação",
    "plugin/idioma-pt-br.ts": "regra de PT-BR no fim do system de todo turno",
    "plugin/lista-estagnada.ts": "lembra o modelo de reescrever a lista parada; medido por medir-lista-aberta.py",
    "plugin/llama-launcher.ts": "sobe o 27B sob demanda; documentado em lib/aviso.ts",
}


def declarados(repo: Path) -> set[str]:
    # Do `opencode.jsonc` CRU, não da config resolvida: a resolvida já inclui os plugins que vieram
    # da pasta (como `file:///…/plugin/x.ts`) e por isso não distingue declarado de automático.
    texto = (repo / "opencode.jsonc").read_text(encoding="utf-8")
    cfg = json.loads("\n".join(l for l in texto.splitlines() if not re.match(r"^\s*//", l)))
    return {e[2:] for e in cfg.get("plugins", cfg.get("plugin", []))
            if isinstance(e, str) and e.startswith(("./plugin/", "./plugins/"))}


def fora_da_lista(repo: Path) -> list[str]:
    ok = declarados(repo) | set(SO_PELA_PASTA)
    achados = []
    for pasta in ("plugin", "plugins"):
        for f in sorted((repo / pasta).glob("*")):
            rel = f"{pasta}/{f.name}"
            if f.is_file() and f.suffix in (".ts", ".js") and rel not in ok:
                achados.append(rel)
    return achados


if __name__ == "__main__":
    repo = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
    for rel in fora_da_lista(repo):
        print(rel)
