#!/usr/bin/env python3
"""Imprime o `tokenizer.chat_template` de um arquivo GGUF.

Existe para o perfil `compactor` do `llama-launcher.sh`, que serve o Qwen3.5 9B com um
template PRÓPRIO (`~/.config/opencode/qwen35-compactor.jinja`) derivado do template que vem
dentro do GGUF. Sem isto não há como conferir se o arquivo derivado continua fiel à fonte
depois de um re-pull do tag — e a única diferença autorizada é a linha 85.

Lê só o cabeçalho de metadados: nenhum tensor é carregado, então roda em milissegundos
mesmo num GGUF de 6,6 GB. Não usa `gguf-py` de propósito — aquele pacote exige numpy, que
não está instalado no Python do sistema desta máquina.

Uso:
    python3 extrair-chat-template.py ~/.ollama/imports/Qwen3.5-9B-IQ4_XS.gguf > /tmp/t.jinja
"""
import struct
import sys

TIPOS_ESCALARES = {
    0: ("<B", 1), 1: ("<b", 1), 2: ("<H", 2), 3: ("<h", 2),
    4: ("<I", 4), 5: ("<i", 4), 6: ("<f", 4), 7: ("<?", 1),
    10: ("<Q", 8), 11: ("<q", 8), 12: ("<d", 8),
}
TIPO_STRING = 8
TIPO_ARRAY = 9


def main(caminho):
    with open(caminho, "rb") as f:
        if f.read(4) != b"GGUF":
            raise SystemExit(f"{caminho}: não é um arquivo GGUF")

        def escalar(fmt, tamanho):
            return struct.unpack(fmt, f.read(tamanho))[0]

        def texto():
            return f.read(escalar("<Q", 8)).decode("utf-8", "replace")

        def valor(tipo):
            if tipo == TIPO_STRING:
                return texto()
            if tipo == TIPO_ARRAY:
                tipo_item = escalar("<I", 4)
                return [valor(tipo_item) for _ in range(escalar("<Q", 8))]
            return escalar(*TIPOS_ESCALARES[tipo])

        escalar("<I", 4)                      # versão
        escalar("<Q", 8)                      # contagem de tensores
        for _ in range(escalar("<Q", 8)):     # pares chave/valor
            chave = texto()
            conteudo = valor(escalar("<I", 4))
            if chave == "tokenizer.chat_template":
                print(conteudo)
                return
    raise SystemExit(f"{caminho}: sem `tokenizer.chat_template` nos metadados")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("uso: extrair-chat-template.py <arquivo.gguf>")
    main(sys.argv[1])
