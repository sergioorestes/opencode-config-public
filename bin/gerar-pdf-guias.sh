#!/usr/bin/env bash
# gerar-pdf-guias.sh — Gera os PDFs dos guias de `docs/guias-configuracao-local/` em
# `~/Downloads/files/opencode/pdf/`, e atualiza a cópia markdown em `.../md/`.
#
# POR QUE ESTE SCRIPT EXISTE — 2026-09-27. Os PDFs de 25 e 26/09 foram gerados por um
# pipeline que NÃO ficou registrado em nenhum lugar: os metadados dizem
# `Creator: HeadlessChrome/154` e `Producer: Skia/PDF`, mas não há script, CSS nem linha de
# histórico no disco, e o layout (16 e 15 páginas) não sai do pandoc default — provavelmente
# veio de uma extensão de editor. Resultado prático: a primeira vez que alguém precisou
# REGERAR o PDF depois de mexer no markdown não tinha como reproduzir o original. O pipeline
# agora é este arquivo, com o CSS embutido, e a paginação passa a ser reprodutível.
#
# Requer `pandoc` e `google-chrome` (os dois presentes nesta máquina). O Chrome é usado em
# `--headless=new --print-to-pdf`, que é o único motor de impressão disponível aqui: não há
# weasyprint nem wkhtmltopdf instalados. O `--print-to-pdf-no-header` não tem mais efeito no
# Chrome atual (as páginas saíam com data e o caminho do HTML temporário); quem tira cabeçalho
# e rodapé hoje é o `--no-pdf-header-footer`. Os dois ficam, para valer em Chrome antigo e novo.
#
# Uso: bash bin/gerar-pdf-guias.sh [nome-do-guia-sem-extensao ...]
#      sem argumento, gera os dois guias.

set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
ORIGEM="$RAIZ/docs/guias-configuracao-local"
DESTINO="$HOME/Downloads/files/opencode"
TRABALHO="$(mktemp -d /tmp/gerar-pdf-guias-XXXX)"
trap 'rm -rf "$TRABALHO"' EXIT

GUIAS=("$@")
if [ "${#GUIAS[@]}" -eq 0 ]; then
  GUIAS=(guia-plugins-opencode-local guia-opencode-llamacpp-ollama-local)
fi

# CSS de impressão. Objetivos, em ordem: bloco de código não vazar da página (os guias têm
# linhas longas de log e de JSON), tabela legível, e cabeçalho não ficar órfão no fim da folha.
cat > "$TRABALHO/impressao.css" <<'CSS'
@page { size: A4; margin: 1.6cm 1.4cm; }
html { font-size: 10.5pt; }
body {
  font-family: "DejaVu Sans", "Noto Sans", system-ui, sans-serif;
  line-height: 1.45;
  max-width: none;
  margin: 0;
  color: #111;
}
h1 {
  font-size: 1.7rem;
  break-inside: avoid;
  page-break-inside: avoid;
}
h2 { font-size: 1.3rem; border-bottom: 1px solid #ccc; padding-bottom: 0.15rem; }
h3 { font-size: 1.1rem; }
h2, h3, h4 { break-after: avoid; page-break-after: avoid; }
pre, table, blockquote { break-inside: avoid; page-break-inside: avoid; }
pre {
  background: #f5f5f5;
  border: 1px solid #ddd;
  border-radius: 3px;
  padding: 0.5rem 0.6rem;
  font-size: 8.5pt;
  white-space: pre-wrap;
  word-break: break-word;
}
code { font-family: "DejaVu Sans Mono", "Noto Sans Mono", monospace; font-size: 8.8pt; }
:not(pre) > code { background: #f0f0f0; padding: 0 0.2em; border-radius: 2px; }
table { border-collapse: collapse; width: 100%; font-size: 9pt; }
th, td { border: 1px solid #ccc; padding: 0.25rem 0.4rem; text-align: left; vertical-align: top; }
th { background: #eee; }
blockquote { border-left: 3px solid #bbb; margin-left: 0; padding-left: 0.8rem; color: #333; }
a { color: #0b57d0; text-decoration: none; }
img { max-width: 100%; height: auto; break-inside: avoid; }
CSS

mkdir -p "$DESTINO/md" "$DESTINO/pdf"

for guia in "${GUIAS[@]}"; do
  md="$ORIGEM/$guia.md"
  [ -f "$md" ] || { echo "guia inexistente: $md" >&2; exit 1; }

  # O título do PDF é o H1 do documento — é assim que os PDFs anteriores estavam, e sem isto
  # o pandoc cai no nome do arquivo e avisa. `pagetitle`, não `title`: o `title` desenha um bloco
  # de título no corpo, e o H1 do guia aparecia duas vezes na primeira página.
  titulo="$(sed -n 's/^# //p' "$md" | head -1)"

  # PDF sem front-matter YAML (título duplicado) e com <details> abertos (Chrome imprime fechado)
  awk 'NR==1 && /^---$/ {fm=1; next} fm && /^---$/ {fm=0; next} !fm' "$md" \
    | sed 's/<details>/<details open>/' > "$TRABALHO/$guia.src.md"

  pandoc "$TRABALHO/$guia.src.md" -f markdown -s --embed-resources --resource-path="$ORIGEM" \
    --metadata pagetitle="$titulo" \
    --css "$TRABALHO/impressao.css" \
    -o "$TRABALHO/$guia.html"

  google-chrome --headless=new --disable-gpu --no-sandbox \
    --virtual-time-budget=20000 \
    --print-to-pdf-no-header --no-pdf-header-footer \
    --print-to-pdf="$TRABALHO/$guia.pdf" \
    "file://$TRABALHO/$guia.html" >/dev/null 2>&1

  cp "$md" "$DESTINO/md/$guia.md"
  [ -d "$ORIGEM/$guia" ] && cp -r "$ORIGEM/$guia" "$DESTINO/md/"
  cp "$TRABALHO/$guia.pdf" "$DESTINO/pdf/$guia.pdf"

  paginas="$(pdfinfo "$DESTINO/pdf/$guia.pdf" 2>/dev/null | sed -n 's/^Pages: *//p')"
  echo "$guia: $(stat -c %s "$DESTINO/pdf/$guia.pdf") bytes, ${paginas:-?} páginas"
done
