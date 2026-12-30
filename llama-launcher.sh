#!/usr/bin/env bash
# llama-launcher — On-demand launcher for llama-server.
#
# ESTE ARQUIVO É O ORIGINAL (2026-08-26). `/opt/llama.cpp/llama-launcher.sh` é um symlink
# para cá, e o `ExecStart` da unit aponta para o caminho do symlink. EDITE SEMPRE ESTA
# CÓPIA e commite — editar por outro caminho é editar este arquivo do mesmo jeito, mas
# quem lê o `/opt` não descobre que existe histórico.
#
# POR QUE MUDOU DE ENDEREÇO: até 25/08 ele vivia só em /opt, fora de git e sem backup,
# enquanto o cabeçalho abaixo acumulava meses de medição que não existem em nenhum outro
# lugar. Em UM dia três sessões o editaram, e duas dessas edições se sobrepuseram. Mesmo
# remédio já aplicado ao wrapper `opencode` pelo mesmo motivo — e naquele caso o arquivo
# tinha sumido duas vezes em dez dias sem causa identificada.
#
# COMO RESTAURAR o symlink se ele sumir (o git tem o conteúdo; isto é uma linha):
#   ln -sfn ~/.config/opencode/llama-launcher.sh /opt/llama.cpp/llama-launcher.sh
#
# EFEITO COLATERAL DA TROCA, para não assustar: no primeiro `/health` depois de criar o
# symlink o campo `args_stale` vem `true`. Não é args velho — é o mtime que o `stat -L`
# passou a enxergar (o do arquivo real, não o da cópia que estava em /opt). Um restart do
# daemon zera. Se vier `true` sem ninguém ter editado nada, é este caso.
# Control port  : 8011
# ud4xl         : port 8009  (Qwen3.8-27B UD-Q4_K_XL – GPU partial offload)
#
# Routes:
#   GET  /health              → launcher + model status
#   POST /start/ud4xl         → start UD-Q4_K_XL on :8009
#   POST /stop/ud4xl          → stop  UD-Q4_K_XL
#   GET  /health/ud4xl        → UD-Q4_K_XL server liveness
#
# O ENDPOINT `qwen-coder` (:8010) FOI REMOVIDO em 2026-08-04. Ele servia um
# Qwen2.5-Coder 14B Q4_K_M lido DIRETO de um blob do Ollama
# (sha256-ac9bc7a6…), e estava QUEBRADO desde 2026-07-19 — o log
# llama-server-qwen-coder.log registra "failed to load model" nessa data.
# Causa: o 14B saiu do Ollama (só restou o qwen2.5-coder:1.5b, usado pelo
# autocomplete do Continue) e o blob foi coletado, mas o caminho aqui continuou
# apontando para o hash antigo.
#
# LIÇÃO, se algum dia voltar a servir modelo do Ollama por aqui: NÃO aponte
# --model para um caminho de blob. O hash muda a cada re-pull do tag e nada
# avisa; o servidor só falha na próxima vez que alguém tentar subi-lo. Importe o
# GGUF para ~/.ollama/imports/ com nome estável, como faz o ud4xl.
#
# VRAM budget (RTX 3070 Ti Laptop, 7842 MiB):
#   ATENÇÃO — O BASELINE GRÁFICO NÃO É ~620 MiB NA VIDA REAL, e foi isso que quebrou o perfil
#   de 2026-08-18 (ngl 14 / ub 3072, pico 7454 MiB). Com Xorg + gnome-shell + VS Code + Firefox
#   abertos o baseline medido é 1129–1159 MiB — 500 MiB acima do que aquele perfil supôs —, e a
#   carga morre em `cudaMalloc failed: out of memory` alocando os 780 MiB do contexto de
#   rascunho do MTP (`common_speculative_init_result: failed to create MTP context`). O erro
#   aparece como falha de CARGA DO MODELO, o que manda investigar o lado errado; o sintoma real
#   é margem de VRAM. Perfil que só sobe com a área de trabalho vazia não serve para um agente
#   que é chamado durante o trabalho.
#
#   RE-MEDIDO EM 2026-08-18 COM O DESKTOP ABERTO (baseline 1159 MiB), prompt fixo de 11.722
#   tokens de fontes .cs do ProjetoB + 41 tokens de resposta, temp 0 / top-k 1, MTP ligado nos três:
#     ngl 12 / ub 2048  (a de 18/08, NÃO a de hoje — ver "NGL 16 + UB 512" lá embaixo,
#                        que é o único lugar onde a escolha vigente está marcada)
#                                268 tok/s prefill | 3,59 tok/s ger. | pico 6848 MiB
#     ngl 13 / ub 2048           262               | 3,37            | pico 7120 MiB
#     ngl 12 / ub 1024           210               | 3,60            | pico 6193 MiB
#   Subir de 12 para 13 camadas NÃO paga: fica dentro do ruído (ou pior) e come 272 MiB da
#   margem. Cair para ub 1024 devolve 655 MiB e custa 22% do prefill — que é o eixo que domina
#   uma requisição agêntica (~21k de prompt para ~300 de resposta). ngl 12 / ub 2048 deixa
#   ~1340 MiB livres sobre o baseline com desktop, o que absorve mais uma janela aberta sem
#   deixar de carregar.
#   Os números NÃO são comparáveis com os 312/5,56 tok/s da tabela anterior: prompt diferente
#   (11.722 contra 12.383 tokens), resposta de 41 contra 96 tokens — e a aceitação do MTP cai
#   quanto mais NOVO é o texto gerado. Compare cada tabela consigo mesma.
#
#   UD-Q4_K_XL model (12/65 layers on GPU) + recurrent + compute — 6848 MiB de PICO medido
#   (nvidia-smi, total da GPU INCLUINDO o desktop) na config de 2026-08-18, ub 2048.
#   Sobra ~740 MiB: NADA do Ollama cabe junto, nem o qwen2.5-coder:1.5b do autocomplete
#   (~1250 MiB). Era ~2100 MiB livres na config anterior (ngl 12 / ub 2048, 5724 MiB). Como o serviço roda com OLLAMA_MAX_LOADED_MODELS=1
#   e o tag de chat sozinho já ocupa ~7,0 GB, na prática os dois NÃO convivem:
#   subir o ud4xl enquanto o OpenCode trabalha despeja o modelo do Ollama.
#
# ── RE-MEDIDO EM 2026-08-18 À NOITE — A MARGEM REAL É 425 MiB, NÃO ~1340 ─────
#   A tabela acima foi tomada às 15h. Às 21h, MESMA máquina e MESMA config
#   (ngl 12 / ub 2048), a conta não fecha igual. Medido com nvidia-smi:
#     desktop só (Xorg 730 MiB + gnome-shell + Firefox + VS Code com as extensões
#       ms-dotnettools carregadas), nenhum modelo .............. 1219–1309 MiB
#     ud4xl no ar, servindo um prefill de 8.916 tokens ......... 7418 MiB usados,
#                                                                425 MiB LIVRES
#   Não são os "~1340 MiB livres" que a nota acima promete: são 425. Metade da
#   diferença é o baseline gráfico, que já não é 1129–1159 MiB (o VS Code com o
#   ms-dotnettools ligado é o que engorda). A outra metade é o parágrafo seguinte.
#
#   O OLLAMA CONVIVE, SIM — e isto REFUTA o "NADA do Ollama cabe junto" logo acima.
#   O `ollama_unload` daqui só roda no START do ud4xl. Nada impede o OpenCode de
#   acordar o `small_model` (`ollama/qwen2.5-coder-1.5b`, que ele usa para título e
#   resumo de sessão) DEPOIS, no meio da sessão — foi o que aconteceu às 20:40:36,
#   com o ud4xl já carregado. E o Ollama não "não cabe": ele DEGRADA. `ollama ps`:
#     qwen2.5-coder:1.5b   1.1 GB   93%/7% CPU/GPU   ctx 4096
#   7% na GPU = ~256 MiB residentes, não os ~1250 MiB que a nota acima estima —
#   aquele número é o modelo INTEIRO na GPU, cenário que não ocorre com o ud4xl no ar.
#   Com OLLAMA_KEEP_ALIVE=60m ele FICA lá pela hora seguinte, comendo 256 dos 425 MiB
#   que sobram.
#
#   RESOLVIDO NO MESMO DIA, do lado do OpenCode: o `small_model` passou do tag PURO
#   `qwen2.5-coder:1.5b` para o DERIVADO `qwen25-coder-15b-cpu`, que é o mesmo modelo
#   com `PARAMETER num_gpu 0` (`~/.config/opencode/Modelfile.qwen25-coder-15b-cpu`).
#   Conferido de ponta a ponta com o ud4xl carregado e uma sessão nova do OpenCode:
#     ollama ps ............... qwen25-coder-15b-cpu   1.1 GB   100% CPU   ctx 4096
#     nvidia-smi compute-apps .. só /opt/llama.cpp/llama-server, 5670 MiB
#   Isto mata as DUAS formas de o 1.5b morder esta GPU: os 1250 MiB da corrida (Ollama
#   ganhando a GPU vazia enquanto o llama-server ainda aloca) e os 256 MiB do regime
#   degradado (ud4xl já carregado). O `ollama_unload` daqui continua necessário para o
#   tag de CHAT de 23 GB, que é outro problema.
#
#   E MESMO ASSIM A MARGEM É MAGRA, porque quem cresceu foi o desktop: com o VS Code e
#   as extensões .NET abertas o baseline chegou a 1960 MiB, e a folga com o ud4xl no ar
#   ficou em 251–327 MiB — sem NADA do Ollama na GPU.
#   ESTE PARÁGRAFO DIZIA que subir `--ctx-size` para 65536 NÃO cabia aqui. REFUTADO por
#   medição em 2026-08-25 (seção logo acima do `ud4xl_args()`): a janela de 64k cabe — o
#   perfil que roda hoje, `ngl 16 / ub 512 / ctx 65536`, pica 6458 MiB. O que a janela maior
#   custa é micro-lote: com ctx 64k e ngl 16 o teto de `-ub` é 512, e ub 2048 só caberia
#   descendo para ngl 12 — troca que a bateria mediu e REJEITOU (lá embaixo).
#   ►► "O PERFIL QUE RODA HOJE" DESTA LINHA NUNCA RODOU — corrigido em 2026-09-03. O
#      `ud4xl_args()` passava `ngl 99 / -ot / ub 1024 / ctx 49152`, não `ngl 16 / ub 512 /
#      ctx 65536`. O ctx e o ub só passaram a bater hoje, e por mudança deliberada (seção
#      abaixo); o `ngl 16` continua não sendo verdade — o perfil real é `-ngl 99` com o
#      `-ot` mandando a maioria dos blocos para a CPU. É o mesmo desencontro que as linhas
#      445-449 já registram, e ele reapareceu porque a linha descreve o perfil em prosa em
#      vez de mandar ler o `/proc/<pid>/cmdline`. ◄◄
#
# ── A JANELA DE 64k ENTROU, E O ub 1024 CABIA JUNTO — 2026-09-03 ─────────────
# MOTIVO DA MUDANÇA, não foi otimização: três sessões do opencode morreram no mesmo dia por
# orçamento de contexto. Às 15:04 e 17:38 o llamacpp recusou requests de 50.739 e 49.240
# tokens contra os 49.152 de então; às 18:13 a sessão encostou no `limit.input` de 38.912,
# disparou a compactação e morreu no rate limit da Anthropic (o `small_model` é o Haiku da
# nuvem). `--ctx-size` foi para 65536, e o `limit` do modelo no `opencode.jsonc` junto —
# os dois lados têm de subir, senão o cliente manda request acima do que o servidor aceita.
#
# PRIMEIRA MEDIÇÃO — ctx 65536 com `ngl 99 / -ot / ub 1024`, sem tocar no micro-lote:
#   carrega. `n_ctx_slot = 65536`, `creating MTP draft context` sem falha, nenhum cudaMalloc,
#   draft acceptance 1.00 na primeira inferência. Isto REFUTA, PARA ESTE PERFIL, o "com ctx
#   64k o teto de `-ub` é 512" do parágrafo acima: aquilo valia para `ngl 16`, e com o `-ot`
#   de hoje a conta é outra. O custo apareceu na margem, não na carga:
#     pico 7492 MiB ocioso / 7623 MiB SOB CARGA (prefill real) — 351 e 569 MiB de folga.
#
# SEGUNDA MEDIÇÃO — `ub 1024 -> 512`, prompt FIXO de 12.056 tokens, temp 0, 32 de saída,
# mesmo processo dos dois lados (o prompt é o PLANO_DADOS_MERCADO.md do
# um repo de trabalho, que é o tamanho de um turno agêntico real desta casa):
#                         ub 1024              ub 512            delta
#   prefill        236,91 tok/s (50,9s)  158,66 tok/s (76,0s)    -33%
#   geração             4,63 tok/s           4,43 tok/s          -4% (ruído)
#   VRAM sob carga       7623 MiB             7319 MiB          -304 MiB
#   VRAM ociosa (livre)   351 MiB              526 MiB          +175 MiB
#
# LEIA O TRADE ANTES DE MANTER: os 304 MiB são reais e NÃO compram o desktop pesado. Abrir
# VS Code com as extensões .NET pede ~1 GB a mais do que isto devolve — para esse cenário a
# alavanca é a janela, não o micro-lote. O que se paga são 25 s a cada prefill cheio de 12k,
# no eixo que domina requisição agêntica (~21k de prompt para ~300 de resposta). Voltar é
# trocar 512 por 1024 no `ud4xl_args()` e repetir a sequência de restart da seção de 25/08.
# ─────────────────────────────────────────────────────────────────────────────

set -uo pipefail

# ── Paths ─────────────────────────────────────────────────────────────────────
LLAMA_BIN="/opt/llama.cpp/llama-server"
LOG_DIR="$HOME/.local/share/llama-launcher"

# LoRA opencode-adapted@um commit anterior fundida no BF16 — guia 10.4.1
UD4XL_MODEL="$HOME/.ollama/imports/Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf"

UD4XL_LOG="$LOG_DIR/llama-server-ud4xl.log"
UD4XL_PID="$LOG_DIR/llama-server-ud4xl.pid"

# ── PERFIL `compactor`: o 9b em CPU, para o slot de compactação — 2026-09-09 ─
# binário do /opt desde 2026-11-18 (b12512 abre o qwen35; Ollama saiu) — guia seção 5.3
COMPACTOR_BIN="$LLAMA_BIN"
# GGUF BAIXADO DIRETO, NÃO MAIS O BLOB DO OLLAMA — 2026-09-22. O posto servia o
# `qwen3.5:9b` do Ollama (Q4_K_M, 6.288 MiB) por um symlink que o
# `bin/preparar-compactor.sh` refazia a cada re-pull. Agora o arquivo é o
# `Qwen3.5-9B-IQ4_XS.gguf` do repositório `unsloth/Qwen3.5-9B-GGUF`, 4.929 MiB — 1.359 MiB
# a MENOS de peso residente, e geração em CPU é limitada por leitura de peso por token.
# O Unsloth é o mesmo fornecedor do 27B desta máquina (`Qwen3.8-27B-UD-Q4_K_XL`), e o
# Ollama não publica IQ4_XS para este modelo (os tags são `q4_*`, `q8_0`, `bf16`, `mlx`,
# `mxfp8`, `nvfp4`), então baixar do Hugging Face era o único caminho.
#
# ►► DE VOLTA AO Q4_K_M EM 2026-09-24 — o IQ4_XS perdeu a bancada que não tinha tido. O
#    arquivo agora é o `Qwen3.5-9B-Q4_K_M.gguf` do MESMO repositório Unsloth (5.417 MiB).
#    A/B na :8012 com os args deste perfil (10/20, -b/-ub 2048, -fa on), prompt fixo de
#    8.873 tokens, ordem A B B A, 27B ocioso:
#
#                   prefill            decode
#      IQ4_XS ..... 23,5 / 24,5 t/s    5,63 / 6,46 t/s
#      Q4_K_M ..... 37,9 / 38,5 t/s    5,71 / 5,31 t/s     -> prefill +59%, decode empata
#
#    O log de produção dizia o mesmo antes da bancada: com 10/20, o Q4_K_M prefillava a
#    36-44 t/s (17 a 21/09) e o IQ4_XS a ~20-22 t/s (22 e 23/09), com o 27B ocioso. A
#    leitura provável (não conferida no fonte do ggml): o backend de CPU reempacota Q4_K
#    para os kernels AVX2 e não o IQ4_XS, e 1,3 GB a menos de peso não paga isso. A
#    compactação de 23/09 20:28 (21.733 -> 920 tokens) levou 21,6 min; no Q4_K_M a
#    estimativa é ~14,5. O Q4_K_M da bancada foi REQUANTIZADO do IQ4_XS e só serve para
#    velocidade — o de produção é o oficial.
#    CONFIRMADO NO OFICIAL, 2026-09-24. Produção, três compactações reais: prefill 31,1 /
#    36,1 / 33,8 t/s (27.627, 10.648 e 19.226 tokens; a de 19.226 levou 13,2 min). Bancada
#    de QUALIDADE com o payload p50 real (`so_p50.py`, 23.212 tokens, A B B A na :8012, 27B
#    ocupado ao lado — por isso o IQ4_XS ficou abaixo dos 23,5 de cima):
#
#                   prefill        decode       tempo     seções   sim. c/ anterior
#      IQ4_XS ..... 19,6 / 23,0    3,00 / 2,59  26 / 24 min  todas  0,441 / 0,474
#      Q4_K_M ..... 31,2 / 33,8    4,59 / 4,58  16 / 15 min  todas  0,596 / 0,575
#
#    Nas seções os dois empatam. A similaridade com o resumo anterior é maior no Q4_K_M,
#    mas linhas copiadas LITERALMENTE do anterior empatam (13 e 13 contra 10 e 18), então
#    não é o modelo repetindo o resumo velho. Com n=2 por lado, não há diferença de
#    qualidade que as métricas da bancada enxerguem. Saídas em
#    `~/.cache/bench-compactor-20260923/payloads/saida_p50_*.md`.
#    O ALIAS virou `qwen35-9b-q4km` em 2026-09-24, nos quatro lugares que têm de bater: o
#    `--alias` abaixo, `provider.compactor.models` no `opencode.jsonc`, os dois literais de
#    compactação do `bin/opencode` e o `MODELO_COMP` do `plugin/llama-launcher.ts`. Sessão
#    lançada ANTES disso carrega `compactor/qwen35-9b-iq4xs` no `OPENCODE_CONFIG_CONTENT`;
#    no dia da troca nenhuma sessão aberta compactava no 9B. As linhas antigas do
#    `opencode.db` ficam com o alias antigo. ◄◄
#
# MONTAGEM DO ZERO, em ordem:
#   1. curl -sSL -C - -o ~/.ollama/imports/Qwen3.5-9B-Q4_K_M.gguf \
#        https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-Q4_K_M.gguf
#   2. systemctl --user restart llama-launcher   # o daemon lê o script no boot; sem isto
#                                                # o perfil novo não existe (`args_stale`)
#   3. curl -X POST localhost:8011/start/compactor
#   4. curl -s localhost:8011/health             # confere `compactor_running: true`
# O passo do `preparar-compactor.sh` SAIU da sequência: sem blob do Ollama no caminho, não
# há hash mudando de lugar para um symlink absorver.
COMPACTOR_MODEL="$HOME/.ollama/imports/Qwen3.5-9B-Q4_K_M.gguf"
# TEMPLATE PRÓPRIO, e ele é cópia FIEL do template do GGUF com UMA linha trocada — a 85,
# que era `raise_exception('System message must be at the beginning.')` e agora emite o bloco
# `<|im_start|>system` no lugar em que a mensagem aparece. Substituiu o `--chat-template
# chatml` em 2026-09-12; o bloco de flags mais abaixo conta por quê e o que foi medido.
# Para REFAZER depois de um re-pull do tag (o template mora no GGUF, não no blob do symlink):
#   python3 ~/.config/opencode/bin/extrair-chat-template.py "$COMPACTOR_MODEL" > /tmp/t.jinja
#   diff /tmp/t.jinja ~/.config/opencode/qwen35-compactor.jinja   # só a linha 85 deve diferir
# Se o arquivo sumir, o `llama-server` NÃO sobe — e o `bin/conferir-config.sh` reprova o
# commit antes disso, com a conferência da linha 85 junto.
COMPACTOR_TEMPLATE="$HOME/.config/opencode/qwen35-compactor.jinja"
# ARMADILHA AO TESTAR À MÃO (2026-09-09): o `reconciliar_pidfile` ADOTA qualquer
# llama-server que esteja na porta do perfil, inclusive um que você tenha subido no shell.
# É deliberado — serve para recuperar processo órfão depois de um restart do launcher —, mas
# significa que um `POST /stop/compactor` MATA o seu servidor manual se ele estiver na 8010.
# Quase aconteceu neste dia, com um bench de tool calling rodando num llama-server manual
# nessa porta. Para experimentar à mão, use OUTRA porta (8012, digamos) ou pare o launcher.
COMPACTOR_LOG="$LOG_DIR/llama-server-compactor.log"
COMPACTOR_PID="$LOG_DIR/llama-server-compactor.pid"
# ── PREFILL NA GPU COM `-ngl 0` — 2026-09-25 ─────────────────────────────────
# O binário do Ollama NÃO carregava CUDA sozinho: todo log do perfil abria com `warning: no
# usable GPU found, --gpu-layers option will be ignored`, porque o `libggml-cuda.so` mora em
# `cuda_v12/` e o servidor só procura backend ao lado do executável. Com
# `GGML_BACKEND_PATH` apontando para ele, o `--list-devices` passa a mostrar a CUDA0 e,
# mantido o `-ngl 0`, os PESOS e o KV continuam em RAM — a GPU só recebe as multiplicações
# de lote grande do prefill (op offload). A geração segue em CPU, como antes.
#
# MEDIDO na :8012, payload p50 real (23.212 tokens), 27B de pé ao lado:
#     -ub     VRAM do 9B   prefill      23k tokens
#     256 ...   346 MiB    192,9 t/s    120 s
#     512 ...   466 MiB    313,3 t/s     74 s
#    1024 ...   496 MiB    549,9 t/s     42 s     <- ESCOLHIDO: +30 MiB sobre o 512, ~2x
#    2048 ...   774 MiB    708,7 t/s     33 s
#   CPU (2048)     0       25-34 t/s    ~14 min   (bancada de 24/09, `ab_q3.log`)
# Rodada completa (`so_p50.py`, 2 réplicas, CUDA1024-a/b): 393 e 401 s de parede contra
# 1.273 e 1.259 s da CPU na véspera; geração 3,01 e 2,81 t/s (CPU: 2,66 e 2,89, empata);
# todas as seções nas duas. Saídas em `~/.cache/bench-compactor-20260923/payloads/`.
#
# QUEDA PARA CPU: sem VRAM livre para o buffer de compute, o `llama-server` morreria no
# `cudaMalloc` e a compactação falharia. Por isso o backend só entra com pelo menos
# `COMPACTOR_CUDA_MIN_FREE_MIB` livres NO START; abaixo disso o perfil sobe exatamente como
# era até 24/09 (CPU, `-ub 2048`).
# ATENÇÃO À VRAM DE PRODUÇÃO: a tabela acima rodou com `-c 32768`; com o `-c 65536` deste
# perfil o processo fica em 752 MiB, não 496 (conferido no `nvidia-smi` em 25/09, prefill de
# produção 524,8 t/s no mesmo p50). Com o `ud4xl` em 6.646 MiB e o desktop na iGPU (Xorg
# 4 MiB), sobram ~420 MiB com os dois de pé — e o pico medido do `ud4xl` (6.848) ainda cabe.
# O piso é 752 + ~250 de folga de alocação transitória.
# desde 2026-11-18: CUDA linkada no /opt; queda para CPU = `--device none`
COMPACTOR_CUDA_MIN_FREE_MIB=${COMPACTOR_CUDA_MIN_FREE_MIB:-1000}

# ── OFFLOAD POR TIPO DE CAMADA, NÃO POR ÍNDICE — 2026-08-27 ───────────────────
# O `-ngl N` offloada as N PRIMEIRAS camadas, por índice. Neste modelo isso pega as
# camadas erradas, e o motivo é a arquitetura: `qwen35` é HÍBRIDO DENSO (não é MoE),
# com `full_attention_interval = 4`. Lido direto do GGUF, dos 65 blocos:
#     48 são SSM      — estado recorrente de tamanho FIXO, não encarecem com o contexto
#     17 são ATENÇÃO  — os ÚNICOS com KV cache, nas posições 3,7,11,...,59,63,64
# O `-ngl 16` mandava para a GPU as camadas 0..15, que intersectam essa lista em QUATRO
# (3, 7, 11, 15). As outras 13 camadas de atenção — e todo o KV delas — ficavam na CPU.
# Não foi escolha: é o efeito colateral de um flag sequencial num modelo cujas camadas
# caras estão espaçadas de quatro em quatro.
#
# POR QUE IMPORTA, medido em 1.933 turnos reais do log deste servidor:
#     ms/token = 184,3 + 0,00284 × contexto        (custo fixo + custo do contexto)
# A parcela fixa é a leitura dos pesos e põe um teto de 5,43 tok/s. A segunda parcela é
# atenção + estado, mora nessas 17 camadas, e no gatilho de compactação do OpenCode já
# vale ~30% do custo por token. É por isso que a sessão começa em ~5 tok/s e termina em
# ~3,5: não é degradação, é a inclinação.
#
# O `\.` FINAL DE CADA ALTERNATIVA NÃO É ENFEITE: sem ele o `3` casaria `blk.30`, e o
# padrão mandaria para a CPU camadas que deviam ficar na GPU. Conferido camada a camada.
#
# `output.weight` (995 MiB) e `token_embd.weight` (682 MiB) VÃO EXPLÍCITOS PARA A CPU.
# Com `-ngl 16` eles já ficavam lá (o output só sobe quando ngl > n_layer); com o `-ngl 99`
# que este perfil precisa usar para que o `-ot` decida, os dois subiriam sozinhos e somariam
# 1,6 GiB — é OOM na certa nesta placa. Este é o passo que se esquece.
#
# MEDIDO EM 2026-08-27, mesma máquina, mesmo binário (b10469), prompt fixo de fontes .cs de
# um projeto real, 96 tokens com `ignore_eos`, greedy, `cache_prompt: false`, 2 iterações, servidor
# recém-subido nos dois — e em DOIS tamanhos de contexto de propósito, porque um ponto só
# não enxerga a inclinação:
#                            ANTES (ngl 16/ctx 64k)   DEPOIS (-ot/ctx 32k)
#   ctx  5.769  prefill ....... 165,0 tok/s ......... 197,8 tok/s ....... +20%
#   ctx  5.769  geração .......   5,80 tok/s .......    5,62 tok/s .......  -3%
#   ctx 22.325  prefill ....... 167,2 tok/s ......... 203,9 tok/s ....... +22%
#   ctx 22.325  geração .......   3,63 tok/s .......    5,05 tok/s ...... +39%
#   inclinação ................ 6,23 ms/1k ......... 1,21 ms/1k ........ -81%
#   VRAM ...................... 6.926 MiB .......... 6.486 MiB ......... -440 MiB
#
# A LEITURA CERTA DESTA TABELA é a linha da INCLINAÇÃO, não a do pico: o que a mudança faz
# é tirar o custo do contexto da CPU, então o ganho CRESCE com a sessão. Em 5,7k ela custa
# 3% (o custo fixo subiu de 136 para 171 ms/token — as 17 camadas de atenção somam 148 MiB a
# mais de peso que as 16 primeiras, e o `output.weight` foi para a CPU); em 22k ela paga
# +39%; e o gatilho de compactação do OpenCode vive justamente nessa ponta. Prefill melhorou
# junto, de brinde. NÃO compare com as tabelas de agosto: prompt, protocolo e ctx são outros.
#
#
# ── UB 512 → 1024 EM 2026-08-27, DEPOIS DO `-ot` ─────────────────────────────
# O 512 NÃO era escolha de desempenho: era o que cabia com `ngl 16 / ctx 65536` ("apagar o
# 512 não conserta nada: OOM", na seção de 25/08). O `-ot` + `ctx 32768` desfizeram essa
# restrição, e o 512 passou a ser custo puro.
# MEDIDO A/B INTERCALADO (prompt de 22.325 tokens, 2 rodadas alternadas):
#     ub  512 .... prefill 203,8 e 201,6 tok/s | geração 5,25 e 5,00 | 6.490 MiB
#     ub 1024 .... prefill 309,3 e 308,2 tok/s | geração 5,09 e 4,98 | 6.786 MiB
# Prefill +52%, com as réplicas concordando dentro de 0,6%. A geração fica em -1,7%, mas a
# dispersão DENTRO de cada condição (4,9%) é maior que a diferença ENTRE elas: é ruído.
#
# INTERCALAR NÃO É PRECIOSISMO AQUI, e a lição custou uma bateria inteira. Uma escada
# sequencial rodada às 22h deu resultado NÃO-MONOTÔNICO (+4 camadas > +0 > +2), e a causa
# era térmica: em 1h de carga contínua a CPU caiu de 2.427 para 1.436 MHz, com o pacote a
# 85 °C e as ventoinhas ACIMA do máximo nominal. Cada ponto tinha sido medido numa
# temperatura diferente. Nesta bateria o clock ainda variou de 1.900 a 2.857 MHz entre os
# quatro pontos — e é justamente por isso que o prefill (estável) e a geração (ruidosa)
# contam histórias de confiabilidade diferentes: com lote grande o prefill é dominado pela
# GPU, enquanto a geração segue presa ao clock da CPU. QUALQUER medição futura de geração
# nesta máquina precisa ser intercalada, ou não mede nada.
#
# ── MAIS CAMADAS SSM NA GPU: MEDIDO E REJEITADO — 2026-08-27 ─────────────────
# Depois do `-ot`, a pergunta óbvia é gastar a VRAM que sobrou em mais camadas. NÃO PAGA,
# e o motivo é que as duas melhorias DISPUTAM O MESMO ORÇAMENTO: com o desktop cheio
# (1.300 MiB, faixa medida no cabeçalho) cabe `ub 1024` OU `+2 camadas`, nunca os dois —
# `+2 camadas / ub 1024` deixaria ~61 MiB, e `+4 camadas` deixa MARGEM NEGATIVA (-96 MiB),
# apesar de carregar liso com a área de trabalho vazia. É a armadilha de 18/08 outra vez:
# perfil que só sobe com o desktop limpo não serve para um agente chamado durante o trabalho.
#
# DUELO CONTRABALANCEADO A,B,B,A (prompt de 22.325 tokens, 24k):
#     A = +0 camadas, ub 1024 ... prefill 311,5 e 316,8 | geração 5,379 e 5,254
#     B = +2 camadas, ub  512 ... prefill 209,8 e 213,8 | geração 4,882 e 4,846
#   A vence nos DOIS eixos: prefill +48%, geração +9,3%. As réplicas ficam dentro de ~2%
#   em cada condição, contra 9,3% de diferença entre elas — não é ruído.
#
# E a geração de B (4,86) é PIOR que a do próprio `+0 / ub 512` medido no A/B anterior
# (5,12), então as 2 camadas extras não só perdem para o ubatch: elas REGRIDEM sozinhas.
# Duas explicações compatíveis com os dados, nenhuma isolada: cada camada movida quebra a
# contiguidade e acrescenta fronteira CPU↔GPU (cópia por token), e mais trabalho na GPU é
# mais calor no MESMO envelope térmico do laptop — B mediu 85 °C nas duas réplicas, e as
# 46 camadas que sobraram na CPU pagam esse calor em clock. A placa já saiu de 42 para
# 101 W sob carga.
#
# NÃO REABRIR sem mudar o hardware térmico (base refrigerada) ou a VRAM. O eixo que sobra
# é o de SEMPRE: quantização menor.
#
# ── n-max E KV q4_0 RE-MEDIDOS SOB O PERFIL NOVO — 2026-08-28 ────────────────
# As duas decisões foram tomadas quando o KV vivia quase todo na CPU. Com o `-ot` elas
# mudaram de terreno, então foram refeitas. AS DUAS SE CONFIRMARAM — e as hipóteses que
# justificavam refazê-las estavam ERRADAS. Duelos contrabalanceados A,B,B,A, ub 1024,
# prompt de 22.325 tokens, 128 tokens de geração:
#
#   --spec-draft-n-max   2 (ESTA) .. prefill 310,0 | geração 5,534 | acc 0,745 len 2,49
#                        3 ......... prefill 309,5 | geração 5,077 | acc 0,661 len 2,95
#     -8,2% de geração. A hipótese era que, com a verificação mais barata na GPU, rascunho
#     mais longo passaria a pagar. NÃO passou: o custo do rascunho REJEITADO continua
#     dominando, e a aceitação cai de 0,745 para 0,661 — o mesmo mecanismo de 22/08, que
#     portanto não dependia de onde o KV morava.
#
#   ►► ESTA CÉLULA FOI REFUTADA EM 2026-08-30 — o q4_0 GANHA, e é o perfil que roda hoje.
#      Leia a seção "KV q4_0 É O PERFIL — 2026-08-30" logo abaixo antes de usar estes números. ◄◄
#   --cache-type-k/v  q8_0 (era ESTA) prefill 310,6 | geração 5,548 | acc 0,745 | 6.778 MiB
#                     q4_0 ......... prefill 309,2 | geração 5,158 | acc 0,689 | 6.266 MiB
#     -7,0% de geração por 512 MiB de VRAM. O q4_0 continua perdendo, agora com o KV
#     INTEIRO na GPU — ou seja, a rejeição de 22/08 não era efeito de o cache estar na CPU.
#     E a ACEITAÇÃO cai junto (0,745 -> 0,689): isso é degradação NUMÉRICA aparecendo num
#     número de desempenho, porque rascunho e alvo passam a discordar. Um cache mais grosso
#     não é só mais lento aqui, ele muda o que o modelo calcula. Os 512 MiB também não
#     compram nada: a única coisa que eles habilitariam é mais camada na GPU, medida e
#     rejeitada por mérito próprio na seção acima.
#
# LIÇÃO DE MÉTODO: as três hipóteses desta leva ("o chão mudou, re-teste") deram negativo.
# Re-testar continua certo — o custo foi ~40 min e o retorno é saber que o perfil está no
# ótimo local. Mas o placar é 1 acerto (ub 1024) em 4 tentativas.
#
# ── KV q4_0 É O PERFIL, E A JANELA SUBIU PARA 49152 — 2026-08-30 ─────────────
# ISTO REFUTA A CÉLULA `q4_0` DE 28/08 LOGO ACIMA, e refuta na direção contrária: o q4_0
# não custa 7% de geração, ele PAGA de 10 a 23%, e devolve os mesmos 512 MiB. Foram esses
# 512 MiB que compraram a janela de 49152 sem gastar VRAM — o pico ficou ABAIXO do perfil
# antigo. O que mudou de método contra 28/08 está no fim desta seção.
#
# BATERIA 1 — A,B,B,A pareado, servidor recém-subido em cada bloco, `cache_prompt: false`,
# 128 tokens gerados, greedy, VRAM por `--query-compute-apps`. O PROMPT NÃO É SINTÉTICO:
# é a sessão REAL de review de uma PR (`ses_faf9c30c0ffe…`, 29/08 22:58→00:27, 89 min),
# extraída do `opencode.db` e cortada em dois tamanhos.
#     A = ctx 32768 / KV q8_0 (o perfil antigo)   B = ctx 49152 / KV q4_0 (este)
#                       prefill      geração        aceitação   VRAM pico
#   12.226 tok   A ...  321,9   |   4,512    |     0,508    |  6.324 MiB
#                B ...  321,5   |   5,454    |     0,760    |  6.196 MiB   geração +20,9%
#   27.634 tok   A ...  313,9   |   5,472    |     0,768    |  6.336 MiB
#                B ...  313,7   |   5,878    |     0,880    |  6.208 MiB   geração  +7,4%
#   43.797 tok   A ...  HTTP 400 `exceeds the available context size (32768 tokens)`
#                B ...  301,0   |   5,791    |     0,890    |  6.208 MiB
# Quatro réplicas por célula, dispersão DENTRO de cada uma abaixo de 1% no prefill e ~2% na
# geração — contra 7 a 21% ENTRE as células. O prefill é indiferente (-0,2%), como esperado:
# o KV não manda no lote grande.
#
# BATERIA 2 — DESCONFUNDE A PRIMEIRA, e é o que sustenta a conclusão. A bateria 1 mudou
# DUAS coisas de uma vez (ctx e tipo de KV), então ela sozinha não diz qual pagou. Pareada
# A,D,D,A na mesma hora, com `D = ctx 32768 / KV q4_0` — só o tipo de KV muda contra o A:
#                       prefill      geração        aceitação   VRAM pico
#   12.226 tok   A ...  320,4   |   4,398    |     0,516    |  6.312 MiB
#                D ...  320,4   |   5,410    |     0,760    |  5.800 MiB   geração +23,0%
#   27.634 tok   A ...  312,6   |   5,312    |     0,768    |  6.336 MiB
#                D ...  312,8   |   5,834    |     0,880    |  5.824 MiB   geração  +9,8%
# O `D` reproduz o `B` na geração e na aceitação com três casas — logo O GANHO É DO KV, e a
# janela maior é NEUTRA em velocidade. O que a janela custa é VRAM: B - D = ~400 MiB, que é
# o KV dos 16k extras (272 MiB) mais buffer de cômputo. Some tudo e o perfil novo fica
# 128 MiB ABAIXO do antigo com 50% mais janela.
#
# QUALIDADE — NÃO REGREDIU, e isto não é impressão. Mesma bateria de construção de código
# em C# 14 compilada no dotnet 10 (`codeprobe/rodar.py`), contra o `resultado-q4-atual.json`
# gravado no perfil q8_0: COMPILA 8/10 e USA O RECURSO 8/10 nos dois, as mesmas falhas nos
# mesmos lugares (switch_pattern não compila; field_keyword e generico_constraint fogem para
# o dialeto antigo), e NOVE das dez saídas byte-idênticas sob greedy. A única que difere
# (disposable_par) já não compilava antes. Resultado em `resultado-q4kv-ctx49152.json`.
#
# A ACEITAÇÃO SOBE (0,508 -> 0,760 e 0,768 -> 0,880) e é daí que vem a velocidade: o MTP e o
# alvo leem o MESMO cache, e grosseá-lo aproxima os dois. A leitura de 28/08 — "aceitação
# caindo é degradação numérica" — continua válida como sinal; o que ela não previa é o sinal
# subir. E, medida a qualidade por fora, ela não se moveu: aceitação é métrica de CONCORDÂNCIA
# entre rascunho e alvo, não de correção. Não use uma pela outra em nenhuma das direções.
#
# POR QUE 28/08 DEU O CONTRÁRIO — NÃO SEI, e é honesto dizer. O braço q8_0 daquela bateria
# REPRODUZ aqui (acc 0,745 lá contra 0,768 no ponto de 27k; geração 5,548 contra 5,472); o
# braço q4_0 não reproduz em nenhum eixo. Mesma máquina, mesmo binário (b10469, commit
# um commit anterior) e mesmo GGUF, então a diferença está no braço q4_0 daquele dia, não no chão.
# A armadilha que este arquivo já documentou duas vezes — flag que não entra em vigor — é a
# hipótese mais barata e não dá para testá-la em retrospecto. Se for refazer: confira o
# `--cache-type` no `/proc/<pid>/cmdline` ANTES de medir, não no arquivo.
#
# O QUE NÃO FOI MEDIDO AQUI: `-ub`, `-ot` e `-ngl` não foram tocados — a pergunta era outra.
# E a janela de 49152 só vira ganho de VERDADE se o CLIENTE subir o `limit.input`; com o
# `input` em 28.672 o servidor nunca chega perto do teto novo. Simulado sobre os deltas
# REAIS por turno da mesma sessão daquela PR (mediana 1.704 tok/turno, reset pós-compactação
# 8.845): gatilho de hoje -> 25 compactações; com `input` em 40.960 -> 15. A sessão medida
# teve 29, das quais QUATRO com `overflow: true`, ou seja bateram no teto duro de 32.768.
#
# ── n-max RE-MEDIDO SOB O KV q4_0 E REPROVADO DE NOVO — 2026-08-30 ──────────
# A pergunta era legítima e o argumento parecia bom: com o q4_0 a aceitação subiu, e o
# `mean len` do n-max 2 passou a ENCOSTAR no teto do próprio flag (2,90-2,94 de um máximo
# de 3,00 nos turnos reais; 2,49 era o valor sob q8_0). Rascunho quase todo aceito parece
# dizer que quem limita agora é o TETO, não a qualidade do rascunho. Pareado N2,N3,N3,N2 e
# depois N4 com bracket N2 na mesma hora, mesmo prompt da sessão daquela PR:
#                geração 12k        acc     geração 24k        acc     VRAM
#   n-max 2 ...  5,398 (ESTA)      0,760    5,762             0,880   6.184 MiB
#   n-max 3 ...  4,843  -10,3%     0,667    5,518   -4,2%     0,850   6.336 MiB
#   n-max 4 ...  3,728  -30,9%     0,455    5,166  -10,4%     0,748   6.486 MiB
# Monotônico nos três eixos: mais rascunho, menos aceitação, mais VRAM, menos velocidade.
#
# POR QUE O ARGUMENTO DO `mean len` ESTAVA ERRADO, que é o que vale guardar: `mean len` é
# LIMITADO pela aceitação, não o contrário. Ele saturar o teto não diz que há folga acima
# do teto — diz que os rascunhos que o flag PERMITE estão sendo aceitos. Subir o teto não
# aproveita mais dos mesmos rascunhos: gera rascunhos MAIORES, que erram mais cedo (0,760
# -> 0,667 -> 0,455), e cada token rascunhado que o alvo rejeita foi verificado à toa. É o
# mesmo mecanismo de 22/08 e 28/08, que portanto não dependia nem de onde o KV morava nem
# de quão fino ele era. NÃO REABRIR sem um mecanismo novo — três baterias, três regimes de
# cache diferentes, mesma resposta.
#
# PLACAR DE MÉTODO, no espírito da leva de 28/08: das duas hipóteses "o chão mudou,
# re-teste" desta rodada, o KV q4_0 acertou (e virou perfil) e o n-max errou. Re-testar
# continua barato e continua certo; o que não dá é presumir o sinal antes de medir.
#
# ── O GARGALO É TÉRMICO, E NENHUM FLAG DE SOFTWARE O MOVE — 2026-08-28 ───────
# O cabeçalho afirmava, desde agosto, que a geração está no LIMITE DE BANDA DE MEMÓRIA.
# A aritmética não fecha com isso: o modelo alvo faz ~1,3 passes/s lendo ~11 GB de peso
# residente em RAM, ou seja ~15-17 GB/s efetivos, contra ~55-65 GB/s alcançáveis num DDR5
# dual-channel. E se fosse banda, a taxa seria CONSTANTE com o contexto — ela caía 43%.
#
# O QUE MANDA É TEMPERATURA, e isso está medido. Quatro corridas da config A, IDÊNTICAS
# (item3 e item4, mesmo perfil, 128 tokens):
#     5,762 tok/s @ 78 C      5,746 @ 79 C      5,350 @ 85 C      5,305 @ 88 C
#   correlação geração x TEMPERATURA ....... -0,981
#   correlação geração x clock amostrado ... +0,615
#   inclinação: -8,3% de geração a cada 10 C
# O clock instantâneo prevê MAL porque é amostrado ANTES da corrida; a temperatura é o
# proxy do clock SUSTENTADO, que é o que decide.
#
# O PERFIL DE ENERGIA NÃO É A ALAVANCA — testado e descartado. `powerprofilesctl`,
# contrabalanceado, com a temperatura inicial EQUALIZADA em <= 62 C antes de cada ponto:
#     balanced .... 5,870 (61->79 C) e 5,635 (61->85 C)
#     performance . 5,772 (59->89 C) e 5,719 (60->85 C)
#   Diferença: -0,1%. NADA. A máquina já está saturada no `balanced`: subir o perfil só
#   esquenta mais rápido. (`max_perf_pct` exige root aqui e não foi testado, mas a
#   conclusão não depende dele — o teto é dissipação, não política de frequência.)
#
# CONSEQUÊNCIA PRÁTICA: a única alavanca térmica é FÍSICA (base refrigerada, elevar o
# laptop, limpar a exaustão). Vale ~8% por 10 C, o que é da ordem do maior ganho de flag
# que sobrou. E explica por que medição aqui PRECISA ser intercalada: em 1h de carga a CPU
# cai de 2427 para 1436 MHz, e a ordem das corridas vira o efeito medido.
#
# CONFIRMADO DE GRAÇA EM 2026-08-30, por uma bateria que nem estava medindo isto. Os
# quatro blocos do A/B do KV rodaram o MESMO perfil A duas vezes, separadas por 27 min de
# carga contínua, com o MESMO prompt de 12.226 tokens:
#     bloco 1 (CPU 69 C) ... 4,846 e 4,539 tok/s   média 4,693
#     bloco 4 (CPU 78 C) ... 4,367 e 4,296 tok/s   média 4,332
#   observado -7,7% em 9 C. A inclinação desta seção previa -7,5%. Duas baterias
#   independentes, meses e perfis diferentes, mesma reta.
# É a melhor prova de que o número acima não era artefato daquele dia — e a melhor razão
# para a base refrigerada, que continua sendo a única alavanca de 8% ainda não puxada.
#
# ── PENDENTE: O PISO POR TURNO NÃO FOI REMEDIDO DIREITO — 2026-08-28 ─────────
# O que é: prefill de INCREMENTO pequeno tem um custo que quase não depende de quantos
# tokens novos chegam. No perfil ANTIGO, sobre todo o log:
#     9-32 tokens novos ..... 4,9 s   (n=148)
#     33-128 ................ 3,8 s   (n=163)
#     129-512 ............... 4,1 s   (n=1.125)  <- 58% dos turnos caem aqui
# Ou seja um pedágio de ~4 s por ida ao servidor, pago inteiro por CADA tool call: uma
# volta de 9 chamadas gasta ~36 s antes do primeiro token de resposta. Nos turnos curtos,
# que são a maioria, ISSO domina — mais que os tok/s de geração que todo mundo mede.
#
# O QUE FALTA: no perfil NOVO só há n=2 na faixa <=128 (~2,6 s) e n=4 em 129-512 (~3,0 s).
# Sugere queda de ~30%, mas com essa amostra não dá para afirmar. A causa da amostra
# pobre é o método: `opencode run` é SINGLE-SHOT e cada turno anexa resultado de
# ferramenta, então quase não produz incremento minúsculo. Quem produz é sessão
# INTERATIVA longa, com muitas idas e voltas curtas.
#
# COMO FECHAR (não precisa de bancada nova — é leitura do log de uma sessão real):
#   M=$(wc -l < ~/.local/share/llama-launcher/llama-server-ud4xl.log)   # antes de abrir
#   # ... trabalhe uma hora no opencode interativo ...
#   awk -v m=$M 'NR>m' ~/.local/share/llama-launcher/llama-server-ud4xl.log \
#     | grep -a "prompt eval time" \
#     | sed "s/.*= *\([0-9.]*\) ms \/ *\([0-9]*\) tokens.*/\2 \1/" \
#     | awk "{t=\$1; b=(t<=32?\"<=32\":t<=128?\"33-128\":t<=512?\"129-512\":\">512\"); \
#            s[b]+=\$2; n[b]++} END{for(k in s) printf \"%-8s n=%-4d ms=%.0f\\n\",k,n[k],s[k]/n[k]}"
#
# ARMADILHA, descoberta ao TESTAR o comando acima: a marca `M` tem de cercar SÓ a sessão
# interativa. Rodado sobre um trecho que também continha bancada e sondas, ele devolveu
# `33-128  n=22  ms=2381` — número bonito e ERRADO para esta pergunta, porque mistura duas
# populações: prompt PEQUENO E FRIO (cada sonda do codeprobe é um prompt novo de ~50-100
# tokens, sem contexto anterior) com INCREMENTO pequeno sobre 24k de contexto já quente.
# São custos diferentes; só o segundo é o piso por turno. Não rode a conta sobre um log
# onde houve bancada.
#
# POR QUE VALE O TRABALHO: se o piso continuar na casa dos segundos, a alavanca que sobra
# é do CLIENTE e não do servidor — agrupar leituras em vez de encadear tool calls curtas
# vale mais que qualquer flag ainda não testada aqui. Sem o número, isso é palpite.
#
# ORÇAMENTO DE VRAM (lido dos tensores do GGUF, não estimado):
#     17 camadas de atenção .... 3.209 MiB   (as 16 primeiras do perfil velho: 3.061 MiB)
#     KV das 17 em ctx 32768 ... 1.088 MiB   (o perfil velho tinha 512 MiB, só das 4)
# (VENCIDO em 2026-08-30 quanto ao VALOR do ctx: com KV q4_0 os 1.088 MiB viraram 544, e a
# janela subiu para 49152 — ver "KV q4_0 É O PERFIL". A ARITMÉTICA abaixo segue valendo.)
# Ou seja: os PESOS são quase neutros (+148 MiB) e o que se paga é KV. Daí o ctx cair de
# 65536 para 32768 — que também é o que o cliente declara (`limit.input` 28.672 + 4.096
# de saída = 32.768 exatos), então a janela velha alocava KV para ~20k que nunca chegava.
UD4XL_OT='blk\.(0|1|2|4|5|6|8|9|10|12|13|14|16|17|18|20|21|22|24|25|26|28|29|30|32|33|34|36|37|38|40|41|42|44|45|46|48|49|50|52|53|54|56|57|58|60|61|62)\.=CPU,output\.weight=CPU,token_embd\.weight=CPU'

# ── Model parameters ───────────────────────────────────────────────────────────
# UD-Q4_K_XL: Qwen3.8-27B UD-Q4_K_XL (17 GB), que substituiu o Qwen3.6-27B em 2026-08-17.
# Mesma arquitetura GGUF (qwen35, Gated Delta Net híbrido), então o perfil de offload foi
# herdado — mas NÃO foi re-medido: o arquivo novo é 0,3 GiB maior que o antigo.
# A nota anterior dizia que passar de 12 camadas REGREDIA por overhead de sync CPU↔GPU
# (82 graph splits). ISSO FOI REFUTADO por medição em 2026-08-18 neste build (b8429) com
# este arquivo: subir ngl melhora monotonicamente até onde a VRAM deixa.
# Prompt fixo de 12.383 tokens (fontes .cs do ProjetoB) + geração de 96 tokens, greedy:
#   ngl 12 / ub 2048                  279 tok/s prefill | 5,41 tok/s ger. | 5724 MiB
#   ngl 14 / ub 2048                  284               | 5,45            | 6756 MiB
#   ngl 16 / ub 2048                  289               | 5,74            | 7306 MiB
#   ngl 12 / ub 4096                  320               | 5,42            | 7626 MiB
#   ngl 14 / ub 3072                  312               | 5,56            | 7454 MiB
#
# ATENÇÃO — ESTA TABELA NÃO DESCREVE O QUE RODA. Ela marcava `ngl 14 / ub 3072` como a
# escolha vigente, e essa linha foi REVERTIDA no mesmo dia: com o desktop aberto o perfil
# morre em `cudaMalloc failed` (é o bloco "ATENÇÃO" lá no topo). Se for marcar uma escolha
# de novo, marque em UM lugar só — duas tabelas com "(ESTA)" foi o que fez esta config
# parecer ser o que não era.
#
# E ESTA LINHA CAIU NA PRÓPRIA ARMADILHA — corrigido em 2026-08-26. Ela afirmava que "o que
# os `ud4xl_args()` abaixo realmente passam" era `ngl 12 / ub 2048`. Era verdade em 18/08 e
# ficou falsa em 24/08 23:02, quando o perfil mudou. O que a função passa HOJE é
# `ngl 16 / ub 512 / ctx 65536` — pelo raciocínio da seção "NGL 16 + UB 512" lá embaixo, que
# é onde a escolha está marcada. Três vias independentes, conferidas em 26/08:
#   o corpo de `ud4xl_args()` (as linhas `-ngl 16` e `--ubatch-size 512`);
#   `GET :8011/health` com `args_stale: false` — o daemon leu ESTE arquivo, não outro;
#   o último boot do `llama-server-ud4xl.log`, prefill de 157–176 tok/s, que é a faixa do
#     ngl 16 (164,1 medido) e METADE da do ngl 12 / ub 2048 (300,3).
# A medição de 18/08 continua valendo COMO HISTÓRIA do perfil daquele dia, e só: 271–274
# tok/s de prefill (prompts de 15.102 e 17.420 tokens) e 4,4–4,9 tok/s de geração, em
# requisição real do OpenCode — a faixa do ngl 12, não os 312/5,56 do ngl 14.
#
# O que decide a escolha é o PERFIL AGÊNTICO, não o pico de cada eixo: uma requisição
# típica do OpenCode aqui é ~21k tokens de prompt para ~300 de resposta, então o prefill
# pesa mais que a geração.
#
# TETO REAL, para não se perder tempo aqui de novo: a geração está no LIMITE DE BANDA DE
# MEMÓRIA, não de CPU. 51 das 65 camadas ficam na RAM; a cada token o CPU lê ~13 GB de
# peso Q4 sobre DDR5 dual-channel. Confirmado por experimento: fixar 6 threads nos P-cores
# físicos (-t 6 -C 0x555 --cpu-strict 1) num i7-12700H (6P+8E) deu 5,32 tok/s contra 5,41
# do -t 12 sem pinagem — diferença dentro do ruído. NENHUM ajuste de thread, afinidade ou
# prioridade move este número. Só mudam: mais camadas na GPU, quantização menor, ou GPU
# com mais VRAM.
# ── QUANT MENOR: TESTADO EM 2026-08-28 E REJEITADO — Q3 É 37% MAIS LENTO ────
# O UD-Q3_K_XL (12,24 GB, baixado e medido) PERDE, e perde no eixo que importa. Mesma
# bancada, MESMO perfil (-ot, ctx 32768, ub 1024), só trocando o arquivo GGUF:
#     prefill  Q4 309,0 -> Q3 358,4 tok/s   (+16%)
#     geração  Q4   5,05 -> Q3   3,18 tok/s   (-37%)
#     VRAM     Q4  6.684 -> Q3  5.866 MiB    (-818)
#   No perfil agêntico real (~21k de prompt para ~300 de resposta):
#     Q4  68,0s de prefill + 59,4s de geração = 127,4s por turno
#     Q3  58,6s            + 94,3s            = 152,9s por turno   -> 20% MAIS LENTO
#
# POR QUE O RACIOCÍNIO ANTIGO FALHOU, e isto é o principal: a nota abaixo (agosto) partia
# de "a geração está no limite de BANDA DE MEMÓRIA", e sob essa premissa menos bytes por
# camada teria de ganhar. A premissa está ERRADA (ver a seção térmica acima: o que manda é
# temperatura, r = -0,981, e o tráfego efetivo é ~15-17 GB/s contra ~55-65 alcançáveis).
# Não sendo banda, o que decide é TRABALHO DE CPU por peso — e desempacotar K-quant de 3
# bits custa MAIS que de 4. O quant menor paga banda que não era o gargalo e cobra CPU que
# era. Some-se a aceitação do rascunho caindo de 0,745 para 0,55-0,63, que multiplica a
# perda: mais passes do alvo para os mesmos tokens.
#
# QUALIDADE: NÃO foi o que reprovou o Q3 — ele passou. Bateria de 10 tarefas de CONSTRUÇÃO
# DE CÓDIGO em C# 14, compiladas de verdade no dotnet 10 (critério objetivo, não impressão):
#     Q4  compila 8/10, usa o recurso pedido 8/10
#     Q3  compila 9/10, usa o recurso pedido 8/10
#   As MESMAS falhas nos MESMOS lugares (switch_pattern não compila nos dois; field_keyword
#   e generico_constraint fogem para o dialeto antigo nos dois), e 5 das 10 saídas são
#   BYTE-IDÊNTICAS sob temperatura 0. A única diferença (disposable_par) é uma tarefa
#   virando, ou seja ruído — não superioridade do Q3. Harness em codeprobe/rodar.py.
#   Registrado porque a dúvida de qualidade era o motivo declarado para adiar em 22/08:
#   ela se resolveu, e mesmo assim o quant não entra — reprovou por VELOCIDADE.
#
# NÃO REBAIXAR O QUANT sem antes refutar a conclusão térmica. O arquivo foi APAGADO em
# 28/08 depois do teste (12,24 GB para um resultado negativo não valia o disco), então
# refazer custa o download de novo: ~21 min a ~10,5 MB/s, em
# huggingface.co/unsloth/Qwen3.8-27B-GGUF/resolve/main/Qwen3.8-27B-UD-Q3_K_XL.gguf
# A bateria de qualidade continua versionada em codeprobe/ — essa não precisa ser refeita.
#
# ── RACIOCÍNIO ORIGINAL (2026-08-22), mantido como HISTÓRIA — a premissa dele caiu ───
# Decidido em 2026-08-22 NÃO baixar por ora — fica o raciocínio para quem retomar, e não
# vale re-derivar. Tudo que é FLAG já foi espremido: o teto de ~4,2 tok/s de geração é
# banda de memória (51 das 65 camadas na RAM, ~13 GB de peso Q4 lidos por token no DDR5
# dual-channel) e nenhum ajuste de thread, afinidade, cache ou draft move isso.
# Os dois eixos que MOVEM: mais camadas na GPU, ou menos bytes por camada. Um quant menor
# faz os dois de uma vez. Tamanhos conferidos na API do HF (unsloth/Qwen3.8-27B-GGUF):
#   UD-Q4_K_XL  17,0 GB  (ESTE, 12/65 camadas na GPU)
#   UD-IQ4_XS   14,3 GB
#   UD-Q3_K_XL  13,1 GB  -> ~15-16 camadas na GPU pelo mesmo orçamento de VRAM
#   UD-IQ3_S    12,0 GB
#   UD-Q2_K_XL   9,8 GB
# Custa o download e um teste de QUALIDADE em C# (o uso real aqui é geração de código, que
# é onde Q3 costuma degradar primeiro) — não adote pelo tok/s sozinho.
# Hybrid Mamba-Attention (Gated Delta Net): flash-attn off (mamba incompatível)
# CORREÇÃO desta linha (2026-08-18): o log diz `flash_attn = auto` e
# `sched_reserve: Flash Attention was auto, set to enabled` — a FA está LIGADA neste build,
# ao contrário do que a nota afirmava. Não há flag `-fa off` nos args e não deve haver.
#
# ── BECOS SEM SAÍDA JÁ TESTADOS (2026-08-18) — não repita ─────────────────────
# O caro aqui é o REPREFILL: 12,4k tokens custam 42 s, 21k custam ~70 s. Duas rotas
# oficiais para evitá-lo foram testadas e NENHUMA se aplica a esta arquitetura:
#   --cache-reuse 256  → o servidor loga `cache_reuse is not supported by this context,
#     it will be disabled` e segue sem efeito. Reuso por KV shifting pressupõe cache
#     atencional deslocável; o estado recorrente do Gated Delta Net não desliza.
#   -cms 1024 -ctxcp 32 (context checkpoints) → nenhum checkpoint chega a ser criado neste
#     caminho e o tempo não muda. Serve a rollback de SWA dentro de uma geração, não a
#     divergência de prefixo entre requisições.
# Medido, com e sem os flags, prompt de 12.383 tokens:
#   prompt frio                            12.383 tok reprocessados — 42,5 s
#   MESMO prompt de novo (prefixo idêntico)      4 tok —  0,8 s
#   prompt com UMA edição no MEIO          12.409 tok reprocessados — 42,6 s
# CONSEQUÊNCIA PRÁTICA, que vale mais que qualquer flag: o prefixo compartilhado é tudo ou
# nada. Conteúdo que MUDA (arquivo editado, saída de tool, diff) tem que ir no FIM do
# prompt; se entrar no meio, os 42 s são pagos inteiros de novo. Reordenar prompt é o
# único ganho grande que sobrou nesta máquina, e ele é do CLIENTE, não do servidor.
#
# --spec-draft-n-max 2 — FIXADO EM 2026-08-22, NÃO É MAIS O DEFAULT (3). Subir para 6 já
# era sabido MUITO pior (aceitação de ~0,9 para 0,43, geração de 5,7 para 4,0 tok/s: rascunho
# longo demais erra cedo e o alvo verifica lote grande à toa). O que faltava era testar para
# BAIXO, e a direção certa era essa. Medido com prompt fixo de 10.707 tokens (fontes .cs do
# ProjetoB), 96 tokens de geração com `ignore_eos` (texto NOVO, o pior caso de aceitação),
# greedy, 3 iterações por config, SERVIDOR RECÉM-SUBIDO em todas:
#   n-max 3 / KV q8_0  (a de antes)  280 tok/s prefill | 3,89 tok/s ger. | 5676 MiB
#   n-max 3 / KV q4_0 + `-fa on`     277               | 3,92            | 5486 MiB
#   n-max 2 / KV q4_0 + `-fa on`     298               | 4,47            |    —
#   n-max 2 / KV q8_0  (ESTA)        300               | 4,18            | 5654 MiB
#   n-max 2 / KV q4_0 + ngl 14       306               | 4,29            |    —
# +7% de prefill e +7 a +14% de geração, de graça e sem custo de VRAM.
#
# O MECANISMO, lido no `draft acceptance` do próprio log e não inferido: n-max 3 RASCUNHA
# ~100 tokens para aproveitar 61 (0,60); n-max 2 rascunha ~78 para aproveitar 55 (0,69).
# A taxa sobe e o DESPERDÍCIO cai — cada token rascunhado que o alvo rejeita foi verificado
# à toa, e verificar é a parte cara nesta máquina. Não confunda com a aceitação de ~0,88 que
# aparece no log em tráfego real: lá o texto é cópia de código já no contexto, aqui é texto
# novo. Compare cada regime consigo mesmo.
#
# ── KV q4_0 NÃO SE APLICA AQUI — TESTADO E DESCARTADO EM 2026-08-22 ──────────
# Os dois guias de tuning do Qwen3.8 (o repo sudoingX/qwen38-mtp e o KGP Talkie) convergem
# em `--cache-type-k q4_0 --cache-type-v q4_0`, com tabela mostrando q4_0 MAIS RÁPIDO que
# q8_0 (136,7 contra 128,3 tok/s) porque "encolher o cache não custa velocidade, compra
# velocidade". A premissa é decode limitado por banda de VRAM — verdadeira com `-ngl 999`,
# que é onde eles medem. AQUI 53 das 65 camadas estão na RAM: o que domina é ler ~13 GB de
# peso Q4 pelo DDR5, e o KV é ruído contra isso. Medido: q4_0 rendeu 277 tok/s de prefill e
# 3,92 de geração contra 280 e 3,89 do q8_0 — EMPATE dentro do ruído, e economiza só 190 MiB
# (5486 contra 5676) porque só ~3 das 12 camadas na GPU são de atenção plena
# (`full_attention_interval 4`). Fica q8_0, que é o de maior qualidade. A regra geral: guia
# escrito para offload total não transfere para offload parcial.
#
# `-fa on` também é NO-OP e por isso não está nos args: o log já diz
# `sched_reserve: Flash Attention was auto, set to enabled` — o `auto` deste build resolve
# para ligado. Fixar o flag não mudou nenhum número (é a linha q4_0 + `-fa on` da tabela).
#
# ngl 14 CONTINUA NÃO PAGANDO **NO PREFILL**: +2,6% (306 contra 298), e custa ~440 MiB de
# pico. Três medições independentes dizem isso. O que as três NÃO olharam foi a GERAÇÃO —
# e é ela que decide. Ver o bloco "NGL 16 + UB 512" logo abaixo: a conclusão "MANTER ngl 12"
# que estava aqui foi REVERTIDA em 2026-08-25.
#
# ── NGL 16 + UB 512: POR QUE O PERFIL É ESTE (2026-08-25) ─────────────────────
# Medido com prompt fixo de 11.034 tokens, servidor frio, 3 iterações, ctx 65536, greedy,
# e TODOS os flags deste arquivo — inclusive `--flash-attn on`, cuja OMISSÃO foi o que
# levou a bateria anterior à conclusão errada (sem ele o ngl 16 gera 3,14 em vez de 4,88):
#     ngl 16 / ub  512   prefill 164,1 | geração 4,88 | 6.458 MiB
#     ngl 16 / ub 2048   NÃO CARREGA — `cudaMalloc failed` nos 256 MiB do contexto de
#                        rascunho do MTP. Reproduzido em duas sessões independentes.
#     ngl 12 / ub 2048   prefill 300,3 | geração 3,94 | 6.220 MiB
#     ngl 14 / ub 2048   prefill 296,6 | geração 3,71 | 6.714 MiB
# Ou seja: `ub 512` NÃO é desperdício, é o que compra o `ngl 16`. E o troco é bom porque
# quem domina a conta é a GERAÇÃO, não o prefill. Contados os 1.295 turnos REAIS já
# gravados no `llama-server-ud4xl.log` no regime de ctx 64k:
#     prefill por turno: mediana    251 tok, p90 1.270, máx 41.063 — soma 975.488
#     geração por turno: mediana     77 tok, p90   167, máx  1.619 — soma 144.764
# A mediana de prefill é 251 porque o cache LCP do llama-server acerta quase sempre
# (`f_sim_best = 0,993` no log). Aplicando as taxas medidas nessa massa:
#     ngl 16 / ub  512    99,1 min de prefill + 494,4 de geração = 593,5 min
#     ngl 12 / ub 2048    54,1 min           + 612,4            = 666,5 min
# O perfil de ngl 12 é 12% MAIS LENTO no trabalho real. O ponto de equilíbrio é
# prefill/geração = 17,7; o real é 6,74 — e só passaria de 17,7 num regime sem reuso de
# cache (sessões novas em sequência, sem turnos de acompanhamento).
# ANTES DE "CONSERTAR" O ub 512 PARA 2048: ele não carrega no ngl 16, e no ngl 12 você
# troca 24% de geração por 83% de prefill num eixo que pesa 6,7x menos. REFAÇA A CONTA
# ACIMA com o log da época, não com a intuição de que prefill alto é melhor.
#
# ARMADILHA DE MÉTODO QUE QUASE INVERTEU A CONCLUSÃO: a primeira medição da config vigente
# usou o servidor que já estava NO AR desde a manhã, e deu 263 tok/s / 3,60 tok/s / pico de
# 7790 MiB. Re-subido do zero, a MESMA config deu 280 / 3,89 / 5676. A diferença de pico não
# era do modelo — era o BASELINE GRÁFICO do desktop, que oscilou ~1000 MiB durante a bateria.
# Duas lições: (1) compare sempre servidor recém-subido com servidor recém-subido; (2) para
# VRAM leia `nvidia-smi --query-compute-apps`, NUNCA o total da GPU, que mistura o desktop.
# ─────────────────────────────────────────────────────────────────────────────
# (HISTÓRICO — o ctx passou a 32768 em 27/08 com o `-ot`, e a 49152 em 30/08 com o KV q4_0.)
# ctx-size 65536 desde 2026-08-24 (era 32768): o tráfego real passou do teto antigo — o log
#   registra `stop processing: n_tokens = 38.651` em sessão do dia 25, que em ctx 32768 teria
#   voltado HTTP 400 `exceed_context_size_error`. Cabe: ver a bateria de 2026-08-25.
#   O Qwen3.8 aceita 262144 nativo, mas isso não cabe nos 7842 MiB desta GPU.
# KV q8_0 quantization halves cache memory: GPU KV ~576 MB at 32768 ctx (within free 1600 MB).
#   (SUPERADO em 2026-08-30: o KV é q4_0, ~816 MiB em ctx 49152 — metade do byte por token.)
# ub 2048: micro-batch drives prompt eval. Measured on a fixed 6979-token prompt (2026-07-21):
#   ub 128 → 56 tok/s (4903 MiB) | 512 → 171 | 1024 → 259 | 2048 → 331 tok/s (5417 MiB)
#   4096 (with -b 4096) reaches 397 tok/s but peaks at 6256 MiB.
#   Aquela medição era do Qwen3.6 e do build antigo; os números absolutos NÃO valem mais
#   (ver a tabela de 2026-08-18 acima). O que se confirmou nos dois: ub manda no prefill e
#   não afeta a geração. Hoje o limite de ub é VRAM: 2048→4096 custa ~1900 MiB.
#   O argumento de "não espremer o Ollama" caiu junto — nesta config nada dele cabe.
# Sampler: perfil Instruct (non-thinking) que o Unsloth recomenda para o Qwen3.8, COM o par
# repeat-penalty/repeat-last-n de volta desde 2026-08-27 — a recomendação do Unsloth prevê
# presence-penalty 1.5 e repeat-penalty 1.0 (desligado), e essa combinação NÃO tem válvula
# de escape para laço de agente. Medido no incidente de 27/08 (sessão `ses_fbba322b1ffe…`,
# agente `dotnet`): o modelo emitiu a MESMA tool call de 73 tokens 45 vezes seguidas, ~27 s
# cada, e teria seguido até a compactação (6 h adiante). O período do laço era de 91 tokens
# (73 da tool call + ~18 do resultado vazio) contra a janela repeat-last-n de 64 do default:
# a repetição do turno ANTERIOR já saía da janela antes da geração começar, então o
# presence-penalty 1.5, apesar de alto, nunca via o que precisava penalizar. Com
# repeat-last-n 256 o turno anterior INTEIRO cai dentro da janela. O repeat-penalty volta em
# 1.05 (o valor que o Qwen3.6 usava aqui), deliberadamente fraco: ele existe para desempatar
# um ponto fixo de decodificação, não para moldar o texto — a anti-repetição de estilo segue
# sendo o presence-penalty. NÃO devolver repeat-penalty a 1.0 sem repor outra saída do laço.
# São DEFAULTS por request — um cliente que envia temperature ou top_p (o Continue envia)
# sobrescreve; o opencode envia temperature/top_p e NÃO envia penalidade nenhuma, então
# estas duas valem para ele.
#
# ── REABERTO E FECHADO SEM MUDAR NADA — 2026-09-05 ──────────────────────────
# A hipótese levantada foi que `--presence-penalty 1.5` estivesse degradando trabalho
# agêntico, onde repetir token é OBRIGATÓRIO (caminho de arquivo, identificador, JSON de
# tool call), e que fosse a origem dos erros de detalhe da sessão `ses_f90175ae4ffe…`
# (identificador datado escrito no formato de outra integração, `read` de um `calendario.ts` que
# não existe, `grep` num caminho antigo de um repo de trabalho, que tinha mudado de lugar). NÃO
# FOI APLICADA NENHUMA MUDANÇA, por dois
# motivos que já estavam medidos acima: (a) o custo em vazão da penalidade foi medido em
# 27/08 e é NENHUM — 74,8% de aceitação do MTP contra 80% da tabela de 17/08, dentro da
# variação de conteúdo; (b) baixá-la reabre o laço de tool call repetida do incidente de
# 27/08, cuja outra ponta (repeat-last-n 256) foi posta justamente porque a penalidade
# sozinha não bastava. Os erros de detalhe daquela sessão têm explicação mais simples e
# medida: CINCO compactações em 33 minutos, com o modelo reconstruindo de memória o que a
# janela tinha jogado fora. Se alguém quiser mesmo testar, o desenho é pareado A,B,B,A com
# a MESMA tarefa agêntica e contagem de erro de identificador — não uma sessão solta.
#
# ── REABERTO DE NOVO E FECHADO SEM MUDAR NADA — 2026-10-01 (tarde) ─────────────
# Gatilho: a sessão `ses_f08470f37ffe…` trocou de PT para inglês NO MEIO DE UMA FRASE, por
# volta do token 200–250 de uma resposta longa — quando a janela de 256 do `repeat-last-n`
# já está cheia de palavra funcional portuguesa penalizada. O aviso do card do Qwen ("valor
# alto pode causar mistura de idiomas") e a temperatura 0.7 dos agentes (desde 30/09 23:59)
# fazem disto a explicação mais provável. NÃO PROVADA: no replay do ponto da deriva, 18
# gerações, o modelo foi direto à tool call e quase não escreveu prosa — nenhum braço teve
# onde derivar. E A JANELA CHEIA NÃO É NECESSÁRIA: no replay do ponto seguinte da mesma sessão
# (13:23, `docs/replay-regra-impasse-20261001.*`), 8 de 8 gerações já misturam inglês nas
# PRIMEIRAS frases ("Need implement sequence number…"), com texto de 300–500 chars. O contexto
# daquela sessão — 5 compactações, resumos em inglês, tool output em inglês — pesa ao menos
# tanto quanto o sampler. O que decidiu foi o laço, nos três pontos de origem das guardas, temp 0.7,
# repeat 1.05/256 mantidos (`docs/replay-presence-20261001-*`):
#
#   presence 1.5 .. 1/12 voltas ao ciclo     presence 1.0 .. 9/12     presence 0.5 .. 7/12
#
# Baixar a penalidade troca uma deriva de idioma rara (1 resposta em ~1.600 desde 10/09) por
# laço frequente. 1.5 FICA. O idioma é defendido por instrução (`idioma-pt-br.ts`) e pelo
# prompt de compactação em PT (commit anterior), não pelo sampler.
# 2026-11-26: o plugin ficou fora da v2 de 13/10 a 26/11 (deriva em 10% das narrações); reposto.
#
# MESMA data, mesma sorte: subir `--cache-type-k` de q4_0 para q8_0 foi cogitado pelo
# argumento de "recall de detalhe em contexto longo" e DESCARTADO na leitura da seção
# "KV q4_0 É O PERFIL — 2026-08-30" acima, que é medição e diz o contrário: o q8_0 custa os
# 512 MiB que compraram a janela maior. Ler antes de propor.
#
# CUSTO EM VAZÃO: NENHUM MEDÍVEL (2026-08-27). A penalidade mexe nos logits do alvo, e o
# `--spec-type draft-mtp` depende de o rascunho ADIVINHAR esse alvo — então valia conferir se
# ela não estava derrubando a aceitação e, com ela, os tok/s. Medido numa sessão real do
# agente `dotnet` (9 chamadas de ferramenta, 2.622 tokens rascunhados): **74,8% de aceitação**,
# contra os **80%** que a tabela de 2026-08-17 registra para GERAÇÃO NOVA de C# — dentro da
# variação de conteúdo, e geração ficou em 3,3–5,7 tok/s, a mesma faixa do regime térmico
# medido em 19/08 (5,2 → 4,3 em cinco minutos).
# CUIDADO ao comparar: as aceitações de **1,00000** que aparecem no log NÃO são a linha de
# base boa — são a assinatura do texto MEMORIZADO. As 45 repetições do laço deram 100% em
# todas as iterações justamente porque o modelo estava reemitindo a mesma saída; a tabela de
# 17/08 também dá 224/224 na REESCRITA de arquivo (cópia pesada). Aceitação alta demais em
# trabalho novo é sintoma, não elogio. Ver a nota de temperatura dos agentes no opencode.jsonc: o
# laço exigiu as DUAS pontas (greedy no cliente + penalidade inerte no servidor).
# -rea on --reasoning-format deepseek (2026-12-29): troca `-rea off`. `-rea on` libera o
# modo thinking no servidor (sem isto `-rea off` recusa em qualquer esforço); o format
# `deepseek` extrai `<think>…</think>` para `message.reasoning_content`, campo que o
# AI SDK do OpenCode entende — com `"reasoning": true` no modelo, aparece como bloco de
# raciocínio em vez de poluir o `content`. Esforço do pensamento vai por REQUEST em
# `chat_template_kwargs.reasoning_effort` no `opencode.jsonc`; o launcher não seta
# `--reasoning-budget`, então o template do Qwen3 decide.
# CUSTO MEDIDO em 2026-08-17 (base, MTP ligado, `reasoning_effort low`): 1200 tok de thinking
# consumidos INTEIROS em 5,6 min, `content` VAZIO — precisa `max_tokens >= 4000`, ~15 min por
# resposta. A LoRA fundida (22/11) foi tunada só em non-thinking, qualidade com `<think>`
# não medida.
# --no-mmproj: o Qwen3.8-27B tem visão, mas o projetor (0,86 GiB) não cabe no orçamento de
# VRAM. Sem ele o servidor é text-only.
# --alias: sem isto o id em GET /v1/models é o CAMINHO do .gguf, e o `provider.llamacpp`
# do opencode.jsonc precisa de um id estável que não mude ao trocar de arquivo.
# --spec-type draft-mtp: o GGUF traz `qwen35.nextn_predict_layers = 1`, ou seja, o modelo
# tem cabeça de multi-token prediction — e sem este flag ela era DESCARTADA no load (as
# linhas `unused tensor blk.64.nextn.* -- ignoring` do log). Ligada, ela rascunha os
# próximos tokens e o modelo-alvo VERIFICA cada um; só os aceitos entram na saída, então
# não é aproximação. Medido em 2026-08-17 nesta máquina, ub 2048, prompt de código:
#   reescrita de arquivo .cs (cópia pesada) 3,43 → 7,18 tok/s (aceitação 224/224)
#   geração nova de classe C#            3,53 → 6,09 tok/s (aceitação 196/246 = 80%)
#   trace de thinking                                3,63 tok/s (aceitação 779/1259 = 62%)
# Custo: ~170 MiB de VRAM (5417 → 5588 MiB de pico). A aceitação cai quanto mais NOVO é o
# texto, por isso o ganho é maior justamente em editar código já no contexto.
# A saída deixa de ser byte-a-byte igual à de sem o flag — mas NÃO por amostragem torta:
# em greedy (temp 0, top-k 1) cada modo é determinístico consigo mesmo e só diferem entre
# si, o que é ordem de redução em ponto flutuante mudando com o formato do lote.
#
# ── LoRA `opencode-adapted` + SAMPLER DO CARD — ADOTADO EM 2026-11-21 ─────────
# SUBSTITUI o sampler acima (presence 1.5, repeat 1.05). Os blocos de 27/08, 05/09 e 01/10
# ficam como histórico: eles mediram o modelo BASE; o que está no ar agora é base + adapter.
# Teste completo: `docs/teste-lora-27b-20261121.md` e `.csv` (dados brutos fora do repo, em
# `~/Downloads/teste-lora-27b/`). Critérios fixados ANTES de medir, 5 tarefas
# reais x 1 tentativa, servidor de teste com os args deste arquivo:
#                     resolvidas   mediana tempo   mediana idas   tokens gerados (med)
#   base (B1)            4/5          481 s            17             1656
#   LoRA + sampler daqui 4/5          427 s (89%)      11             1391     <- empate
#   LoRA + card (ESTE)   5/5          315 s (65%)       9              935     <- adotado
# O ganho é MENOS IDAS, não vazão: o adapter custa ~6% de geração (microbench 12k greedy:
# 4,85 contra 5,15 tok/s) e ~8% de prefill; aceitação MTP igual (0,748 contra 0,736); VRAM +30 MiB.
# Tool call (`bench-toolcall/medir-27b.sh`): 6/9 nos três, mesmo caso 3 falhando.
# O LAÇO, que é o motivo de existirem as penalidades, foi re-medido antes de tirá-las: replay de
# 3 pontos reais de `read` repetido (`ses_e06ca8b1…`, 20/11, laço COM o sampler antigo no ar),
# 4 gerações por braço e ponto, 120 tokens (`docs/replay-laco-lora-20261121*`):
#   base + sampler antigo .. 5/12 voltas    LoRA + sampler antigo .. 7/12
#   LoRA + card (ESTE) ..... 4/12           LoRA + card + penalidades .. 3/12
# Sem piora, dentro do ruído de n=12. A "outra saída do laço" que o bloco de 27/08 exige é
# esta medição; se o laço reaparecer em sessão real, o 1º braço a testar é o de 3/12
# (`--presence-penalty 1.5 --repeat-penalty 1.05` sobre o card), que não passou pelas tarefas.
# Os replays de 01/10 não são reproduzíveis: os pedidos viviam num scratchpad e as sessões
# P1-P3 não sobreviveram à migração para `session_v2`.
#
# LoRA fundida no modelo (2026-11-22): `--lora` em runtime deixa <1000 MiB livres e manda o compactor p/ CPU — guia 10.4.1
#
# ── TETO TÉRMICO — MEDIDO EM 2026-08-19. É AQUI QUE A VAZÃO SOME ─────────────
# Os 5,41 tok/s das tabelas acima são de MÁQUINA FRIA e NÃO se sustentam. Em sessão real
# a geração cai ~19% em cinco minutos e estabiliza bem abaixo. Medido em regime sustentado
# (5 iterações, prompt fixo de ~12k tokens de fontes .cs, marcador único no início para
# forçar reprefill inteiro), com o contador de throttle do pacote lido a cada iteração:
#   it0  ger. 5,19 tok/s   throttle 24,6%   82 °C
#   it1       5,28         throttle 26,8%   84 °C
#   it2       4,55         throttle 29,8%   90 °C
#   it3       4,30         throttle 38,2%   86 °C
#   it4       4,30         throttle 42,7%   88 °C
# O i7-12700H fica CRAVADO em 100 °C (Tjmax) e as duas ventoinhas já rodam ACIMA do máximo
# nominal (CPU 3614/3600 RPM, vídeo 4175/3900). Não há folga de refrigeração para comprar.
# RAPL PL1 = 200 W contra PL2 = 115 W: o limite de POTÊNCIA nunca morde neste chip móvel,
# então quem governa é só a temperatura — a CPU sobe direto na parede térmica.
# Para planejar, o número honesto é ~4,3-4,6 tok/s sustentado, não 5,41.
#
# O IMPOSTO É ASSIMÉTRICO, e isto muda a leitura: a geração perde 19%, mas o PREFILL perde
# só 6% (292 → 275 tok/s). Como o perfil agêntico daqui é dominado por prefill (~21k de
# prompt para ~300 de resposta), o calor machuca menos do que o número cru sugere. Não vale
# investir em refrigeração nem em perfil de energia por causa disto.
#
# BAIXAR THREAD PARA GERAR MENOS CALOR: TESTADO E REFUTADO. Mesma metodologia sustentada:
#   -t 12 -tb 20 (ESTA)   prefill 282,9 tok/s | ger. 4,61 tok/s | throttle 34%
#   -t 6  -tb 12          prefill 282,4       | ger. 3,75       | throttle 35%
# Custou 19% da geração e NÃO devolveu nada: o throttle não se moveu (34% → 35%). A CPU
# throttla até segurar os 100 °C seja qual for o número de thread, então menos thread só faz
# menos trabalho na mesma temperatura. A premissa "menos thread, menos throttle" está morta;
# não vale re-testar com variante pinada. MANTER -t 12 -tb 20.
# Ressalva de método: o teste de 6 threads da nota antiga usava -C 0x555 --cpu-strict 1
# fixando nos P-cores e deu 5,32 a frio; este rodou SEM afinidade, então parte das threads
# caiu em E-core — é o que explica 3,75. Mas como o throttle não mudou, a conclusão vale.
# Achado lateral: -tb 20 não compra nada sobre -tb 12 no prefill (282,9 contra 282,4), e
# também não custa calor. Trocar é indiferente; ficou como está.
#
# PISO POR ROUND-TRIP DE TOOL, que o cliente paga sempre: incremento PEQUENO de prompt custa
# ~200 ms POR TOKEN, contra 3,87 ms/token num lote de 2048. Medido: 25 tokens novos com
# 13.434 tokens aproveitados do cache = 4,94 s. Não é overhead fixo nem bug — é a mesma
# parede de banda: ler os ~13 GB de peso custa quase o mesmo para 21 tokens que para 1.
# Ou seja, todo round-trip de tool paga 4-6 s mesmo com cache PERFEITO, e 15 chamadas de
# tool numa tarefa gastam ~75 s só de piso. Favorece round-trip MENOS numeroso e MAIOR —
# é o mesmo eixo de cliente da nota de reordenar prompt, logo acima.
# ─────────────────────────────────────────────────────────────────────────────
# ── CONTEXT SHIFT + KEEP — ADICIONADOS EM 2026-08-21 ─────────────────────────
# Rede de segurança do lado do SERVIDOR contra o estouro de janela, DEPOIS do conserto do
# lado do cliente (`limit.input: 28672` no `qwen3.8-27b`, que moveu o gatilho da
# compactação para 26.624 e é quem de fato fecha a fresta). Não confunda os dois: se um dia
# só um puder ficar, o que vale é o do cliente.
#
# O QUE `--context-shift` FAZ: com ele o llama.cpp descarta o MIOLO do contexto e continua,
# em vez de parar, quando a geração encosta no teto. Nasce DESLIGADO ("default: disabled"
# no `--help` deste binário) — não é regressão de config, nunca esteve ligado aqui.
#
# O QUE ELE NÃO FAZ, e é a parte que importa: NÃO salva prompt que já chega grande demais.
# Sondado neste servidor, com ele ainda desligado, em 21/08:
#   POST :8009/v1/chat/completions com ~54k tokens
#   -> HTTP 400 {"type":"exceed_context_size_error","n_prompt_tokens":54012,"n_ctx":32768}
# A checagem é de TAMANHO DE ENTRADA e acontece antes do prefill (a resposta volta na hora,
# não custa nada rodar). Era exatamente essa a falha registrada no log do OpenCode —
# `request (37823 tokens) exceeds the available context size` às 17:18Z.
#
# E ISSO DEIXOU DE SER SUPOSIÇÃO NO MESMO DIA. Duas instâncias do MESMO binário, subidas
# lado a lado com o GGUF de 1,5b (`-ngl 0 -c 512`), idênticas exceto pelo flag:
#   :8019 sem shift  -> HTTP 400 exceed_context_size_error (1231 tokens / n_ctx 512)
#   :8020 com shift  -> HTTP 400 exceed_context_size_error (1231 tokens / n_ctx 512)
# MESMA resposta, byte a byte. E CONFIRMADO NO PRÓPRIO ud4xl às 23:48, já com o flag
# ativo no processo (`--ctx-size 32768 --context-shift --keep 10240` conferido no `ps`):
#   POST :8009 com 54.012 tokens -> HTTP 400 exceed_context_size_error, idêntico ao de
#   antes do flag. Não é peculiaridade do modelo de 1,5b da sonda.
# `--context-shift` NÃO cobre prompt que já chega grande —
# quem fecha essa porta é o `limit.input` do lado do OpenCode, e só ele. Os `/props` das
# duas instâncias também são indistinguíveis (só mudam `model_alias` e `media_marker`), o
# que torna esta sonda a ÚNICA forma de saber se o flag está fazendo algo.
#
# O QUE ELE COBRE DE VERDADE, medido nas mesmas duas instâncias — prompt de ~370 tokens
# (cabe nos 512) pedindo 400 de geração com `ignore_eos`:
#   :8019 sem shift  -> parou em 150 tokens, `truncated=1`. A geração morre no teto.
#   :8020 com shift  -> entregou os 400, e o log registrou o deslocamento:
#                       `slot context shift, n_keep = 128, n_left = 383, n_discard = 191`
# Ou seja: o flag vale para ESTOURO NA SAÍDA, não na entrada — NO MODELO DA SONDA.
#
# ── E NÃO VALE NEM ISSO NO ud4xl. MEDIDO EM 2026-08-22, CORRIGE O PARÁGRAFO ACIMA ──
# As duas instâncias da medição acima eram do GGUF de 1,5b. A conclusão de estouro-na-saída
# foi carregada para o ud4xl sem ser re-testada nele — e ela NÃO SE TRANSFERE. O próprio
# binário avisa, em TODA carga do ud4xl (basta `grep` no log do launcher):
#   `common_init_: KV cache shifting is not supported for this context,
#    disabling KV cache shifting`
# `--context-shift` é implementado POR CIMA do KV shifting; sem o primitivo, o flag é
# aceito na linha de comando e não faz nada. Mesma razão do `--cache-reuse` já documentado
# lá em cima: o estado recorrente do Gated Delta Net não desliza.
#
# MEDIDO, mesmo binário, mesmos flags (`-c 512 --context-shift --keep 128 -ngl 0`), mesmo
# pedido (prompt de ~180 palavras, `n_predict 400`, `ignore_eos`):
#   GGUF de 1,5b (transformer puro)  -> 400 tokens entregues, `truncated=false`,
#                                       log com `slot context shift, n_discard = 191`
#   ud4xl (Qwen3.8, híbrido)         -> parou em 330, `truncated=true`, `stop=limit`,
#                                       NENHUMA linha de context shift no log
# O 1,5b também NÃO imprime o aviso de KV shifting; o ud4xl imprime. O par de sondas separa
# o flag do modelo, que era o que faltava.
#
# CONSEQUÊNCIA — E EM 2026-08-25 O PAR SAIU DOS ARGS. A decisão anterior era mantê-los
# ("são inócuos, e um build futuro que suporte shift em híbrido passaria a usá-los"); o
# que mudou não é a medição, é o CUSTO DE MANTÊ-LOS: enquanto estavam na linha de comando,
# o parágrafo do `--keep` (abaixo) mandava re-medir o prefixo a cada mexida nos
# `AGENTS.md` — trabalho recorrente que nunca teve efeito nenhum. Flag inócuo que gera
# manutenção não é inócuo. Re-confirmado antes de remover, com matriz na CPU
# (`--context-shift --keep 512`, ngl 0, ctx 4096): a recusa aparece com o flag sozinho e
# não muda ao acrescentar `--flash-attn on`, KV `q8_0` ou `--spec-type draft-mtp` — nenhum
# flag nosso é a causa. Controle no MESMO binário com o GGUF de 1,5b (transformer puro):
# shift ACEITO, sem aviso. É a arquitetura recorrente do modelo, e ponto.
# Para restaurar num build/modelo que suporte shift, o par é
# `--context-shift --keep 10240` — o 10.240 vem do prefixo medido, preservado abaixo.
# Hoje NÃO SÃO REDE DE SEGURANÇA NENHUMA. Quem segura o estouro é só o `limit.input`/`limit.output` do lado
# do OpenCode — na entrada E na saída. Se o modelo passar do teto de saída, ele TRUNCA.
# Não escreva de novo que o servidor cobre esse caso.
#
# ARMADILHA DE VERIFICAÇÃO, que custou uma conclusão errada antes de ser medida: o
# `/props` reporta `default_generation_settings.params.n_keep = 0` MESMO com `--keep`
# passado na linha de comando. Não conclua daí que o flag foi ignorado. O valor chega ao
# slot: `generation_settings.n_keep` volta 128 na resposta do `/completion` (com ou sem
# `n_keep` no corpo do pedido) e a linha de shift acima confirma `n_keep = 128`. Confira
# no LOG ou na resposta, nunca no `/props`.
#
# DE ONDE VINHA O 10.240 DO `--keep`, guardado para o dia em que o par voltar: é o maior
# prefixo medido, 10.092 tokens na primeira requisição de uma sessão nova
# (`ses_…rzjuSyIS`, 18:47:03, `cache.read=0`), dos quais 1.803 do `AGENTS.md` global e
# 1.753 do `AGENTS.md` do ProjetoB, contados no `POST :8009/tokenize`. O motivo do número era
# que shift SEM keep descarta o miolo a partir do começo, e o começo é o system prompt
# inteiro — mesmo acidente já documentado do lado do Ollama
# (`msg="truncating input prompt" limit=16386 prompt=42413 keep=4`), em que o system morre
# e a sessão perde o idioma e a PERGUNTA junto.
# NÃO É MAIS PRECISO RE-MEDIR ISTO a cada mexida nos `AGENTS.md`: sem shift, o número não
# é usado por nada. Se o par voltar, re-meça UMA vez e ajuste.
#
# ── 2026-08-25 — O `ub 512` NÃO É TYPO: É O QUE COMPRA O `-ngl 16` ──────────
# Duas baterias no mesmo dia, e a SEGUNDA CORRIGE A PRIMEIRA. Se você veio "consertar" o
# micro-lote, leia até o fim: já foi consertado uma vez, e a correção estava errada.
#
# O QUE PARECIA BUG: `--ubatch-size 2048 --ubatch-size 512` na mesma linha. O binário avisa
# em TODA carga (`DEPRECATED: argument '--ubatch-size' specified multiple times ... only last
# value will be used`) e vale o ÚLTIMO — o ub efetivo era 512. A tentação é subir para 2048.
# NÃO CABE: `ngl 16 / ub 2048 / ctx 65536` morre no load em `cudaMalloc failed` alocando os
# 256 MiB do contexto de rascunho do MTP; `ngl 14 / ub 2048` também morre. O 512 é o que faz
# o `-ngl 16` caber. Ficou EXPLÍCITO e sem duplicata, que é o único defeito real que havia.
#
# PRIMEIRA BATERIA — prefill FRIO (11.034 tokens de fontes .cs, greedy, `cache_prompt:false`,
# 2-3 it, servidor recém-subido, ctx 65536 em todas, VRAM por `--query-compute-apps`):
#   ngl 16 / ub  512   162 tok/s prefill | 3,93 tok/s ger. | 6458 MiB
#   ngl 12 / ub 2048   294               | 3,33            | 6220 MiB
#   ngl 13 / ub 2048   293               | 3,87            | 6466 MiB
#   ngl 14 / ub 2048   OOM no load    |    ngl 16 / ub 2048   OOM no load
# Lida sozinha, a tabela manda trocar 4 camadas de GPU por 4x de micro-lote (+80% de prefill).
# FOI A CONCLUSÃO ERRADA: ela supõe que o prefill domina o trabalho real. NÃO DOMINA.
#
# O QUE DECIDE — O LOG DE PRODUÇÃO DESTE SERVIDOR, 1.329 turnos reais em ctx 64k:
#   prefill por turno: mediana  251 tok | p90 1.270 | máx 41.063 | soma 1.098.596
#   geração por turno: mediana   77 tok | p90   167 | máx  1.619 | soma   150.443
#   tempo acumulado no próprio log: prefill 178 min | geração 666 min -> GERAÇÃO = 79%
# A mediana de prefill é 251 e não 21k porque o cache LCP do slot acerta quase sempre
# (`f_sim_best = 0,993` nas linhas `get_availabl`). A nota antiga que dizia "o eixo agêntico é
# prefill (~21k de prompt para ~300 de resposta)" descrevia a PRIMEIRA requisição de uma
# sessão, não o regime. Onde ela aparecer acima, vale este parágrafo.
#
# SEGUNDA BATERIA — com os flags COMPLETOS do `ud4xl_args()` (a primeira omitia
# `--flash-attn on`) e medindo o TURNO MEDIANO do log (prefixo em cache + ~300 tokens novos +
# 77 gerados), 3 it, servidor recém-subido, NAS DUAS ORDENS para cancelar deriva térmica:
#                      prefill frio | ger. fria   | TURNO MEDIANO   | VRAM
#   ngl 16 / ub  512   162-166      | 3,93        | 18,5 e ~18,4 s  | 6458 MiB   <- ESTA
#   ngl 12 / ub 2048   288-294      | 3,25-3,33   | 22,5 e 22,8 s   | 6220 MiB
# 18% mais rápido no turno que a máquina de fato faz. Projetando as taxas medidas na massa
# dos 1.329 turnos: ngl 16 ~= 647 min contra ~= 740 min do ngl 12 — 13% a favor do ngl 16.
# O ponto de equilíbrio é prefill/geração ~= 17,7 tokens por token; o real é 7,3. Só valeria
# trocar para ngl 12 / ub 2048 se o uso virasse "prompt novo e grande a cada turno" (varredura
# em lote, reprefill sem cache). Não é o que este servidor faz.
#
# ARMADILHAS DE MÉTODO — as quatro custaram tempo hoje:
#   - Medir só prefill frio INVERTE a decisão. Meça o turno com cache, que é o que existe.
#   - A PRIMEIRA iteração de um servidor recém-subido vem baixa (214 contra 293-297 na mesma
#     config): warm-up de grafo. Descarte-a, ou compare medianas.
#   - Medir SEM `--flash-attn on` mudou a geração do ngl 16 (3,14 sem o flag contra 3,93 com
#     ele, mesmo pico de VRAM). Meça sempre com o conjunto de flags que o launcher passa.
#   - `-ub` acima de 2048 é INERTE sem subir `-b` junto: ub 3072 com `-b` no default deu
#     número e VRAM idênticos ao ub 2048. E subir os dois é pior que não caber — com
#     `-b 3072 -ub 3072` o servidor CARREGA (6672 MiB), responde `/health` e ABORTA no
#     primeiro prefill com `CUDA error: out of memory` em
#     `ggml_backend_sched_graph_compute_async`. O launcher acha que subiu; o cliente leva
#     conexão fechada no meio.
#   - O Ollama acordando no meio da bateria rouba 4-6 GB e falsifica o resultado como
#     `cudaMalloc failed` NO LOAD, que manda investigar o lado errado. Confira
#     `nvidia-smi --query-compute-apps` ANTES de cada linha, não só no começo.
#
# `ngl 16 / ub 1024` — MEDIDO EM 2026-08-25 À NOITE, MÁQUINA LIMPA. NÃO ADOTAR.
# Era a última célula que parecia comprar prefill sem tocar na geração. Comprou prefill e
# PIOROU o turno, que é o que a máquina faz 79% do tempo. Ollama parado com privilégio, GPU
# só com o desktop (706 MiB), mesmo harness da segunda bateria, 3 it:
#                      prefill frio | ger. fria | TURNO MEDIANO        | VRAM pico
#   ngl 16 / ub  512   162-166      | 3,93-3,96 | 18,51 e 18,36 s      | 6458 MiB  <- fica
#     (as duas linhas acima são de 15:11 e 15:26)
#   ngl 16 / ub 1024   240          | 3,58      | 20,63 (21,5/19,5/20,8)| 6752 MiB  (19:24)
#   ngl 16 / ub  512   157-167      | 3,82      | 19,55 (20,7/17,7/20,3)| 6460 MiB  (19:26)
#     ^ BRACKET PAREADO, rodado 2 min depois do ub 1024 para cancelar deriva térmica.
#
# O BRACKET MUDOU O NÚMERO PELA METADE, e é por isso que ele existe: contra as linhas das
# 15h o ub 1024 parecia custar -11% de turno; contra o bracket da MESMA hora ele custa
# -5,5% (20,63 contra 19,55 s). Os outros 5,5% eram DERIVA — o próprio ub 512 saiu de
# 18,4 s às 15h para 19,55 s às 19h26, com a máquina mais quente (87 °C). Mesma coisa na
# geração: -9% vira -6,3% (3,58 contra 3,82). A DIREÇÃO se mantém em comparação pareada, a
# MAGNITUDE não. Não cite os -11%.
# LIÇÃO DE MÉTODO, que já tinha mordido antes neste arquivo: comparar linha de bateria
# antiga com célula nova mede deriva junto. Toda célula nova precisa do seu par na mesma
# hora — foi o que separou ruído de efeito aqui. Some a isso a margem: 6752 MiB deixam 385 MiB livres com o desktop LEVE de 706 MiB.
# Com o baseline real desta máquina (1.219-1.960 MiB, VS Code com as extensões .NET) daria
# 8652 MiB num teto de 8192 — não carregaria. Perfil que só sobe com a área de trabalho vazia
# não serve para um agente chamado durante o trabalho; é o mesmo erro de 2026-08-18.
# DUAS RESSALVAS SOBRE ESTES NÚMEROS, levantadas e checadas no journal em 25/08 à noite:
#
# 1. "MÁQUINA LIMPA" É FALSO PARA AS DUAS LINHAS DAS 19h. O `journalctl --user -u
#    llama-launcher.service` registra QUATRO tentativas de `POST /start/ud4xl` de outra
#    sessão caindo em cima da bateria: 19:19:29 e 19:19:37 (dentro do ub 1024) e 19:26:36 e
#    19:26:44 (dentro do bracket). São o plugin `llama-launcher.ts` do OpenCode, que pede
#    start incondicionalmente. NÃO invalidam a comparação, e a razão é medível: cada intrusa
#    morreu em 1,2-1,6 s no `cudaMalloc failed` alocando 4574 MiB (linhas no
#    `llama-server-ud4xl.log`), ou seja ~3 s de disputa numa run de 5 min, e as DUAS linhas
#    das 19h levaram a MESMA dose, no mesmo ponto (o load). A janela da tarde, essa sim, está
#    limpa: nenhum start entre 15:00 e 15:35. Se for reproduzir, confira o journal DEPOIS de
#    medir — o intruso não aparece no seu `nvidia-smi` se ele nasce e morre entre duas amostras.
#
# 2. O "TURNO MEDIANO" DE CADA LINHA É MÉDIA DE DUAS CARGAS DIFERENTES, defeito do harness:
#    só a it0 paga o prefixo novo de ~307 tokens; a it1 e a it2 reaproveitam o cache e só
#    acrescentam 4 tokens (0,8 s). O turno do log de produção tem 251 tokens novos, ou seja é
#    a it0. Pareando POSIÇÃO por POSIÇÃO, que é a leitura honesta:
#      it0: X1 19,39 | X2 19,75 | X3 20,69  contra  Z 21,54
#      it1: X1 17,06 | X2 16,97 | X3 17,68  contra  Z 19,53
#      it2: X1 19,07 |            X3 20,27  contra  Z 20,82
#    O ub 1024 perde em TODAS as posições contra TODAS as runs de ub 512, incluindo o bracket
#    da mesma hora. É esse o achado que sustenta a conclusão — não a média, que mistura carga.
# CONCLUSÃO: `-ub` neste servidor não é eixo de ganho, é eixo de CUSTO. 512 é o valor.
#
# ── EDITOU O `ud4xl_args()`? ELE NÃO ENTRA EM VIGOR SOZINHO — 2026-08-25 ─────
# O `llama-launcher.service` é unit de USUÁRIO (`~/.config/systemd/user/llama-launcher.service`,
# NÃO precisa de sudo) e lê este arquivo UMA VEZ, quando o daemon sobe. O processo de controle
# guarda a função em memória: editar o arquivo com o daemon de pé não muda nada, e o
# `POST /start/ud4xl` seguinte sobe o llama-server com os args DA HORA DO BOOT DO DAEMON.
# Custou a tarde de 25/08 — duas sessões editaram o perfil e NENHUMA das duas chegou a rodar;
# o que estava no ar era o perfil da manhã o tempo todo.
#
# Reiniciar o daemon SOZINHO também não basta: o daemon novo ADOTA o llama-server antigo pelo
# pidfile, e o `POST /stop/ud4xl` responde `already_running`. A sequência que funciona:
#   systemctl --user restart llama-launcher.service
#   kill $(cat ~/.local/share/llama-launcher/llama-server-ud4xl.pid)
#   curl -X POST http://localhost:8011/start/ud4xl
#
# ── E POR QUE O `restart` ÀS VEZES NÃO TROCA NADA — CAUSA ACHADA EM 2026-08-30 ──
# A unit usa `KillMode=process`, DE PROPÓSITO (o comentário dela explica: é o que faz o
# llama-server sobreviver a um restart do launcher). O efeito colateral é que o systemd
# mata só o processo principal e DEIXA o filho `nc -lN 8011` de pé — e é ele quem tem a
# porta. O daemon novo sobe, não consegue a porta, e quem responde o `/health` e o
# `/start` continua sendo o VELHO, com a função `ud4xl_args()` da versão anterior em
# memória. É esta a mecânica por trás do "editei e não entrou em vigor" desta seção.
# COMO VER: `ss -ltnp | grep :8011` mostrando MAIS DE UMA linha, ou um `/health` cujo
# `script_mtime_at_boot` não bate com o `stat -Lc %Y` do arquivo.
# COMO SAIR: parar a unit, matar o `nc` órfão pelo pid do `ss`, e só então subir de novo.
# CONSERTADO NA UNIT em 2026-08-30, preservando o `KillMode=process` e o modelo vivo:
#   ExecStopPost=/bin/sh -c 'pkill -f "^nc -lN 8011" || true'
# VERIFICADO no ato: `systemctl --user restart` passou a deixar UM listener (eram dois) com
# o MESMO pid de llama-server antes e depois — as duas intenções de pé ao mesmo tempo.
# A unit saiu de `~/.config/systemd/user/` (fora de git, como este arquivo já esteve) para
# `~/.config/opencode/systemd/llama-launcher.service`, com symlink de volta, igual ao
# `guarda-wrappers`. Se ela sumir:
#   ln -sfn ~/.config/opencode/systemd/llama-launcher.service ~/.config/systemd/user/llama-launcher.service && systemctl --user daemon-reload
# CUIDADO AO CAÇAR ESSES PROCESSOS: `pgrep -f`/`pkill -f` casam com a SUA PRÓPRIA linha
# de comando e matam o shell que está rodando a limpeza. Use o truque do colchete
# (`[l]lama-server`), que foi como isto foi diagnosticado depois de derrubar duas sessões.
#
# E CONFIRA NO PROCESSO, NUNCA NO ARQUIVO — é a única prova de qual perfil está servindo:
#   tr '\0' ' ' < /proc/$(cat ~/.local/share/llama-launcher/llama-server-ud4xl.pid)/cmdline
# O log do boot serve de contraprova: sem `DEPRECATED ... --ubatch-size` e sem
# `KV cache shifting is not supported`, com `n_ctx_slot = 49152`, é o perfil atual.
#
# Args do perfil de compactação. TODOS os números vêm da medição de 2026-09-09 no payload
# p50 real (11.325 tokens de entrada), e nenhum é default:
#   `-ngl 0`   .......... o caminho CUDA sai inteiro. Com o `ud4xl` de pé sobram ~177 MiB de
#                         VRAM, e o Ollama reserva buffer de compute em CUDA MESMO com zero
#                         camadas offloadadas — 103 MiB a 4k de janela, 315 MiB a 32k. A
#                         32.768 isso é `cudaMalloc failed` garantido. Sem CUDA, sobe.
#   `-c 40960` .......... 32.768 -> 40.960 em 2026-09-10, e o motivo é que os 32k NÃO cobriam.
#                         O número velho foi escolhido contra o PROMPT ("p90 de 21.362 e máximo
#                         de 30.127 tokens nas sessões do 27B; 32k cobre"), e a conta esqueceu o
#                         RESUMO: com 30.127 de entrada sobravam 2.641 tokens de janela, e
#                         resumo medido já saiu com 2.257 (a rodada sem a linha do sampler
#                         chegou a isso). Prompt no limite mais resumo comprido estoura DENTRO
#                         da geração.
#                         Refeita, 60 dias de `opencode.db`, 348 pedidos em sessão do 27B:
#                           p90 ....... 8.469
#                           p95 ...... 15.232
#                           p99/máx .. 30.127
#                         40.960 cobre o máximo mais 8.192 de saída declarada com folga
#                         (38.912 de 40.960), o que os 32.768 não faziam por nenhuma leitura.
#                         O `limit` do provider no `opencode.jsonc` subiu no mesmo commit para
#                         30.720/40.960 — o `limit.input` estava em 28.672, ou seja ABAIXO do
#                         máximo já observado, e 9 dos 348 pedidos (2,6%) passavam dele. O modo
#                         de falha não era truncar: o OpenCode recusa antes do servidor ver o
#                         pedido, com `ContextOverflowError: Session too large to compact`, e o
#                         resumo sai VAZIO — que o `checar-compactacao.py` conta como perda de
#                         contexto. Era 2,6% de falha dura por teto inconsistente com a janela.
#                         CUSTO: KV 25% maior. Não muda a taxa de prefill de um prompt dado,
#                         então não contamina a comparação das flags de performance.
#   `-t 10 --threads-batch 20` e `-b/-ub 2048` .. receita de ggml-org/llama.cpp#23262
#                         ("speed up prefill up to 2x"). Medido aqui: prefill de 28,2 para
#                         48,4 tok/s, e o p50 inteiro de 10,5 para 8,3 min. O `-t 10` menor
#                         que o `--threads-batch` é deliberado: a geração não escala com
#                         threads como o prefill, e deixar 10 livres reduz a disputa com o
#                         `ud4xl` fora da janela de prefill.
#   `-fa on` ............ o KV QUANTIZADO SAIU em 2026-09-10. `-ctk/-ctv q8_0` estava aqui
#                         para parificar com o Ollama (`OLLAMA_KV_CACHE_TYPE=q8_0`) e medir
#                         modelo em vez de configuração — objetivo de bancada, não de
#                         produção. Em CPU ele cobra desquantização em cada passo de atenção
#                         e economiza RAM, que não é o recurso apertado deste posto: a VRAM é.
#                         Com `--parallel 1` abaixo o KV cabe em f16.
#                         SE A RAM NÃO FECHAR, o caminho de volta é `--cache-type-k q8_0
#                         --cache-type-v q8_0` (nomes longos; o binário do Ollama não aceita
#                         `-ctk`/`-ctv` no `--help`, embora tolerasse até aqui). Conferir no
#                         log da subida antes de confiar.
#                         ►► O q8_0 VOLTOU em 2026-10-23, por DECODE (+55%), não por RAM —
#                         bloco "KV `q8_0` ENTRA NO COMPACTOR". ◄◄
#   `--chat-template-file "$COMPACTOR_TEMPLATE"` .. SUBSTITUIU o `--chat-template chatml` em
#                         2026-09-12. O chatml estava aqui porque o template que vem no GGUF
#                         do Qwen3.5 tem um `raise_exception('System message must be at the
#                         beginning.')` na linha 85, e o OpenCode manda a mensagem de sistema
#                         FORA da primeira posição na requisição de compactação: HTTP 500 em
#                         toda tentativa, seis seguidas na sessão de validação de 09-09. O
#                         bench nunca viu isso porque manda `[system, user]` nessa ordem, e o
#                         `--jinja` é DEFAULT ENABLED neste binário, então não adianta apenas
#                         não passá-lo.
#                         O QUE O CHATML CUSTAVA, e só apareceu ao medir os resumos reais no
#                         `opencode.db`: sem os marcadores de pensamento do modelo declarados,
#                         `-rea off` e `--reasoning-budget 0` ficam sem onde cortar. Em 14
#                         compactações de 14 dias, DUAS vazaram o raciocínio inteiro para
#                         dentro do resumo (1.180 e 3.188 chars de `<think>`, nas duas maiores
#                         saídas da janela) e as outras DOZE carregaram um `<think></think>`
#                         vazio no topo, que a sessão seguinte herda no `<prior-summary>`.
#                         O ARQUIVO É CÓPIA FIEL DO TEMPLATE DO GGUF com a linha 85 trocada
#                         pela emissão de um bloco `<|im_start|>system` no lugar em que a
#                         mensagem aparece — que é o que o chatml já fazia. Nada mais muda,
#                         então o formato continua sendo o do modelo, e a lógica de
#                         `enable_thinking` volta a existir: o `--reasoning-budget 0` faz o
#                         llama.cpp renderizar `enable_thinking=false`, o template fecha o
#                         `<think>` no PROMPT e a geração começa limpa.
#                         VALIDADO PONTA A PONTA em 2026-09-12, com o `bench.py` sobre payload
#                         real do `opencode.db` e o servidor numa porta separada (8012):
#                             p50  12.133 tok de prompt ->   884 tok em   408,7 s
#                             p90  29.473 tok de prompt -> 2.691 tok em 1.452,4 s
#                         Nenhuma seção faltando em nenhuma das duas, nenhum `<think>` na
#                         saída, nem com prompt pedindo raciocínio explícito. Repetição de
#                         8-gramas 0,000 no p50 e 0,020 no p90.
#                         O QUE ISTO NÃO CONSERTA: a similaridade com o resumo anterior, que
#                         no p90 deu 0,952 contra o limiar de cópia de 0,98. Aquilo é o merge
#                         reemitindo o `<prior-summary>` e não se resolve por template — o
#                         caminho continua sendo a ENTRADA ou a frequência de compactação.
#                         COMO CONFERIR QUE VALEU, em produção e não em bancada: depois de
#                         umas cinco compactações reais do 9b, `python3
#                         ~/.config/opencode/checar-compactacao.py 7`. A classe 5 do script
#                         ("resumo COM RACIOCÍNIO", criada junto com este conserto) denuncia
#                         tanto o vazamento quanto a marca `<think></think>` vazia, e só
#                         pontua para resumos posteriores a 2026-09-12 — ver
#                         `RACIOCINIO_CORRIGIDO_EM` lá. Se ela acusar, o template deste
#                         perfil regrediu; não troque de modelo por causa disso.
#   `-rea off --reasoning-budget 0` .. FICAM, e agora com efeito real. Pensar aqui é medido
#                         como DANOSO — está registrado neste repositório que, com `think`
#                         ligado, o `qwen3.5:4b` APAGOU um arquivo relevante do resumo — e a
#                         5 tok/s cada token de pensamento é caro. Com o template nativo é o
#                         `--reasoning-budget 0` que decide o `enable_thinking` da renderização;
#                         `-rea off` recusa o modo e fica como segunda tranca.
#   `--reasoning-format deepseek` FOI TENTADO E REVERTIDO em 2026-09-09, no arranjo com chatml:
#                         a ideia era mover as tags para `message.reasoning_content` e deixar o
#                         `content` limpo, e o efeito foi o CONTRÁRIO — o pensamento voltou
#                         INTEIRO ("Thinking Process: 1. Analyze the Request..."). A explicação
#                         provável era o próprio chatml: sem marcadores declarados o parser não
#                         acha o que extrair e ainda desarma o corte do budget. Com o template
#                         nativo essa premissa mudou, mas não há motivo para reintroduzir — o
#                         `content` já sai sem tag nenhuma. Se for tentar, meça os três juntos.
#   `--temp 0.7 --top-p 0.8 --top-k 20 --presence-penalty 1.5` .. recomendação da Unsloth
#                         para Qwen3.5 em modo NÃO-pensante. ESTA LINHA FALTAVA na primeira
#                         versão do perfil e o efeito apareceu na hora: sem ela valem os
#                         defaults do llama.cpp (`temp 0.8 / top_p 0.9 / top_k 40`), e o
#                         MESMO payload p50 produziu 1.305, 1.465, 1.702 e 2.257 tokens de
#                         saída em rodadas sucessivas. Compactação quer repetibilidade —
#                         resumo que cresce sozinho é o modo de falha que reprovou o
#                         `qwen3.5:4b`, e um sampler solto o imita de graça. O
#                         `Modelfile.qwen35-9b-compactacao` (removido em 2026-09-23, está no
#                         histórico do git) já trazia estes valores; foram
#                         esquecidos aqui, não descartados.
#
# === MEDIÇÃO AO VIVO DE 2026-09-10, E O QUE ELA MUDOU AQUI ========================
# Compactação real da sessão do 27B, iniciada 00:23:05, lida no
# `~/.local/share/llama-launcher/llama-server-compactor.log`:
#   prompt ......... 22.072 tokens (o perfil foi calibrado sobre 11.325 de mediana)
#   prefill ........ 869,48 s, com a taxa CAINDO de 46,3 para 25,4 tok/s
#   geração ........ 5,48 tok/s
#   total .......... ~18 min, dos quais o prefill é 82%
# Ou seja: o custo deste posto é ler o prompt, não escrever o resumo. Três flags entraram
# ou saíram por causa disso.
#
#   `--cache-ram` NÃO ENTROU, e a razão fica registrada porque a versão anterior deste bloco
#                         afirmava o contrário. O `--help` do binário do Ollama diz
#                         `--cache-ram N  set the maximum cache size in MiB (default: 8192)`:
#                         o cache de prompt JÁ ESTAVA LIGADO, com 8 GiB. O reprefill integral
#                         dos 22.072 tokens que motivou a investigação era a PRIMEIRA
#                         requisição de um servidor subido às 00:23:05 — cache frio, não flag
#                         ausente. A segunda compactação da mesma sessão deve reaproveitar o
#                         prefixo sem mudança nenhuma aqui, e é isso que vale medir antes de
#                         mexer no valor. Subir o teto para 16384 numa máquina com 14,6 GB
#                         disponíveis e 3,7 GB de swap em uso compraria risco sem evidência.
#                         Só faz sentido se o log mostrar snapshot de KV acima de 8 GiB.
#   `--parallel 1` ...... o log da subida dizia `n_slots = 4, n_ctx_slot = 32768,
#                         kv_unified = 'true'`: quatro slots para uma carga de uma requisição
#                         por vez. O perfil do `ud4xl` passa `--parallel 1`; este não passava.
#   `,ngram-mod` no `--spec-type` .. 2026-09-10, um passo depois do MTP. O flag aceita LISTA
#                         separada por vírgula, e compactação é o caso quase ideal para
#                         especulação por ngram: o template do OpenCode manda, literal,
#                         `Preserve exact file paths, symbols, commands, error strings, URLs,
#                         and identifiers when known`, então boa parte do resumo é cópia
#                         verbatim de trecho que JÁ ESTÁ no prompt. Ngram tira o rascunho do
#                         próprio prompt, sem custo de modelo, e soma ao MTP.
#                         A MEDIÇÃO DO `ud4xl` NESTE ARQUIVO É O ARGUMENTO: a aceitação do MTP
#                         cai quanto mais NOVO é o texto — 224/224 na reescrita de arquivo
#                         (cópia pesada) contra 196/246 em geração nova. Sumarização com citação
#                         obrigatória é trabalho de cópia, o regime bom.
#                         `ngram-mod` foi ESCOLHIDO SEM MEDIÇÃO — é palpite informado, não
#                         resultado. É a variante com comprimento de busca explícito
#                         (`--spec-ngram-mod-n-match`, default 24), a forma clássica de
#                         prompt-lookup. Alternativas para um A/B posterior, do `--help`:
#                         `ngram-simple`, `ngram-map-k`, `ngram-map-k4v`, `ngram-cache`. Se o
#                         ganho não aparecer, trocar a VARIANTE antes de desistir da ideia.
#                         E ao ler o log: aceitação de 1,00000 NÃO é elogio, é a assinatura de
#                         texto memorizado — a mesma armadilha que o bloco do `ud4xl` registra.
#   `--presence-penalty 1.5` -> `0.5`, mais `--repeat-penalty 1.05 --repeat-last-n 256` .. a
#                         penalidade de presença desincentiva token que já apareceu, numa tarefa
#                         cujo trabalho é reproduzir caminho, símbolo e string de erro EXATOS —
#                         ela briga com a regra do template citada acima. A justificativa
#                         anterior ("recomendação da Unsloth para Qwen3.5 em modo NÃO-pensante")
#                         é recomendação genérica de chat, não de sumarização. Candidata medida:
#                         a seção `Arquivos Relevantes` sai com 779 chars no 27B e 233 no 1.5B
#                         contra 1.174 do Haiku, p50 de 45 dias no `opencode.db`. E o bloco do
#                         `ud4xl` mede que a penalidade custa aceitação de especulação: 74,8%
#                         com ela contra ~80% na tabela sem — então baixá-la também ajuda o MTP.
#                         POR QUE 0,5 E NÃO 0,0, que era o pedido: o bloco do `ud4xl` neste
#                         arquivo registra que o LAÇO de saída repetida exigiu as DUAS pontas,
#                         "greedy no cliente + penalidade inerte no servidor". Zerar a
#                         penalidade restaura uma dessas duas condições de propósito. 0,5 mantém
#                         a penalidade ATIVA e corta dois terços da pressão sobre citação
#                         literal, e a guarda contra repetição que faltava passa a existir
#                         explicitamente com `--repeat-penalty/--repeat-last-n`, os mesmos
#                         valores do `ud4xl` — o compactor não declarava nenhum dos dois.
#                         O QUE NÃO SE PERDE: o comentário do sampler registra que ADICIONAR a
#                         linha inteira consertou a variação de tamanho de saída (1.305, 1.465,
#                         1.702, 2.257 tokens em rodadas sucessivas). Esse conserto vem de
#                         `temp/top-p/top-k`, que FICAM intactos.
#                         REVERTER é voltar `--presence-penalty` para 1.5. Se o resumo passar a
#                         se repetir entre ciclos, é isto, e o `checar-compactacao.py` pega pela
#                         similaridade.
#
# === ESPECULAÇÃO SAIU: MEDIDA E REPROVADA (2026-09-10, mesmo dia em que entrou) =========
# Os dois parágrafos abaixo (`--spec-type draft-mtp` e `,ngram-mod`) descrevem a decisão de
# LIGAR, com o raciocínio que a motivou. Ficam porque o raciocínio estava errado de um jeito
# específico e vale registrado. O flag hoje é `--spec-type none`.
#
# A compactação de 01:29 rodou com `draft-mtp,ngram-mod`, contra a de 00:23 sem nenhum dos
# dois. Mesmo modelo, mesma máquina, payload 5% maior:
#
#                       00:23 (sem)          01:29 (com)
#   prompt ..........   22.072 tokens        23.232
#   prefill .........   869,5 s / 25,4 t/s   817,6 s / 28,4 t/s
#   geração .........   745 tok / 5,48 t/s   805 tok / 1,83 t/s
#   TOTAL ...........   16,8 min             21,0 min
#
# Prefill 12% melhor — isso é `--parallel 1` e o KV f16, que FICAM. Geração 67% PIOR, e o
# total 25% pior. A linha que explica está no log:
#
#   draft acceptance = 0.30162 (409 accepted / 1356 generated), mean len = 2.05
#
# 30% de aceitação: 1.356 tokens de rascunho para aproveitar 409, ou seja 947 rascunhos de
# CPU jogados fora. O ARGUMENTO PARA LIGAR ESTAVA ERRADO, e o erro é de classificação: eu
# tratei sumarização como trabalho de CÓPIA, citando os 224/224 do `ud4xl` em reescrita de
# arquivo. Resumo não é cópia — é prosa condensada com alguns identificadores citados. A
# regra que o próprio bloco do `ud4xl` enuncia ("a aceitação cai quanto mais NOVO é o texto")
# já dava a resposta; eu pus a compactação no lado errado dela.
#
# FATOR SECUNDÁRIO, real mas menor: `load average` 19,6-27 num box de 20 núcleos e `tg_3s`
# oscilando de 0,59 a 10,84 t/s durante a geração, que é assinatura de disputa de CPU. Ele
# contribui e não explica sozinho — 30% de aceitação reprova por conta própria.
#
# O QUE FICA ABERTO: MTP SOZINHO, sem ngram, neste modelo em CPU, nunca foi medido. O log
# reporta aceitação AGREGADA, então separar exige uma flag por rodada. Se alguém tentar, o
# alvo a bater é 5,48 t/s de geração, não a taxa de prefill.
#
#   `--spec-type draft-mtp` .. o GGUF do Qwen3.5 CARREGA os pesos de Multi-Token Prediction e
#                         o servidor os descartava — o log da subida lista onze linhas
#                         `model has unused tensor blk.32.nextn.*`. O `ud4xl` ativa o mesmo
#                         caminho. Ataca a GERAÇÃO (os 5,48 tok/s), não o prefill, então o
#                         teto do ganho é os 18% que a geração custa.
#
# O QUE NÃO FOI MEXIDO, e por quê: `-t 10 --threads-batch 20`. Há disputa de CPU MEDIDA no
# mesmo instante — o compactor em 1836% e o `ud4xl` em 376%, ou seja 22,1 núcleos numa
# máquina de 20 (`nproc`) —, e ela é candidata real à taxa de prefill que decai. Mas baixar
# thread sem medir troca uma perda conhecida por outra desconhecida, e o número certo depende
# de quanto o `ud4xl` está servindo em paralelo. Fica como próximo passo COM medição, não
# como palpite junto de outras quatro mudanças.
#
# AS TRÊS ENTRARAM DE UMA VEZ, por decisão do operador. O custo disso é que um ganho (ou uma
# regressão) não fica atribuível a uma flag; se for preciso atribuir, o caminho é voltar ao
# commit anterior e reintroduzir uma por vez.
# === `--cache-ram 0` ENTROU, E O KV q8_0 FOI MEDIDO E REPROVADO — 2026-09-10 ===
# As duas decisões saem da mesma medição, então ficam juntas.
#
# `--cache-ram 0` .... o binário do Ollama liga o cache de prompt com 8192 MiB por
#                     default, e o bloco acima ("`--cache-ram` NÃO ENTROU") mandava
#                     MEDIR o reaproveitamento antes de mexer no valor. Medido:
#                     NÃO HÁ REAPROVEITAMENTO NENHUM. O `/slots` do :8010 devolve
#                     `n_prompt_tokens_cache: 0`, e as cinco compactações do
#                     `llama-server-compactor.log` prefillam o prompt INTEIRO —
#                     inclusive as três da mesma sessão `ses_f76c22fea…`, servidas
#                     pela mesma instância (tasks 0, 27 e 30: 22.076, 18.772 e
#                     21.602 tokens, todas com `prompt eval` do tamanho cheio).
#                     O motivo é do desenho do OpenCode, não do servidor: o pedido
#                     de compactação carrega os turnos que `SessionCompaction.select`
#                     escolhe, e essa janela DESLIZA — o prefixo comum a partir da
#                     posição zero muda a cada ciclo. Um cache que nunca acerta é só
#                     memória parada numa máquina cujo swap estava 99% cheio, então
#                     ele sai. `0` é o valor de desligar, documentado no `--help`.
#                     REVERTER é remover o flag (volta ao default de 8192). Se algum
#                     dia o `select` passar a mandar prefixo estável, o sinal é
#                     `n_prompt_tokens_cache` maior que zero no `/slots`.
#
# `-ctk q8_0 -ctv q8_0` .. NÃO ENTRA, e o `Modelfile.qwen35-9b-compactacao` que os
#                     documentava (removido em 2026-09-23) era RECEITA DO TAG DO OLLAMA,
#                     não deste perfil. Foram
#                     medidos aqui, com o mesmo prompt de 3.533 tokens e a máquina
#                     ociosa, num llama-server idêntico na :8012:
#                         KV f16  (hoje) ....... 45,31 tok/s de prefill, RSS 9,28 GB
#                         KV q8_0 .............. 35,63 tok/s de prefill, RSS 8,69 GB
#                     21% de prefill por 0,59 GB. Neste posto o prefill é 57-87% do
#                     relógio, então a troca é ruim por uma ordem de grandeza. A
#                     linha "prefill 12% melhor — isso é `--parallel 1` e o KV f16,
#                     que FICAM" do bloco de especulação continua valendo, e agora
#                     tem número próprio.
#                     ►► REFUTADO EM 2026-10-23: com o prefill na GPU o q8_0 não perde prefill
#                     (+3,5%) e ganha 55% de decode — bloco "KV `q8_0` ENTRA NO COMPACTOR". ◄◄
# === `-t 4 --threads-batch 4` NO COMPACTOR — BATERIA PAREADA DE 2026-09-10 =====
# FECHA a pendência que este arquivo deixou aberta em "O QUE NÃO FOI MEXIDO, e por quê:
# `-t 10 --threads-batch 20`", que pedia medição em vez de palpite. Foram duas baterias.
#
# BATERIA 1 — quanto custa COEXISTIR (bracket A B B A, temperatura equalizada <= 62 °C antes
# de cada ponto, sonda idêntica de ~12.925 tokens de prompt e 120 de resposta, prefixo único
# e cache de prompt desligado; nos pontos A o compactor fica FORA do ar, não só ocioso):
#
#   27B sozinho ................ prefill 315,0 tok/s | geração 6,56 tok/s
#   27B com compactor 10/20 .... prefill 225,3 tok/s | geração 0,75 tok/s
#   delta ...................... prefill -28,5%      | geração -88,5%
#
# A geração cai para UM OITAVO. Uma resposta de 500 tokens sai de 76 s para 11 min. O prefill
# perde 28,5%, compatível com disputa de banda; a geração é serial e paga latência de memória
# por token, então um segundo processo de 20 threads varrendo a RAM a atropela.
#
# BATERIA 2 — o que muda baixando a thread do compactor (6 pontos, A C D D C A, mesmo
# protocolo; o 9B subiu numa instância própria na :8012 para não tocar nesta configuração):
#
#                          geração do 27B    prefill do 9B
#   27B sozinho .......... 6,35 tok/s        —
#   compactor 10/20 ...... 0,78 tok/s        41,5 tok/s
#   compactor 4/4 ........ 5,06 tok/s        22,6 tok/s
#   delta 4/4 vs 10/20 ... +548,7%           -45,5%
#
# É A TROCA QUE ENTRA: o 27B volta a 80% da velocidade dele (5,06 de 6,35) enquanto o 9B
# perde 45,5% do prefill. O `-t 10 --threads-batch 20` veio da receita de
# ggml-org/llama.cpp#23262, medida no 9B ISOLADO — ela otimiza o compactor, e ninguém tinha
# medido o preço que ela cobra do 27B ao lado.
#
# ►► RESSALVA QUE ESTE BLOCO NÃO RESOLVE, e que é o próximo passo com medição: compactação
#    mais lenta ALONGA a espera bloqueante. Em 78% do tempo de compactação o 27B está ocioso
#    (medido cruzando os períodos ocupados dos dois servidores pelo relógio de parede), e
#    nesse regime dobrar a duração é perda pura — a concorrência que este ajuste recupera só
#    paga nos 22% (36 min no dia) em que os dois de fato computam. O ajuste é CERTO para a
#    fatia concorrente e DUVIDOSO para a bloqueante, e qual das duas domina depende de quanto
#    a sessão tem a fazer enquanto espera o resumo. Reverter é voltar a `10`/`20`. ◄◄
# === O RESUMO DO 9B CRESCE A CADA CICLO — OBSERVAÇÃO DE 2026-09-10 ============
# Medido no `opencode.db`, sequência de compactações por sessão (entrada -> saída em tokens):
#
#   ses_f76c22fea .. 22076->741   23236->801   18772->1053
#   ses_f7481506d .. 12870->1270  26063->1707  26263->2432  21378->2442
#
# A ENTRADA não cresce — o gatilho a limita. A SAÍDA cresce de forma monotônica nas DUAS
# sessões, até saturar em ~2.440 tokens. E foi no par saturado que apareceu a similaridade
# 0,993 que motivou a reversão da penalidade, logo abaixo.
#
# CUSTO: a geração é ~metade do tempo de compactação e roda a 3,6 tok/s no 9B. Um resumo que
# vai de 741 para 2.442 tokens leva essa metade de ~205 s para ~675 s. Dentro da MESMA sessão
# a terceira compactação custa três vezes a primeira sem que a entrada tenha crescido — e o
# `-t 4` que entrou hoje multiplica justamente essas, que são as mais caras.
#
# LEITURA: o modelo parece COPIAR o resumo anterior e acrescentar, em vez de resumir de novo.
# Se for isso, a penalidade de presença em 1.5 ataca as duas coisas de uma vez, porque
# penalizar token já presente é desincentivar exatamente essa cópia.
#
# PREVISÃO REGISTRADA PARA SER FALSIFICADA: o próximo resumo tem de sair ABAIXO de 2.442
# tokens e com similaridade bem abaixo de 0,98 contra o anterior da mesma sessão. Se sair em
# ~2.400 e repetir, a penalidade NÃO era a causa e o suspeito passa a ser como o OpenCode
# monta o pedido de compactação — fora do alcance dos flags deste arquivo.
#
# === `--presence-penalty` VOLTA A 1.5 — O CRITÉRIO DE REVERSÃO FOI ATINGIDO, 2026-09-10 ==
# ►► ESTE BLOCO ESTÁ SUPERADO — LEIA O FATORIAL DE 2026-09-11 ANTES DE AGIR POR ELE. O flag
#    em produção é `--presence-penalty 0.0`, e isso NÃO é esquecimento: o fatorial 2x2 de
#    11/09 (15 amostras, payload p50 real) escolheu `temp 0.2` + `presence 0.0` e falsificou
#    a premissa daqui — em 6 amostras SEM a penalidade a similaridade máxima contra o resumo
#    anterior foi 0,083, e a cópia histórica de 0,993 aconteceu com a penalidade LIGADA em
#    1,5. Ou seja ela nunca preveniu o que este bloco diz que ela previne. Título mantido
#    como registro do que se acreditava; a decisão vigente é a de 11/09.
#
#    O QUE MUDOU DEPOIS, e é o que mantém o assunto ABERTO (auditoria de 2026-09-16): a cópia
#    continua acontecendo com `presence 0.0`. `checar-compactacao.py 7` acusa `sha REPETIDO
#    c6fcd57ddb46` (30 turnos no meio) em `ses_f638ecc70…`, de 13/09, e `sha REPETIDO
#    433b68101547` (51 turnos no meio) em `ses_f5a305e65…`, de 15-16/09 — as duas DEPOIS do
#    fatorial. Então o sampler não é a alavanca em nenhuma das duas pontas: nem 1,5 impediu,
#    nem 0,0 causou. O suspeito que sobra é o que o próprio bloco de 11/09 nomeia — a
#    ENTRADA, a FREQUÊNCIA da compactação, ou como o OpenCode monta o pedido (o
#    `<prior-summary>` entra no prompt e o modelo o reproduz). Medir isso é a próxima
#    bateria; trocar o flag de novo seria repetir experimento já feito. ◄◄
#
#    ATUALIZAÇÃO 2026-10-01 (noite) — SUSPEITO NOVO: o plugin `@tarquinen/opencode-dcp`, que
#    podava o contexto e saiu em 01/10 00:28 por outro motivo (commit anterior). O request da
#    cópia de `ses_f0cc6d68` (30/09 20:09, sha idêntico com 52 turnos e 66k chars de conversa
#    nova no meio) foi reenviado SEM o dcp, n=4, e não copiou nenhuma vez (similaridade
#    0,25–0,78) — como já não tinha copiado a cópia de 30/09 nas 8 gerações da manhã. No banco:
#    4 cópias >= 0,98 em 38 compactações com o dcp ativo (29/09–01/10), 0 em 12 depois. n
#    pequeno, não é prova; `checar-compactacao.py` confirma ou derruba conforme a janela andar.
#    Instrução anticópia no prompt (`output.context`) foi medida no mesmo request e NÃO entra:
#    0/4 cópias com ou sem ela, e com ela o resumo carregou MENOS fatos novos
#    (`docs/replay-copia-compactor-20261001.*`).
# O bloco que baixou 1.5 -> 0.5 escreveu o próprio gatilho de volta: "REVERTER é voltar
# `--presence-penalty` para 1.5. Se o resumo passar a se repetir entre ciclos, é isto, e o
# `checar-compactacao.py` pega pela similaridade." Pegou.
#
# O ACHADO, na sessão `ses_f7481506d` (`--agent typescript`, 27B, compactando no 9B). Pares
# consecutivos de resumo, por SequenceMatcher sobre o texto:
#
#   12:28 -> 14:28 .. similaridade 0,840   (4.417 -> 5.800 chars)
#   14:28 -> 15:27 .. similaridade 0,770   (5.800 -> 7.732 chars)
#   15:27 -> 16:34 .. similaridade 0,993   (7.732 -> 7.759 chars)  <-- 70 turnos no meio
#
# Dois resumos praticamente idênticos com 70 turnos de trabalho entre eles: o segundo não
# resumiu o que aconteceu, reproduziu o anterior. É a falha nº 2 do `checar-compactacao.py`
# (cópia disfarçada), e o veredito dele hoje reprova o modelo EM USO.
#
# A escalada de tamanho na coluna da direita é o mesmo sintoma visto de outro ângulo: o resumo
# cresce a cada ciclo até saturar em ~2.440 tokens e depois se repete.
#
# O QUE NÃO VOLTA JUNTO: `--repeat-penalty 1.05 --repeat-last-n 256` FICAM. Eles entraram no
# mesmo commit mas são a guarda explícita contra repetição que o compactor não tinha, e o
# bloco original registra que o laço de saída repetida exigia as DUAS pontas para acontecer.
# Tirar a guarda junto com a penalidade seria desfazer a parte boa da mudança.
#
# CUSTO ACEITO, que o bloco anterior media: com 1.5 a penalidade briga com citação literal —
# a seção `Arquivos Relevantes` sai menor. Um resumo com menos caminho literal é pior que um
# resumo completo, mas é MUITO melhor que um resumo que repete o anterior e perde 70 turnos.
# === PERFIL `compactor`: O QUE JÁ FOI MEDIDO E REPROVADO — ÍNDICE, 2026-09-10 =====
# Este arquivo tem ~1.600 linhas e cada decisão mora num bloco próprio. Esta é a lista curta
# do que NÃO adianta reabrir sem trazer condição nova, para que a próxima sessão não gaste a
# noite remedindo. Cada linha diz o veredito e onde está a medição.
#
#   `--spec-type draft-mtp,ngram-mod` .. aceitação de rascunho 0,30, geração 67% PIOR, total
#       25% pior. Resumo é prosa nova, não cópia. O "MTP sozinho" que ficou ABERTO aqui foi
#       medido em 22/09 e reprovado — ver a entrada `--spec-type draft-mtp` SOZINHO abaixo.
#       (bloco "Os dois parágrafos abaixo")
#   `-ctk q8_0 -ctv q8_0` .............. -21% de prefill por 0,59 GB de RAM, num posto em que
#       o prefill é 57-87% do relógio. (bloco "`--cache-ram 0` ENTROU")
#       ►► SAIU DA LISTA em 2026-10-23: em produção, decode +55% com prefill na GPU — bloco
#       "KV `q8_0` ENTRA NO COMPACTOR". ◄◄
#   `--cache-ram` > 0 e `--cache-reuse` . `cache_reuse is not supported by this context` na
#       carga do 9B — medido, não deduzido. Sem KV shifting não há reuso de prefixo
#       deslocado. (bloco "O CACHE DE PROMPT FICA FORA")
#   `-t 10 --threads-batch 20` FIXO .... derruba a geração do 27B em 88,5% quando os dois
#       computam. Hoje é CONDICIONAL, não fixo. (bloco "THREAD DO COMPACTADOR")
#   sampler do compactor ............. `temp 0.2` + `presence-penalty 0.0` ENTRARAM em
#       11/09. Nenhum sampler encurta o resumo (a config antiga tinha a MENOR mediana);
#       temperatura controla PROFUNDIDADE, não tamanho. (bloco "SAMPLER DO COMPACTOR")
#   `renice 19` no compactor ......... mediana do 27B 1,80 -> 1,88 tok/s, ou seja NADA,
#       com o `nice` comprovadamente aplicado. Terceira e última tentativa de fazer o
#       compactor ceder por escalonamento. (bloco "`renice` NO COMPACTOR")
#   `--poll 0` + `--prio -1` .......... `--prio` é INERTE neste binário (nice=0 nas 42
#       threads, conferido em produção); `--poll 0` custa -33,5% de prefill e -40,8% de
#       geração no compactor e NÃO protege o 27B (1,02 contra 1,10 e 1,89 contra 2,10
#       nas sondas pareadas). (bloco "`--poll 0` E `--prio -1` NO COMPACTOR")
#   `--spec-type draft-mtp` SOZINHO ... MEDIDO em 22/09 e REPROVADO, fechando a última
#       pendência de flag deste posto. O índice dizia "ABERTO: MTP sozinho, sem ngram, nunca
#       medido — alvo a bater 5,48 tok/s de geração". Bancada na :8012, payload REAL de
#       compactação (p50 do `montar_payload.py`, 5.029 tokens de prompt), `n_predict 400` com
#       `ignore_eos` para os dois braços gerarem o mesmo tanto, ordem A B B A:
#         `none` ........ 6,04 e 8,25 tok/s de geração (27B ocioso nos dois)
#         `draft-mtp` ... 0,88 tok/s (27B ocioso) e 0,65 (com o 27B computando)
#       Sete a dez vezes MAIS LENTO, não mais rápido, e o prefill não mudou (40-41 tok/s nos
#       dois braços, o controle que diz que a máquina era a mesma). Não é falta de suporte: o
#       GGUF TEM cabeça MTP (`blk.32.nextn.*` aparece na carga), o servidor sobe e gera. O que
#       não paga é a aritmética em CPU pura — verificar os tokens especulados custa um passo
#       cheio do modelo denso, e sem a banda ociosa que a GPU tem esse passo extra é puro
#       prejuízo. Isto ENCERRA a especulação neste posto: `draft-mtp,ngram-mod` já tinha sido
#       reprovado em 10/09, e agora o MTP sozinho também. Refazer:
#       `bin/bench-compactacao/bateria-mtp.py` (log em `~/.local/share/llama-launcher/`).
#   `taskset -c 0-11` (P-cores) ....... MEDIDO em 22/09 e REPROVADO, fechando a pendência que
#       o `bin/amostra-nucleos-compactor.sh` abriu em 10/09. Bancada na :8012, prompt fixo de
#       9.268 tokens com `n_predict 1`, ordem A B B A, 4 pontos por braço, 27B computando nos
#       oito: sem afinidade 30,65 · 31,96 · 36,14 · 33,97 (mediana 33,0 tok/s); preso aos
#       P-cores 24,51 · 26,91 · 28,24 · 28,33 (mediana 27,6). Os intervalos não se tocam — o
#       pior ponto SEM afinidade bate o melhor COM. A leitura: `--threads-batch 20` pede 20
#       threads e `0-11` oferece 12 lógicas em 6 núcleos físicos; o que o P-core ganha em
#       relógio, o prefill perde em paralelismo. Refazer: `bin/bench-compactacao/bateria-pcore.py`.
#   teto de saída do resumo ............ mora no `opencode.jsonc`, não aqui: `limit.output`
#       baixado para 1792 e revertido no mesmo dia, porque corta no meio os resumos de 2.432
#       e 2.442 tokens — perda invisível de contexto. Se a geração precisar encolher, o
#       caminho é a ENTRADA ou outro modelo.
#
# O que sobra, e é onde a próxima medição rende: a ENTRADA do pedido de compactação e a
# FREQUÊNCIA das compactações. As duas são do cliente, não deste arquivo.
#
# === E A FREQUÊNCIA APONTA PARA O LADO CONTRÁRIO DO ÓBVIO — 2026-09-22 ============
# A linha acima ficou anos-luz de dizer PARA QUE LADO mexer, e a leitura natural ("compactar
# mais cedo, com menos entrada") está ERRADA. A conta, sobre as 25 últimas compactações do
# `llama-server-compactor.log` (entrada, prefill, saída, geração, total):
#
#   mediana: entrada 18.664 tok | prefill 58% do relógio | saída 1.416 tok a 2,63 tok/s
#            total 1.192 s
#
# A GERAÇÃO É CUSTO FIXO POR COMPACTAÇÃO: 1.416 tokens a 2,63 tok/s são ~538 s, e esse número
# não cai quando a entrada cai — o resumo tem as mesmas seções para preencher. O prefill, sim,
# é proporcional à entrada (~565 s para 18,6k a 33 tok/s).
#
# LOGO, dobrar a frequência (metade da entrada por compactação) mantém o prefill TOTAL quase
# igual — os mesmos tokens são lidos uma vez cada, mais o resumo anterior reprefillado em cada
# ciclo — e DOBRA a geração: +538 s por compactação extra, ~+45% de relógio no total. Fatiar
# piora. O sentido certo é o inverso: menos compactações, cada uma maior, até o limite da
# janela.
#
# O QUE ISSO TORNA ACIONÁVEL, e é do `opencode.jsonc`, não deste arquivo: a janela ÚTIL por
# ciclo é o gatilho (~43.808 tokens) menos o PREFIXO do agente, que foi medido em 15.018
# tokens num turno trivial da via `typescript`. Os prompts de `typescript` (9.304 chars) e
# `python` (8.153) são a maior parcela disso. Cada 4k de prompt cortado devolve 4k de janela
# útil por ciclo, ou seja ~15% menos compactações na mesma sessão — e encolhe junto a config
# resolvida, que vive perto do teto de pipe de 65.536 bytes. NÃO é corte cego: cada parágrafo
# daqueles prompts tem medição atrás. É trabalho de revisar texto, com ganho quantificado.
# === O CACHE DE PROMPT FICA FORA, E AGORA POR MEDIÇÃO NO 9B — 2026-09-10 ==========
# O bloco `--cache-ram 0` acima mediu `n_prompt_tokens_cache: 0` e atribuiu a causa ao
# OpenCode (a janela do `SessionCompaction.select` DESLIZA, então o prefixo comum a partir da
# posição zero muda a cada ciclo). Ficava uma brecha: aquela medição rodou SEM
# `--cache-reuse`, que é o flag desenhado para exatamente esse caso — reaproveitar PEDAÇOS do
# KV deslocando-os. Sem ele, o servidor só reaproveita prefixo a partir da posição zero, então
# a medição era zero POR CONSTRUÇÃO.
#
# TESTADO HOJE, e a brecha FECHOU: com `--cache-ram 2048 --cache-reuse 256` o compactador sobe
# e o log diz, na carga do modelo:
#
#   W srv load_model: cache_reuse is not supported by this context, it will be disabled
#
# É a MESMA linha que o bloco "BECOS SEM SAÍDA JÁ TESTADOS" registrou para o `ud4xl` em
# 2026-08-18, e a razão é a mesma: reuso por KV shifting pressupõe cache atencional
# deslocável, e o estado recorrente não desliza. O que este teste acrescenta é que a
# limitação NÃO era só do Qwen3.8 — vale também para o Qwen3.5-9B deste perfil, e isso não
# era dedutível do bloco antigo: a conclusão de lá era sobre OUTRO modelo.
#
# CONSEQUÊNCIA, e é o que fecha o assunto: os 71% do relógio que o prefill custa (632,61 s de
# 888,03 s na rodada cronometrada das 23:22) NÃO são atacáveis por cache neste par de
# modelo e binário. Quem quiser esses 71% tem de mexer no CLIENTE — mandar menos entrada, ou
# mandar prefixo estável — e nenhum flag deste arquivo alcança isso. As duas flags saíram; o
# perfil volta a `--cache-ram 0`.
#
# O QUE REABRIRIA: um build em que o `cache_reuse` não seja recusado na carga. O sinal é a
# ausência daquela linha W no log da subida — é conferível em 10 s, sem bateria.
# === SAMPLER DO COMPACTOR: `temp 0.2` E `presence-penalty 0.0` — 2026-09-11 =====
# FATORIAL 2x2 completo, 15 amostras, payload p50 REAL do `opencode.db` (5.311 tokens de
# prompt) montado pelo `bin/bench-compactacao/montar_payload.py`, instância própria na :8012,
# threads 10/20, prompt FIXO no de produção (template + a exigência do
# `plugin/resumo-com-conteudo.ts`), 3 amostras por célula:
#
#   temp  presence   saída med   amplitude   seção `Arquivos` med   tempo med
#   0,7   1,5 (era)     1.377       1,58x            621 chars        222,7 s
#   0,2   1,5           1.484       1,44x            850 chars        202,9 s
#   0,7   0,0           1.696       4,50x            602 chars        299,9 s
#   0,2   0,0  ◄entra   2.136       1,61x          1.118 chars        240,3 s
#
# TRÊS LEITURAS, e a primeira é a que fecha um assunto inteiro:
#
# 1. NADA AQUI ENCURTA O RESUMO. A configuração ANTIGA tem a MENOR mediana das quatro. No
#    mesmo dia uma instrução explícita de brevidade também falhou (ver o bloco do
#    `plugin/tamanho-resumo.ts`, que foi desligado por isso). São TRÊS alavancas testadas —
#    prompt, temperatura, penalidade — e as três falharam. Quem voltar atrás do tamanho da
#    geração deve ir para a ENTRADA, para a FREQUÊNCIA de compactação ou para outro modelo;
#    não gaste bateria de novo em sampler nem em prompt.
#
# 2. A TEMPERATURA NÃO CONTROLA TAMANHO, CONTROLA PROFUNDIDADE. As duas células a 0,2 batem
#    as duas a 0,7 na seção `Arquivos Relevantes`, sem exceção. É o efeito mais limpo do
#    fatorial, e é a seção que existe para evitar releitura.
#
# 3. A PENALIDADE SÓ IMPORTA ACOMPANHADA. A 0,7, tirá-la não faz nada pela seção (602 contra
#    621) e ESTOURA a dispersão para 4,50x, com uma amostra de 5.286 tokens em 626,9 s. A
#    0,2, tirá-la leva a seção de 850 para 1.118 mantendo a dispersão em 1,61x. `presence-
#    penalty 0.0` sozinho é ruim; com `temp 0.2` é o melhor ponto medido.
#
# E A PENALIDADE NÃO ESTAVA COMPRANDO O QUE SE SUPUNHA: em 6 amostras sem ela a similaridade
# máxima com o resumo anterior foi 0,083 — nenhuma cópia. A cópia histórica de 0,993 aconteceu
# com a penalidade LIGADA em 1,5, então ela nunca preveniu aquilo. Nenhuma seção faltou em
# nenhuma das 15 amostras, em nenhuma célula.
#
# O QUE A TROCA CUSTA, dito por inteiro: +55% de tokens de saída (1.377 -> 2.136) e +17,6 s
# por compactação (222,7 -> 240,3). O que compra: +80% de evidência na seção que evita
# releitura (621 -> 1.118 chars). A conta que decide é a de vocês mesmos — perder um fato ali
# custa um ciclo INTEIRO de releitura, muito mais que 17 s. Se a premissa mudar, a troca muda.
#
# n=3 POR CÉLULA. O efeito da temperatura sobre a seção é consistente em 6 de 6 amostras e é
# no que confio; o de +55% na saída é mediana de 3 contra 3 e pode ser menor do que parece.
#
# REVERTER: `--temp 0.7` e `--presence-penalty 1.5` no `compactor_args()`. O estado anterior
# está em `llama-launcher.sh.bak-antes-sampler-compactor-20260911`.
#
# ►► O PERFIL NÃO ESTÁ DORMENTE — o bloco anterior (commit anterior, 2026-09-11) dizia que
#    sim e ESTAVA ERRADO. Ele afirmava que "NADA na configuração roteia compactação para cá"
#    tendo olhado só o `opencode.jsonc`, onde de fato as duas ocorrências de
#    `compactor/qwen35-9b` são comentário e o `agent.compaction` global é
#    `anthropic/claude-haiku-4-5`. Quem roteia é o `bin/opencode`, que não é config e por isso
#    escapou da conferência: quando `_COMPACTA_NO_9B=1` ele exporta
#    `OPENCODE_CONFIG_CONTENT='{"agent":{"compaction":{"model":"compactor/qwen35-9b-q4km"}}}'`, e
#    `OPENCODE_CONFIG_CONTENT` entra na config resolvida por cima do arquivo. A condição é
#    lançamento SEM `--work`/`--personal`, sem `-m`, com o agente primário em
#    `_AGENTES_DO_LOCAL` (`build dotnet python typescript`) — ou seja o `opencode` puro, que é
#    o lançamento mais comum desta máquina. Reproduzível com o wrapper em seco:
#    `opencode --agent typescript` imprime esse literal.
#
#    E AS 12 COMPACTAÇÕES DO BANCO SÃO TRÁFEGO REAL, não uma janela de experimentação. Lidas
#    em 2026-09-11 pelo `session_id`, elas vêm de SEIS sessões de trabalho distintas, todas no
#    27B local e todas em agente da lista acima: `typescript` com 203, 259, 38 e 59 turnos, e
#    `python` com 46 e 51. Nenhuma é bancada — bancada não acumula 259 turnos.
#
#    O QUE SOBREVIVE do bloco errado: o servidor da :8010 realmente sobe em sessão que NÃO vai
#    usá-lo, porque o plugin o levanta quando o agente `compaction` aparece, seja qual for o
#    modelo. Subir não é usar, e essa parte continua valendo. ◄◄
#
# COMO CONFERIR QUE VALEU: `python3 ~/.config/opencode/checar-compactacao.py 7` para qualidade,
# e o tamanho da seção `Arquivos Relevantes` nas compactações reais do `opencode.db`. Se a
# seção NÃO crescer em produção como cresceu na bancada, a troca não se pagou e deve voltar.
# Este critério é CONFERÍVEL — era o texto original, e um commit anterior o afrouxou apoiado na
# premissa errada de que não havia tráfego para medir.
# === `renice` NO COMPACTOR: MEDIDO E REPROVADO — 2026-09-11 =====================
# FECHA o "O QUE REABRIRIA" que o bloco do `--poll 0` deixou aberto no mesmo dia. Lá ficou
# escrito que `renice` era o mecanismo que o `--prio` promete e não entrega, e que ele NÃO
# tinha sido medido. Foi medido. Não paga.
#
# CONDIÇÃO, e ela é melhor que a da bateria de coexistência da tarde: ZERO sessões OpenCode
# abertas, então o 27B ficou ocioso exceto pela sonda. A sonda é de 120 tokens na :8009, com a
# geração medida por delta do `/metrics` (exclui prefill). Duas sondas por célula, e o script
# conferiu no log que o compactor seguia ATIVO durante as duas — a armadilha que estragou a
# terceira sonda da bateria anterior.
#
#   condição                            sonda 1     sonda 2     mediana
#   27B sozinho, sem compactor          6,04        5,40        5,72 tok/s
#   compactor, prioridade padrão        1,13        2,47        1,80 tok/s
#   compactor com `nice 19`             1,08        2,68        1,88 tok/s
#
# Uma sonda para cada lado, mediana praticamente igual. O `renice` NÃO devolve nada ao 27B.
#
# O `nice` PEGOU, diferente do `--prio -1`: o log da célula imprime `nice aplicado: 19`, lido
# de `/proc/<pid>/stat`. Então isto não é o flag inerte de novo — é o mecanismo funcionando e
# não produzindo efeito.
#
# POR QUE, e é a MESMA causa raiz de tudo que falhou hoje: o colapso do 27B é de BANDA e
# latência de memória. `nice` redistribui NÚCLEO. Enquanto o compactor estiver varrendo a RAM,
# ele atrapalha o 27B mesmo com prioridade mínima, porque a fila que importa não é a do
# escalonador. É a mesma explicação que reprovou o `--poll 0` no bloco acima.
#
# A DIFERENÇA ENTRE AS DUAS SONDAS (1,1 contra 2,5) tem causa conhecida e NÃO é ruído puro: a
# primeira pega o compactor em PREFILL, que usa as 20 threads de `--threads-batch`, e a
# segunda pega em GERAÇÃO, que usa as 10 de `-t`. São cargas diferentes. Quem repetir isto
# deve parear sonda com sonda na mesma posição, nunca comparar médias entre células.
#
# ►► O QUE ISTO FECHA, e é a conclusão que vale mais que o experimento: `--poll 0`, `--prio -1`
#    e `renice` foram as três tentativas de fazer o compactor CEDER ao 27B. As três falharam,
#    e pela mesma razão. A coexistência dos dois em CPU não é ajustável por escalonamento.
#    Quem quiser os dois rodando juntos sem colapso tem de tirar um deles da RAM — GPU, outra
#    máquina — ou não rodá-los juntos, que é o que o ciclo SOB DEMANDA já faz. Não abra
#    tentativa nº 4 nesta direção sem uma condição materialmente nova. ◄◄
# === `--poll 0` E `--prio -1` NO COMPACTOR: MEDIDOS E REPROVADOS — 2026-09-11 ==
# FECHA a saída que o bloco "THREAD DO COMPACTADOR" logo abaixo deixa implícita ao descrever
# o dilema entre `10/20` e `4/4`: se a escolha de thread é tirada UMA vez na subida e nunca
# reavalia, o caminho natural seria deixar o compactor com as 20 threads e fazê-lo CEDER por
# outro mecanismo. As duas flags que prometiam isso entraram, foram medidas e saíram.
#
# O `--prio -1` É INERTE NESTE BINÁRIO, e isso vem antes de qualquer número. O parser do
# `llama-server` do Ollama ACEITA a flag — com `--prio -1` ele passa da linha de comando e só
# falha na carga do modelo, então não há erro para avisar. Mas o efeito não existe: medido em
# `/proc/<pid>/task/<tid>/stat`, campo 19, as 42 threads do processo ficam com `nice=0`,
# idêntico ao ponto sem a flag. Conferido nas DUAS instâncias, a da bateria e o compactor de
# produção na 8010, que chegou a rodar com a flag antes da reversão. Quem quiser testar a
# ideia de prioridade tem de usar `renice`, não esta flag. Consequência para o que vem
# abaixo: a bateria mede o `--poll 0` SOZINHO.
#
# BATERIA DO COMPACTOR — bracket A B B A, payload p50 REAL do `opencode.db` montado pelo
# `bin/bench-compactacao/montar_payload.py` (5.174 tokens de prompt), instância própria na
# :8012 para não tocar neste perfil, threads fixas em `10/20`, só o `poll` variando:
#
#                                    27B          prefill 9B   geração 9B
#   compactação real das 14:17 ..... ocioso       45,81 tok/s   8,00 tok/s  (poll 50, produção)
#   A1  poll 50 .................... computando   33,81         3,95
#   A2  poll 50 .................... computando   35,60         5,39
#   B1  poll 0 ..................... ocioso       30,45         4,74
#
# O ponto B2 (`poll 0`) foi morto pelo supervisor por pressão de RAM com 42% do prefill feito,
# a 33,34 tok/s: o compactor da 8010 subiu sozinho no meio da bateria e a máquina ficou com
# DOIS 9B residentes. O parcial que sobrou concorda com o B1. Quem repetir esta bateria deve
# PARAR o compactor de produção antes (`POST /stop/compactor`) e conferir, ao fim de cada
# ponto, que o plugin não o trouxe de volta no meio da rodada.
#
# A LEITURA, e ela não depende do ponto perdido: o `poll 0` com o 27B OCIOSO (30,45) fica
# ABAIXO do `poll 50` com o 27B COMPUTANDO (33,81 e 35,60). Contra a rodada de produção, que é
# o par legítimo por ter o 27B ocioso dos dois lados, o custo é -33,5% de prefill (30,45 contra
# 45,81) e -40,8% de geração (4,74 contra 8,00).
#
# POR QUE, e é isto que generaliza para outros perfis `-ngl 0`: sem GPU todo o grafo roda em
# thread de CPU, e `--poll 0` manda a thread DORMIR entre nós do grafo em vez de girar. Um 9B
# denso tem centenas de nós por token, então a latência de acordar é paga centenas de vezes
# por token. Daí a geração, que é um grafo pequeno por token, perder MAIS que o prefill, que
# amortiza o mesmo custo sobre lotes de 2.048.
#
# COEXISTÊNCIA — é a pergunta que motivava a flag, e a resposta é NÃO. Sonda de 120 tokens na
# :8009 com a geração medida por delta do `/metrics` (exclui o prefill), com o compactor no ar:
#
#   27B sem compactor ............ 4,78 e 4,53 tok/s
#   27B com compactor poll 50 .... 1,10 · 2,10 · 2,53 tok/s
#   27B com compactor poll 0 ..... 1,02 · 1,89 · (3,27 DESCARTADA, ver abaixo)
#
# A TERCEIRA SONDA DO `poll 0` NÃO É MEDIDA DE COEXISTÊNCIA e fica registrada só para quem
# reencontrar o número cru: reconstruída a linha do tempo pelo log do servidor, o compactor
# daquele ponto liberou o slot aos 412,3 s e a sonda rodou de 386 s a 664 s — 26 s dos 278 s
# com o compactor no ar. Os 3,27 tok/s são quase a base sem compactor, e é isso que eles são.
# No ponto `poll 50` as três sondas cabem inteiras na janela ativa, que liberou aos 436,4 s.
# A armadilha é estrutural do arranjo: o compactor termina quando termina, e com `--temp 0.7`
# o tamanho do resumo varia (1.335 tokens no `poll 50`, 1.058 no `poll 0`), então a janela
# ativa muda de duração entre pontos. Quem repetir isto deve ancorar cada sonda no `release`
# do log em vez de contar sondas.
#
# As sondas válidas atravessam as DUAS fases do compactor, prefill e geração, que carregam a
# máquina de formas diferentes — é daí que vem a dispersão dentro de um mesmo ponto, e é por
# isso que a média entre fases não significa nada aqui. O que compara é sonda contra sonda na
# mesma posição: 1,10 contra 1,02 na primeira, 2,10 contra 1,89 na segunda. Nas duas o `poll 0`
# fica ABAIXO. Ele não devolve nada ao 27B.
#
# E ISSO É CONSISTENTE com o diagnóstico da bateria 1: o colapso da geração do 27B é de BANDA e
# latência de memória, não de disputa por núcleo. Fazer a thread do compactor dormir libera
# núcleo, que não era o recurso escasso. Foi por isso que a flag não pagou de nenhum dos lados.
#
# VEREDITO: as duas saíram e o `compactor_args()` voltou byte a byte ao que era. O estado COM
# as flags está em `llama-launcher.sh.bak-antes-poll-prio-20260911`, caso alguém queira refazer.
#
# O QUE REABRIRIA: `renice` no processo do compactor, que é o mecanismo que o `--prio` promete e
# não entrega. Ele NÃO foi medido, e a dúvida honesta é se paga: prioridade de escalonador
# também redistribui NÚCLEO, e a medição acima diz que núcleo não é o gargalo. Para montá-lo,
# copie o laço de sondas desta medição e aplique `renice -n 19` em cada thread do compactor
# depois que ele entra em regime, comparando contra os mesmos 1,10 tok/s de `poll 50`.
# === THREAD DO COMPACTADOR: CONDICIONAL À CONCORRÊNCIA — 2026-09-10 ===========
# FECHA a ressalva que o bloco `-t 4 --threads-batch 4` deixou escrita: "o ajuste é CERTO
# para a fatia concorrente e DUVIDOSO para a bloqueante, e qual das duas domina depende de
# quanto a sessão tem a fazer enquanto espera o resumo".
#
# A RODADA QUE DECIDIU (23:22:54 -> 23:37:53, uma compactação inteira cronometrada, em
# `~/.config/opencode/docs/monitoramento-ud4xl-20260910.md`):
#
#   prefill .......... 632,61 s / 12.540 tokens = 19,82 tok/s   (71% do relógio)
#   geração .......... 255,42 s /  1.025 tokens =  4,01 tok/s   (29%)
#   total ............ 888,03 s, parede do cliente 14 min 59 s
#   o 27B ............ `is_processing: false` a rodada inteira, 0,0% de CPU em três
#                      amostras, volta a processar no segundo seguinte ao `release`
#   concorrência ..... UMA sessão do OpenCode viva, ZERO conexões na :8009
#
# A fatia bloqueante foi 100% (a bateria mediu 78% ao longo de um dia). Nesse regime o
# `4/4` não tinha o que proteger e cobrou o prefill lento no caminho que a sessão esperava:
# pelos números da bateria 2 (4/4 = 22,6 tok/s, 10/20 = 41,5), os mesmos 12.540 tokens
# sairiam em ~302 s contra os 632 s medidos — ~5 min 30 s dos 15 min.
#
# O QUE ESTA FUNÇÃO FAZ: decide no INSTANTE DA SUBIDA, que é quando `compactor_args` roda.
# Sem outra sessão e sem ninguém conectado à :8009, usa `10/20`; em qualquer outro caso,
# ou se a sonda falhar, usa `4/4`. Trocar um fixo por outro fixo seria errado na direção
# oposta: a bateria 1 mede a geração do 27B caindo 88,5% com `10/20` ao lado dela.
#
# POR QUE ESTAS SONDAS: `pgrep -cx opencode` conta sessões (é `-x` sobre o comm, não `-f`
# — ver o aviso de auto-match na linha ~1043; e `pgrep -c` JÁ imprime `0` quando não acha
# nada, embora saia com status 1, então um `|| echo 0` atrás dele imprime DUAS linhas e quebra
# o log). Zero ou uma sessão é o caso sem disputa: com uma, quem poderia disputar é a própria
# sessão que pediu o resumo, e ela está BLOQUEADA esperando por ele. O `is_processing`
# da :8009 cobre o resto: ela não atende só o OpenCode, e o flag mede o
# fato (o 27B está calculando AGORA) em vez da possibilidade. Contar conexão estabelecida
# seria a sonda errada — um cliente ocioso segura conexão sem disputar CPU. Ela continua no
# log, como diagnóstico, para quem for reabrir a regra.
#
# VIÉS CONHECIDO, e é por isso que a escolha vai para o log: se a subida pegar a cauda do
# turno anterior do próprio chamador, o `is_processing` vem `true` e a regra cai para `4/4`
# sem precisar. Isso erra para o lado seguro. O sinal de que está acontecendo é o log dizer
# `sessoes=1 slot=true` nas subidas, e aí a correção é esperar o slot esvaziar, não afrouxar.
#
# RISCO ACEITO: uma segunda sessão que comece a calcular NO MEIO da compactação pega o `10/20`
# e paga os 88,5% da bateria 1 até o resumo sair. A decisão é tirada uma vez, na subida, e a
# compactação dura 10-15 min. Em 30 dias a máquina teve uma sessão de cada vez na quase
# totalidade do tempo; se isso mudar, a regra tem de passar a reavaliar durante a rodada.
#
# REVERTER: `COMPACTOR_THREADS="4 4"` no ambiente do serviço, ou apagar esta função e
# voltar os literais em `compactor_args`. A EDIÇÃO SÓ ENTRA EM VIGOR com
# `systemctl --user restart llama-launcher.service` — o daemon tem a função antiga em
# memória, e o `/health` acusa isso em `args_stale`.
# === O PORTÃO DE THREADS PASSA A MEDIR DISPUTA, NÃO CONTAR PROCESSO — 2026-09-16 ===
# O gate anterior exigia `sessoes <= 1`, com `sessoes=$(pgrep -cx opencode)` — um sinal que
# NÃO fala de disputa. O operador roda os dois perfis ao mesmo tempo (prova independente no
# `~/.local/share/opencode/claude-auth-debug.log`: 400 leituras de credencial com 197 TROCAS
# `.claude-work` <-> `.claude-personal` a cada ~2,5 min, que só existem com dois processos
# vivos), e basta um segundo `opencode` aberto — ocioso, em outro projeto, sem tocar no 27B —
# para o posto subir no perfil defensivo. Quando só há um, ele sobe rápido. O perfil virava,
# na prática, sorteio pelo número de janelas abertas no momento do boot do compactor.
#
# ISSO É VISÍVEL NO BANCO, e é bimodal. Compactações da mesma sessão, entrada parecida, a
# taxa efetiva (entrada/duração total) caindo em dois grupos:
#   09-15 16:17  16.325 tok  1.164 s .. 14,0 tok/s      09-16 01:43  24.315 tok  926 s .. 26,3 tok/s
#   09-15 22:30  27.261 tok  1.971 s .. 13,8 tok/s      09-16 02:15  23.745 tok  934 s .. 25,4 tok/s
# A razão entre os grupos é 1,85 — a MESMA razão 41,5/22,6 = 1,84 das baterias de 10/09 entre
# 10/20 e 4/4. Não é ruído de máquina: são os dois perfis, alternando por acaso.
#
# A ARITMÉTICA DO PREÇO, com os mesmos números (prefill 22,6 tok/s a 4/4 contra 41,5 a 10/20;
# geração ~3,6 tok/s) sobre a compactação típica (entrada ~22k, saída ~900):
#   4/4   .. 22000/22,6 = 973 s de prefill + 250 s de geração ≈ 1.223 s
#   10/20 .. 22000/41,5 = 530 s de prefill + 250 s de geração ≈   780 s   (-36%)
# O p50 medido em 14 dias é 1.180 s (n=54, p90 1.971 s, máx 2.453 s): a mistura dos dois,
# puxada para cima pelo lado lento.
#
# E O QUE O 4/4 COMPRAVA quase não existia: a ressalva do próprio bloco de 10/09 mediu que em
# 78% do tempo de compactação o 27B está OCIOSO — esperando o resumo. Proteger a geração dele
# nesse regime não protege nada e custa 36% de espera bloqueante. O `slot` já dizia isso; era
# o `sessoes` que vetava.
#
# O CRITÉRIO AGORA É UM SÓ: algum slot do :8009 está computando? Se sim, 4/4 (a disputa é
# real e a bateria mostrou geração do 27B caindo 88,5% sob 10/20). Se não, 10/20 — é a espera
# bloqueante, e encurtá-la é ganho puro. Sem resposta do :8009, 4/4: não dá para afirmar que
# o 27B está ocioso, e o erro barato é o conservador. `sessoes` continua no log, como
# diagnóstico, mas não decide mais nada.
#
# QUANDO ISTO É AVALIADO: em todo `POST /start/compactor`, que é por compactação enquanto o
# `reaper-compactor.timer` derruba o posto por 5 min de inatividade. Compactações separadas
# por menos que isso herdam o perfil da anterior — o servidor não troca de thread em
# runtime. Se essa herança passar a doer, o passo seguinte é reiniciar o posto quando o
# perfil medido divergir do perfil com que ele subiu, e não mais um palpite aqui.
#
# REVERTER: o corpo anterior está em `llama-launcher.sh.bak-antes-compactor-threads-e-ctx-20260916`.
# === 10/20 SEMPRE — 2026-09-22 ================================================
# O portão abaixo (4/4 com o :8009 computando) foi DESLIGADO por decisão do operador, pelo
# que o `llama-server-compactor.log` mostra boot a boot. Até o boot das 20:09 de 21/09, todos
# em 10/20, o prefill ficou entre 29,8 e 42,9 tok/s. Do boot das 21:16 de 21/09 em diante,
# com duas sessões no 27B e o portão caindo em 4/4, ficou entre 7,9 e 16,6 tok/s — PIOR que os
# 22,6 da bancada de 4/4, porque o 27B computava junto. Duração no `opencode.db`: 11-30 min
# antes, 25-90 min depois, para entradas do mesmo tamanho (18-28k tokens).
#
# O PREÇO, aceito: a OUTRA sessão do 27B gera mais devagar enquanto a compactação roda (a
# bateria 1 mediu -88,5%). A sessão que pediu o resumo está bloqueada; a outra só fica lenta.
# `ocupados` segue no log para quem quiser reabrir a regra com dado.
#
# REVERTER: `llama-launcher.sh.bak-antes-compactor-10-20-fixo-20260922`, ou
# `COMPACTOR_THREADS="4 4"` no ambiente do serviço. Vale só depois de
# `systemctl --user restart llama-launcher.service`.
# ►► SUPERADO EM 2026-10-03: a concorrência voltou a ocorrer em produção com o compactador
#    em 802% de CPU, o 27B em 233% e o pacote a 99 °C. O perfil fixo derruba a geração do
#    27B de 6,35 para 0,78 tok/s; o 4/4 preserva 5,06 tok/s. A seleção volta a usar o fato
#    observado em `/slots`: 4/4 enquanto o 27B calcula, 10/20 quando está ocioso. Falha da
#    sonda escolhe 4/4, porque afirmar ociosidade sem resposta repetiria a interferência. ◄◄
compactor_threads() {
    if [[ -n "${COMPACTOR_THREADS:-}" ]]; then
        echo "$COMPACTOR_THREADS"
        return
    fi

    local sessoes slots ocupados
    sessoes=$(pgrep -cx opencode 2>/dev/null | head -1)
    sessoes=${sessoes:-0}
    slots=$(curl -s -m 2 "http://127.0.0.1:8009/slots" 2>/dev/null || true)
    ocupados=$(grep -o '"is_processing":true' <<<"$slots" | wc -l)
    # MEMÓRIA NO LOG — 2026-09-22. O ponto em que o compactador sobe é o instante em que a
    # máquina passa a carregar DOIS modelos, e é o único lugar onde esse fato fica registrado
    # com hora. Sem estes dois números, medição feita durante co-residência não se distingue
    # de medição feita sozinho — foi assim que a bancada P-core de hoje quase virou conclusão
    # sobre afinidade quando o que variava era carga. `mem_available` e `swap_used` vêm do
    # `/proc/meminfo`, em MiB, sem depender de `free` (formato dele muda entre distros).
    local mem_disp swap_tot swap_livre swap_uso
    mem_disp=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo)
    swap_tot=$(awk '/^SwapTotal:/{print int($2/1024)}' /proc/meminfo)
    swap_livre=$(awk '/^SwapFree:/{print int($2/1024)}' /proc/meminfo)
    swap_uso=$(( swap_tot - swap_livre ))
    local perfil motivo
    if [[ "$slots" != *'"is_processing":'* ]]; then
        perfil="4 4"
        motivo="sonda de slots indisponivel"
    # vigia pausa o compactor quando o 27B calcula: 4/4 não protege nada (threads-20261123.log: 10/20 +23% decode)
    elif systemctl --user is-active --quiet prioridade-27b.service 2>/dev/null; then
        perfil="10 20"
        motivo="vigia prioridade-27b ativo"
    elif (( ocupados > 0 )); then
        perfil="4 4"
        motivo="27B processando"
    else
        perfil="10 20"
        motivo="27B ocioso"
    fi

    log "compactor threads $perfil (sessoes=$sessoes ocupados=$ocupados mem_disponivel=${mem_disp}MiB swap_usado=${swap_uso}MiB): $motivo"
    echo "$perfil"
}

# === A JANELA DO COMPACTOR VAI A 65.536 — 2026-09-16 ==========================
# MOTIVO MEDIDO: `checar-compactacao.py 7` traz DOIS `ContextOverflowError: Session too large
# to compact - context exceeds model limit even after stripping media` em sete dias
# (`ses_f63c96b93…` e `ses_f5fa60e77…`). Não é truncamento: o OpenCode compara o pedido com o
# `limit.input`/`limit.context` do modelo ANTES de chamar o servidor e desiste, deixando o
# resumo VAZIO — perda de contexto silenciosa, que é a falha nº 1 daquele script. A sessão do
# 27B roda com ctx 49.152, então ela produz pedido maior do que a janela de 40.960 que este
# posto oferecia; o compactor precisa caber a sessão que ele compacta, não o contrário.
#
# O QUE O KV CUSTA, lido do GGUF e não estimado (`qwen35.block_count=32`,
# `attention.head_count_kv` = 4 em OITO camadas e 0 nas outras 24 — o resto é atenção linear,
# de estado fixo —, `key_length=value_length=256`):
#   por token: 8 camadas x 4 heads x (256 K + 256 V) x 2 B (f16) = 32 KiB
#   40.960 ... 1,31 GiB      65.536 ... 2,10 GiB      delta: +0,79 GiB
# Com 13 GiB livres e o modelo em 6,6 GiB (Q4_K_M; 4,8 GiB desde a troca para IQ4_XS em
# 22/09, o que só aumenta a folga), cabe sem tocar em `--cache-type`, que
# continua f16 — o mesmo f16 que o bloco do `--parallel 1` mediu valendo 12% de prefill.
#
# O CUSTO QUE ISTO NÃO PAGA, dito antes que alguém descubra sozinho: janela maior aceita
# pedido maior, e prefill maior é espera maior. Um pedido de 40.960 tokens leva ~30 min a 4/4
# e ~16 min a 10/20 — o conserto troca "resumo perdido" por "resumo lento", que é a escolha
# que este arquivo já fez em 10/09 quando reverteu o teto de saída. Se a espera virar o
# problema dominante, a alavanca seguinte é a FREQUÊNCIA/gatilho de compactação ou outro
# posto, não esta linha.
#
# OS DOIS LADOS TÊM DE BATER: `provider.compactor.models.qwen35-9b-q4km.limit` no `opencode.jsonc`
# subiu no mesmo commit (`context` 40.960 -> 65.536, `input` 31.744 -> 40.960). O bloco (5b)
# do `bin/conferir-config.sh` reprova se divergirem.
# === `-ngl` NO COMPACTOR: MEDIDO E REPROVADO PELO ORÇAMENTO DE VRAM — 2026-09-17 ===
# A hipótese era boa e cabia no desenho desta casa: durante uma compactação o 27B está
# OCIOSO POR CONSTRUÇÃO (a sessão está bloqueada esperando o resumo), e o
# `compactor_threads()` logo abaixo já explora exatamente isso do lado da CPU
# ("27B ocioso, a espera é bloqueante"). Se vale para NÚCLEO, por que não para CAMADA?
# O prefill é 82% do relógio da compactação e é compute-bound — é o eixo onde a GPU
# renderia mais.
#
# NÃO CABE, e a conta é curta:
#   GPU ................. RTX 3070 Ti Laptop, 8.192 MiB
#   27B ocioso .......... 6.638 MiB (nvidia-smi, sem o compactor no ar)
#   27B SOB CARGA ....... 7.623 MiB -> folga de 569 MiB (medição do bloco "PRIMEIRA
#                         MEDIÇÃO — ctx 65536" lá em cima, deste mesmo arquivo)
#   Qwen3.5-9B Q4_K_M ... 6,14 GB em 32 camadas -> ~196 MiB por camada
#                         (IQ4_XS, em uso desde 22/09: 4,81 GB -> ~154 MiB por camada)
#   cabem ............... 2 camadas, 6% do modelo, com ~180 MiB de margem
#
# Teto de ganho: 6% do prefill, ou seja menos de 5% do relógio de uma compactação de
# 10-14 min. E a folga de 569 MiB é a que o 27B consome no PRÓPRIO prefill — tomá-la
# troca 30 s de compactação por um `cudaMalloc failed` no posto que serve o trabalho.
#
# A VARIANTE QUE DARIA VRAM DE VERDADE — despejar o 27B enquanto o 9B resume — é PIOR, e
# o número que a mata é do outro lado: o 27B serve hoje um prefixo de ~19,8k tokens em
# cache, e reprefillá-lo a 157-176 tok/s custa ~2 min NO TURNO SEGUINTE, a cada
# compactação, além do tempo de recarregar o modelo nos dois sentidos. Paga-se duas vezes
# para economizar uma.
#
# O QUE REABRIRIA: GPU com mais VRAM, ou um compactador menor que caiba na folga. Com 569
# MiB o candidato teria de ter o modelo INTEIRO abaixo disso, o que não existe em qualidade
# de resumo — a via de 4B já foi medida e reprovada por QUALIDADE (ver o bloco do
# `agent.compaction` no `opencode.jsonc`). O eixo que continua aberto é a ENTRADA: prefill
# é 82% do relógio, e o que baixa prefill é mandar menos prompt, não mais GPU.
# ►► REFUTADO EM 2026-09-25 para o PREFILL: com `-ngl 0` e o backend CUDA carregado, a GPU faz
#    o prefill sem receber peso nenhum — ~500 MiB, 550 t/s contra ~30. Ver o bloco "PREFILL NA
#    GPU COM `-ngl 0`" junto do `COMPACTOR_PID`. ◄◄
# === KV `q8_0` ENTRA NO COMPACTOR — 2026-10-23 ==================================
# REFUTA a reprovação de 10/09 (-21% de prefill), medida com prefill em CPU e prompt de 3.533
# tokens. Desde 25/09 o prefill roda na GPU e pesa 4-14% do relógio; com entrada de 41-55k quem
# manda é o DECODE (86-96%), e o KV inteiro é lido a cada token gerado.
# Bateria A B B A na :8012, payload REAL de 49.981 tokens (`ses_e9a1ce481ffe…`, pedido das
# 18:04 de 23/10), args deste perfil, threads 10/20, 27B ocioso nos quatro pontos, seed 42:
#                  prefill          decode           parede      RssAnon
#   f16 .......... 665,8 / 680,8    2,815 / 2,717    502 / 516 s  2.544 MiB
#   q8_0 ......... 698,1 / 695,2    4,275 / 4,323    352 / 349 s  1.591 MiB   -> decode +55%
# Réplicas byte-idênticas dentro de cada braço. Entre braços: similaridade 0,995, todas as
# seções, 2 de 52 linhas diferentes (numa delas o f16 inventou um caminho que o q8_0 acertou;
# n=1, é ausência de regressão, não ganho). O ganho é 4x a conta de bytes (~12%); leitura
# provável, NÃO conferida no ggml: atenção em CPU com KV f16 presa na conversão f16->f32,
# contra produto int8 (AVX-VNNI) no q8_0.
# NÃO MEDIDO: o regime 4/4 com o 27B computando (0,6-1,4 t/s de decode em 23/10 à tarde). O
# `eval time` das próximas compactações `4 4` no `llama-server-compactor.log` responde.
# Refazer: `bin/bench-compactacao/bateria-kv-q8.py` (payload pelo `montar_payload_v2.py`), log
# em `~/.local/share/llama-launcher/kvq8-20261023.log`. REVERTER: tirar as duas linhas
# `--cache-type-*` abaixo e `systemctl --user restart llama-launcher.service`.
compactor_args() {
    local t tb ub=2048 dev="--device none"
    read -r t tb <<<"$(compactor_threads)"
    local free; free=$(vram_free_mib)
    if [[ -n "$free" ]] && (( free >= COMPACTOR_CUDA_MIN_FREE_MIB )); then
        dev=""
        ub=1024
        log "compactor prefill na GPU (${free} MiB livres, piso ${COMPACTOR_CUDA_MIN_FREE_MIB}), -ub $ub"
    else
        log "compactor prefill na CPU (${free:-?} MiB livres, piso ${COMPACTOR_CUDA_MIN_FREE_MIB}), -ub $ub"
    fi
    # shellcheck disable=SC2086
    echo "$COMPACTOR_BIN" $dev \
        --model   "$COMPACTOR_MODEL" \
        --alias   qwen35-9b-q4km \
        --host    127.0.0.1 \
        --port    8010 \
        --metrics \
        -ngl      0 \
        -c        65536 \
        --cache-ram 0 \
        -t        "$t" \
        --threads-batch "$tb" \
        -b        2048 \
        -ub       "$ub" \
        -fa       on \
        --cache-type-k q8_0 \
        --cache-type-v q8_0 \
        --parallel 1 \
        --spec-type none \
        --chat-template-file "$COMPACTOR_TEMPLATE" \
        -rea      off \
        --reasoning-budget 0 \
        --temp    0.2 \
        --top-p   0.8 \
        --top-k   20 \
        --presence-penalty 0.0 \
        --repeat-penalty 1.05 \
        --repeat-last-n 256
}

# === A COMPACTAÇÃO REDECIDE OS THREADS DO COMPACTOR — 2026-10-07 ==============
# `compactor_threads` decide no instante da SUBIDA, e a decisão valia até o reaper derrubar o
# servidor. Quem sobe o compactor nem sempre é uma compactação: ele também é o `small_model`
# (título de sessão). Em 2026-10-07 ele subiu às 15:15 com `4 4 … 27B processando`, e as
# compactações #5 e #6 da `ses_ee8f0d464ffe…` rodaram nessa instância com o 27B parado à espera
# delas: geração a 2,2 e 1,6 tok/s, contra 3,3-4,0 nas instâncias `10 20` do mesmo dia — 19 e
# 28 min em vez de ~11.
#
# O plugin `llama-launcher.ts` chama `POST /reavaliar/compactor` quando o agente do
# `chat.params` é `compaction`. Esta função redecide e, se o perfil novo tem MAIS threads e o
# servidor está ocioso, reinicia com ele (a carga mede ~13 s, contra minutos de geração). Nunca
# rebaixa: o `4 4` na compactação pode ser só a cauda do turno do próprio chamador (o "VIÉS
# CONHECIDO" do bloco de `compactor_threads`), e reiniciar por isso sairia caro sem proteger
# ninguém. Ocupado (um título em curso, outra compactação), fica como está.
threads_em_uso() {  # "t tb" do compactor no ar; vazio se não der para ler
    local pid cmd
    pid=$(cat "$COMPACTOR_PID" 2>/dev/null) || return 0
    [[ -n "$pid" && -r "/proc/$pid/cmdline" ]] || return 0
    cmd=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null) || return 0
    echo "$(printf '%s\n' "$cmd" | flag_valor -t) $(printf '%s\n' "$cmd" | flag_valor --threads-batch)"
}

# Aguarda no máximo seis segundos pela cauda do turno do 27B antes de escolher
# o perfil. Não interrompe inferência nem altera threads de um compactador ocupado.
compactor_threads_para_compactacao() {
    local desejado tentativa
    desejado=$(compactor_threads)
    if [[ -n "${COMPACTOR_THREADS:-}" ]]; then
        echo "$desejado"
        return
    fi
    for ((tentativa = 0; tentativa < 3; tentativa++)); do
        [[ "$desejado" == "4 4" ]] || break
        sleep 2
        desejado=$(compactor_threads)
    done
    echo "$desejado"
}

reavaliar_compactor() {
    reconciliar_pidfile "$COMPACTOR_PID" 8010 || true
    local desejado atual
    desejado=$(compactor_threads_para_compactacao)
    if is_running "$COMPACTOR_PID"; then
        atual=$(threads_em_uso)
        if [[ ! "$atual" =~ ^[0-9]+\ [0-9]+$ ]] || (( ${desejado%% *} <= ${atual%% *} )); then
            printf '{"status":"already_running","model":"compactor","threads":"%s"}' "$atual"
            return
        fi
        if curl -s -m 2 "http://127.0.0.1:8010/slots" 2>/dev/null | grep -q '"is_processing":true'; then
            log "compactor em $atual, perfil da compactação $desejado, mas ocupado — fica como está"
            printf '{"status":"busy","model":"compactor","threads":"%s"}' "$atual"
            return
        fi
        log "compactor em $atual, perfil da compactação $desejado — reiniciando"
        # O `>/dev/null` QUE ESTAVA AQUI ERA UM BUG (2026-10-24). `stop_model` tem uma saída
        # de FALHA — `still_running` —, e descartá-la fazia este caminho chamar `start_model`
        # com o processo antigo ainda vivo. `start_model` então encontra o pidfile de pé e
        # responde `already_running`: HTTP 200, sem servidor nenhum na porta. O plugin lê o
        # 200 como sucesso, espera 120 s pelo `/health` que nunca vem e manda a compactação
        # para uma porta morta. Dois erros compondo um sucesso aparente.
        local parada; parada=$(stop_model "compactor" "$COMPACTOR_PID" 8010)
        if [[ "$parada" == *'"status":"still_running"'* ]]; then
            log "compactor não parou ($parada) — abortando o reinício em vez de responder already_running"
            echo "$parada"
            return
        fi
    fi
    PERFIL_CPU=1 PORTA_MODELO=8010 start_model "compactor" "$COMPACTOR_PID" "$COMPACTOR_LOG" \
        "$(COMPACTOR_THREADS="$desejado" compactor_args)"
}

# === O CACHE DE PROMPT DO 27B ESTÁ SAUDÁVEL, E COMO NÃO SE ENGANAR — 2026-09-11 =
# Este bloco existe porque um alarme FALSO foi levantado nesta máquina e custou meia hora:
# o `/slots` da :8009 devolveu `n_prompt_tokens: 55221` com `n_prompt_tokens_cache: 0`, e
# isso foi lido como cache parado. NÃO É. Aquele campo é contador da REQUISIÇÃO ATIVA, e com
# o slot ocioso ele vem zero — o `n_prompt_tokens_processed` vem zero no MESMO instantâneo,
# que é o sinal de que a leitura está errada. Quem quiser o estado do cache tem de olhar o
# `/metrics`, que é acumulado, ou o `prompt eval time` do log.
#
# O QUE O `/metrics` DIZ (contadores zeram a cada subida, então isto é sempre o boot atual):
#
#   prompt_tokens_cached_total ... 3.411.410   servidos do cache
#   prompt_tokens_total .......... 155.815     reprocessados
#   aproveitamento ............... 95,6%
#
# E o caso concreto, que é mais convincente que a razão: na última requisição do boot o slot
# carregava 53.253 tokens de prompt e o prefill avaliou 364. Os três turnos anteriores
# avaliaram 21, 115 e 125. Cada turno reprocessa só o delta, que é o que o cache promete.
#
# SELEÇÃO DE SLOT no mesmo boot: 81 por similaridade LCP contra 17 partidas frias, mediana de
# `f_sim_best` em 0,982, e ZERO despejos. Compare com a medição de 03/09, que viu 3 despejos
# em 54 min com o mesmo `ctx 65536`: a pressão sobre o `--cache-ram 16384` depende da carga e
# hoje ela não existe. É mais uma razão, por outro caminho, para o valor FICAR onde está —
# ver os dois blocos abaixo.
#
# ►► ARMADILHA DE MEDIÇÃO, e ela invalida qualquer contagem feita sem cuidado: o
#    `llama-server-ud4xl.log` é APENSADO, não truncado. Em 2026-09-11 ele tinha 135.125 linhas
#    e NOVENTA E CINCO cargas de modelo. Contar `grep -c` no arquivo inteiro mistura 95 boots
#    e dá 9.965 seleções LCP onde o boot atual tem 81. Isole primeiro:
#      N=$(grep -an "llama_server: model loaded" LOG | tail -1 | cut -d: -f1)
#      tail -n +$N LOG > /tmp/boot.log
#    Os contadores do `/metrics` não têm esse problema, porque o processo os zera na subida. ◄◄
#
# DE QUEBRA, O PISO POR IDA AO SERVIDOR, que é o número que o AGENTS.md já afirmava sem medida
# própria: as 98 requisições do boot gastaram 902 s só de prefill, média de 1.589 tokens cada,
# e o custo NÃO escala com o tamanho — um prefill de 21 tokens levou 2.936 ms e um de 364
# levou 3.594 ms. O menor tempo observado no boot foi 570 ms. Ou seja, restaurar o estado de
# um contexto grande domina a requisição pequena, e agrupar chamadas é o que paga. Isto
# sustenta, com número de hoje, a regra "uma ida ao servidor custa um turno inteiro".
#
# COMO CONFERIR EM 30 s, sem derrubar nada:
#   curl -s localhost:8009/metrics | grep -E "prompt_tokens_(total|cached_total)"
# === `--cache-ram` FICA EM 16384 — TENTATIVA DE BAIXAR, 2026-09-10 ============
# ►► ESTE BLOCO REGISTRA UMA MUDANÇA QUE FOI ESCRITA E DESFEITA NO MESMO DIA. A
#    medição que a motivou é real e vale guardada; a conclusão de baixar o cache
#    NÃO sobrevive ao bloco "A RAM ESTOUROU, E A ALAVANCA NÃO ERA O CACHE"
#    (2026-09-03), mais abaixo neste arquivo, que eu não tinha lido quando editei.
#    O que aquele bloco mede e este não refuta: 174 de 175 seleções de slot do 27B
#    são acerto por similaridade LCP, e a pressão de RAM de 03/09 NÃO custou
#    throughput a ele (5,48 → 5,78 tok/s de geração com despejo e swap ativos,
#    0 swapout/s, swap em NVMe). Baixar de 16384 para 8192 cortaria as entradas de
#    ~7 para ~3 e cada despejo extra é um reprefill de 55-110 s no eixo que já
#    domina — custo real trocado por um custo que, DO LADO DO 27B, mede zero. ◄◄
#
# O QUE MUDOU DESDE 03/09, e é o que fez a tentativa parecer justificada: o perfil
# `compactor` passou a existir (09/09) e leva 9,3 GiB quando está de pé. Em 03/09 o
# gatilho deste arquivo pedia DUAS condições e só uma valia (swap 90%,
# `mem_available` 15,1 GiB). Em 10/09 as duas valiam:
#
#   Swap: 16.383 MiB total, 16.203 MiB usados       (99% cheio, 180 MiB livres)
#   pid 22304  (27B, este posto)  VmRSS 12,4 GiB  VmSwap 4,52 GiB  majflt 34.641
#   pid 246829 (9B, :8010)        VmRSS  1,50 GiB  VmSwap 7,64 GiB  majflt 42.584
#
# E DESTA VEZ O CUSTO DO SWAP FOI MEDIDO — mas no 9B, não aqui. Sonda de 3.533
# tokens com a máquina ociosa, num llama-server idêntico na :8012:
#     9B recém-subido, residente ..... 45,31 tok/s de prefill
#     9B de produção, 7,6 GiB em swap  33,57 tok/s      (-26%, mesma linha de comando)
#
# POR QUE A CONCLUSÃO MUDOU DE ALVO: quem estava fora da RAM em 10/09 era o
# compactor, e o compactor é intermitente — chamado uma vez a cada 44-68 turnos. A
# alavanca certa é não deixá-lo residente entre as chamadas, e essa foi a mudança
# que FICOU: `IDLE_MIN` do `bin/reaper-compactor.sh` de 30 para 5 min, timer de 5
# para 2. Isso devolve os 9,3 GiB durante quase todo o tempo de trabalho sem tirar
# nada do cache deste posto. Se depois disso o swap voltar a encostar no teto COM
# `mem_available` baixo, aí sim o candidato é este flag — e a régua para aceitá-lo
# é medir a geração do 27B antes e depois, como 03/09 fez, não só o swap.
#
# A EVIDÊNCIA QUE A TENTATIVA LEVANTOU, e que continua válida: o teto de 16 GiB é
# ATINGIDO, não reservado no papel. O `llama-server-ud4xl.log` registra a evicção
# em tráfego real:
#
#   W srv alloc: - making room for prompt cache entry, removing oldest entry (size = 3401.251 MiB)
#
# São oito ocorrências, com entradas de 0,6 a 3,4 GiB. Ou seja o cache de prompt
# enche os 16 GiB e passa a girar. Numa máquina de 31,8 GiB que ainda hospeda o
# compactor de 9,3 GiB, o efeito medido no mesmo dia foi swap:
#
#   Swap: 16.383 MiB total, 16.203 MiB usados       (99% cheio, 180 MiB livres)
#   pid 22304  (27B, este posto)  VmRSS 12,4 GiB  VmSwap 4,52 GiB  majflt 34.641
#   pid 246829 (9B, :8010)        VmRSS  1,50 GiB  VmSwap 7,64 GiB  majflt 42.584
#
# São entradas de ~3,4 GiB no regime de hoje (ctx 65536), o que refina a escala de
# 03/09 — lá eram 2,1-2,4 GiB — e reduz o número de entradas que cabem em 16 GiB de
# ~7 para ~4,8. Isso NÃO é argumento para baixar o teto; é argumento para saber que
# a próxima subida de `--ctx-size` encolhe o cache sozinha, que é exatamente a
# PENDÊNCIA que o bloco de 03/09 deixou aberta no fim.
# === `--metrics` ENTROU NOS DOIS PERFIS — 2026-09-10 ===========================
# Mudança de OBSERVABILIDADE, não de desempenho. Não toca em thread, offload,
# cache nem amostragem, e por isso não precisa de bateria pareada para entrar.
#
# POR QUE: o servidor subia sem o endpoint, então `/metrics` respondia vazio e
# toda medição de vazão tinha de ser reparseada do `print_timing` do log — com o
# recorte manual do começo da execução atual, porque o log é append e acumula
# várias subidas no mesmo arquivo. A sessão de monitoramento de 10/09 gastou esse
# recorte para chegar a números que o próprio servidor já tem em memória.
#
# O QUE A SESSÃO DE 10/09 MEDIU, com o endpoint ainda desligado (56 amostras de
# 5 em 5 s, ~5 min, servidor em tráfego real do opencode):
#     geração ..... 5,8 tok/s de mediana em 8 requisições (faixa 5,2-6,1)
#     prefill ..... 103 tok/s de mediana por requisição
#     draft MTP ... aceitação média 0,844, comprimento médio ~2,7
#     CPU do 27B .. 970-1075% na geração, pico de 1500% no início do prefill
#     GPU ......... 18% de utilização mediana, throttle alternando GpuIdle e
#                   SwPowerCap — não é ela que segura
# E a parede térmica de novo, agora dentro de UMA requisição: o prefill de um
# prompt de 27k caiu de 321 para 299 tok/s ao longo de 90 s, monotônico, com o
# pacote cravado em 100 °C e as ventoinhas acima do máximo nominal. Ao parar de
# gerar, 100 °C viraram 62 °C em ~20 s.
#
# ENTROU NOS DOIS PERFIS de propósito. A pendência que este arquivo deixou aberta
# ("O QUE NÃO FOI MEXIDO, e por quê: `-t 10 --threads-batch 20`") é de DISPUTA DE
# CPU entre o `ud4xl` e o `compactor`, e ela só se mede com os dois no ar. Com o
# endpoint só de um lado, a medição continuaria dependendo de `ps` e de log.
#
# CUSTO: o endpoint é servido pela mesma thread de HTTP e só é calculado quando
# raspado. Não há custo em regime sem raspagem.
#
# NÃO ENTRA EM VIGOR SOZINHO: o `llama-server` já de pé continua sem o flag até a
# próxima subida. Não reinicie no meio de um turno agêntico — o cache de prompt
# morre junto e o reprefill de uma janela de 27k custa ~90 s.
ud4xl_args() {
    # P-cores do i7-12700H são 0-11; isola de E-cores (12-19) que penalizam TG sob contenção
    echo /usr/bin/taskset -c 0-11 "$LLAMA_BIN" \
        --model   "$UD4XL_MODEL" \
        --alias   qwen3.8-27b \
        --spec-type draft-mtp \
        --jinja \
        -rea on --reasoning-format deepseek \
        --no-mmproj \
        --no-ui \
        --metrics \
        -ngl      99 \
        -ot       "$UD4XL_OT" \
        -fit      off \
        --flash-attn on \
        --ctx-size       65536 \
        --cache-ram      16384 \
        --cache-type-k   q4_0 \
        --cache-type-v   q4_0 \
        --spec-draft-n-max 2 \
        --parallel 1 \
        --cont-batching \
        --ubatch-size   1024 \
        --threads 12 --threads-batch 20 \
        --temp 0.8 --top-k 0 --top-p 1.0 --min-p 0.0 --presence-penalty 0 \
        --repeat-penalty 1.0 --repeat-last-n 256 \
        --port 8009 --host 127.0.0.1
}

# ── Helpers ────────────────────────────────────────────────────────────────────

# GUARDA (2026-08-25): o mtime DESTE arquivo no momento em que o daemon o leu. O `/health`
# compara com o mtime atual em disco e denuncia args velhos. Existe porque em 25/08 duas
# sessões editaram o `ud4xl_args()` e NENHUMA das duas entrou em vigor — o daemon estava de
# pé desde as 09:02 e serviu a tarde inteira com a função em memória, enquanto o arquivo em
# disco dizia outra coisa. Ninguém percebeu por horas, porque nada no sistema contava.
SCRIPT_PATH="${BASH_SOURCE[0]}"
SCRIPT_MTIME_AT_BOOT=$(stat -Lc %Y "$SCRIPT_PATH" 2>/dev/null || echo 0)

# VRAM livre em MiB (total da GPU menos o que já está alocado). Devolve vazio se não houver
# nvidia-smi — nesse caso as guardas que dependem dela FALHAM ABERTO, de propósito: guarda
# que impede o serviço de subir por não saber medir é pior que a falha que ela previne.
# Só devolve NÚMERO (2026-10-08): o `nvidia-smi` escreve a falha do NVML no stdout, e o
# "Failed to initialize NVML: Driver/library version mismatch" do driver trocado sem reboot
# abortava o `compactor_args` em `set -u`, fazendo o `/start/compactor` rodar `setsid` sem
# comando — teste em `tests/llama-launcher.test.sh`.
vram_free_mib() {
    local v
    v=$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits 2>/dev/null | head -1)
    if [[ "$v" =~ ^[0-9]+$ ]]; then echo "$v"; fi
}
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') INFO llama-launcher $*" >&2; }

# ── O QUE ESTÁ REALMENTE NO AR — 2026-08-30 ──────────────────────────────────
# O `args_stale` responde METADE da pergunta: "o daemon leu o arquivo certo?". Isto
# responde a outra metade, que já custou tempo mais de uma vez: "o arquivo diz a
# verdade?". Em 30/08 uma sessão raciocinou sobre `input 28672 / output 4096` porque o
# cabeçalho daqui afirmava isso, e os valores reais eram `25600/2048` desde 28/08.
# A FONTE AQUI É O KERNEL — a linha de comando do processo que está servindo —, nunca o
# texto deste arquivo. Quem for decidir alguma coisa sobre o perfil lê daqui e não
# depende de lembrar de conferir o `/proc` na mão.
flag_valor() {  # $1 = flag; stdin = cmdline, um argumento por linha
    awk -v f="$1" '$0==f {getline; print; exit}'
}

args_efetivos() {
    local pid_file="$1" pid cmd ctx kv ub nmax ngl
    pid=$(cat "$pid_file" 2>/dev/null) || { echo null; return; }
    [[ -n "$pid" && -r "/proc/$pid/cmdline" ]] || { echo null; return; }
    cmd=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null) || { echo null; return; }
    [[ -n "$cmd" ]] || { echo null; return; }
    ctx=$(printf '%s\n' "$cmd"  | flag_valor --ctx-size)
    kv=$(printf '%s\n' "$cmd"   | flag_valor --cache-type-k)
    ub=$(printf '%s\n' "$cmd"   | flag_valor --ubatch-size)
    nmax=$(printf '%s\n' "$cmd" | flag_valor --spec-draft-n-max)
    ngl=$(printf '%s\n' "$cmd"  | flag_valor -ngl)
    echo "{\"ctx_size\":${ctx:-null},\"cache_type_kv\":\"${kv:-desconhecido}\",\"ubatch\":${ub:-null},\"spec_draft_n_max\":${nmax:-null},\"ngl\":${ngl:-null}}"
}

# ── PRESSÃO DE RAM — 2026-08-30 ──────────────────────────────────────────────
# O `--cache-ram 16384` guarda ESTADOS DE PROMPT na RAM, e cada entrada escala com a
# janela: em ctx 32768 o log registrou despejos de 1.810 a 1.930 MiB ("making room for
# prompt cache entry"); em 49152 a mesma entrada chega a ~2,9 GB, ou seja ~5 entradas
# dentro dos 16 GiB. Se `swap_used_mib` subir com `mem_available_mib` baixo, o ajuste é
# BAIXAR `--cache-ram` — NÃO a janela, que não é quem ocupa a RAM. Sem este campo o
# sintoma (máquina engasgando com o servidor no ar) manda investigar o lado errado, que
# é o mesmo erro que o `cudaMalloc failed` já pregou do lado da VRAM.
#   ►► "BAIXAR `--cache-ram`" FOI MEDIDO EM 2026-09-03 E NÃO SE SUSTENTA NO REGIME DE HOJE.
#      A parte estrutural deste parágrafo continua certa (o cache é quem come a RAM, não a
#      janela). O que caiu é o CONSELHO: a pressão chegou, e cortar o cache teria sido
#      trocar um custo medido em zero por um real. Leia a seção logo abaixo ANTES de mexer
#      no `--cache-ram`. E note que o gatilho aqui pede as DUAS condições — em 03/09 o swap
#      estava em 90% com `mem_available` em 15,1 GB, que não é "baixo": meia condição. ◄◄
# ── A RAM ESTOUROU, E A ALAVANCA NÃO ERA O CACHE — 2026-09-03 ────────────────
# MOTIVO, e ele é o mesmo desencontro de sempre: hoje o `--ctx-size` foi de 49152 para
# 65536 (três sessões mortas por orçamento de contexto, seção lá em cima) e o
# `--cache-ram` ficou em 16384. Os dois se movem SOZINHOS dentro do `ud4xl_args()`.
# Ninguém amarrou, e foi assim que a conta estourou sem ninguém ter tocado no cache.
#
# A CONTA, medida no `/proc/<pid>/status` e no `smaps_rollup` com 54 min de uptime:
#     RssAnon    11,87 GB   ← cache de prompt + KV + buffers de cômputo
#     VmSwap      4,64 GB
#     anônimo    16,51 GB   ← encostado no teto: `--cache-ram 16384` = 16 GiB
#     RssFile    13,18 GB   ← GGUF por mmap, de um arquivo de 17,9 GB (74% residente)
#     ─────────────────────
#     só o llama-server: 29,7 GB numa máquina de 31,8 GB.
# Não é vazamento. É o teto configurado, e ele não cabe junto com o modelo.
#
# DESPEJO A ctx 65536, do log deste boot — refina a escala da tabela de 30/08:
#     2108,830 MiB · 2401,767 MiB · 2224,908 MiB   → ~7 entradas em 16 GiB, 3 despejos/54 min
#
# ►► O QUE A MEDIÇÃO REFUTA: a pressão NÃO custou throughput. 174 turnos deste boot,
#    mediana de geração por janela de tempo:
#        min 00-25 (cache enchendo) ....... 5,48 tok/s   n=63
#        min 40-55 (sob despejo + swap) ... 5,78 tok/s   n=54    +5,4%
#    E não havia thrashing: 14 majfault/s, 0 swapout/s, 24 swapin/s. O swapfile está em
#    NVMe (`/dev/nvme0n1p2`), então paginar aqui é barato. Quem procurar lentidão por
#    causa do swap nesta máquina vai procurar o que não existe. ◄◄
#
# ── CONFIRMADO EM 2026-09-22, COM A ARMADILHA QUE QUASE INVERTEU A CONCLUSÃO ──
# Uma sonda deste dia viu `VmSwap 12,4 GB` no ud4xl, `bi` em ~500 mil blocos/s e
# 1.957 majfault/s no processo, e isso sustentou a proposta de BAIXAR o `--cache-ram` —
# exatamente o conselho que este bloco derrubou em 03/09. A proposta era ERRADA, e o erro
# era de MEDIÇÃO: havia uma SEGUNDA instância do 9B no ar na :8012 (bancada do
# `--spec-type`), segurando 6,6 GB de pesos mais o KV dela. Com a bancada fora e o ud4xl
# AINDA processando (`is_processing: true` no `/slots`), a mesma sonda de 90 s deu
# 8 majfault/s — a ordem de grandeza de 03/09 (14/s), não a da medição contaminada.
#
# A REGRA QUE FICA: nesta máquina, número de memória medido com bancada no ar fala da
# BANCADA, não da produção. Antes de concluir pressão, confira o que está carregado
# (`pgrep -af llama-server`) e repita sem o extra.
#
# POR QUE NÃO BAIXAR O `--cache-ram`, que era o conselho de 30/08:
#   - o cache está pagando o aluguel: 174 de 175 seleções de slot foram acerto por
#     similaridade LCP; UMA partida fria em 54 min;
#   - mesmo com esse acerto todo, o prefill já come 23,6 dos 54 min (44% do relógio),
#     299.462 tokens reprocessados;
#   - 16384 → 10240 derrubaria as entradas de ~7 para ~4, e cada despejo extra é um
#     reprefill cheio de 55-110s no eixo que JÁ domina. Custo zero medido trocado por
#     custo real.
#
# O QUE FOI FEITO: swap de 8 → 15 GiB, com um SEGUNDO arquivo, não redimensionando o
# primeiro. O livre foi de 1,0 GB para 9,0 GB. Isto move o PENHASCO, não a montanha — a
# sobrecarga de projeto (16 GiB de cache + 17,9 GB de modelo em 31,8 GB) continua igual.
#     sudo fallocate -l 8G /swapfile2 && sudo chmod 600 /swapfile2
#     sudo mkswap /swapfile2 && sudo swapon /swapfile2
#     # + linha em /etc/fstab, + systemctl daemon-reload
#
# ►► NÃO REDIMENSIONE O `/swapfile` NO LUGAR ENQUANTO O SERVIDOR ESTIVER NO AR. A receita
#    padrão começa com `swapoff`, e isso exige trazer o swap em uso de volta para a RAM.
#    Em 03/09 eram 7,2 GB no swap contra 1,6 GB de RAM livre: `swapoff` teria dado ENOMEM
#    ou acordado o OOM killer — e o `oom_score` do llama-server era 1296 contra 832 do
#    node e 812 do opencode, ou seja, ele morre PRIMEIRO e leva a sessão junto. ◄◄
#
# ARMADILHA, porque o próprio log convida a ela. Na carga aparece:
#     "tensor overrides to CPU are used with mmap enabled - consider using --load-mode none"
# Aquele conselho é sobre PERFORMANCE e nesta máquina pioraria a memória: sem mmap os
# 13,2 GB de página file-backed (que o kernel descarta de graça e relê do disco) viram
# ANÔNIMAS, que só podem ir para o swap. Não sigam sem medir os dois lados.
#
# SINAL QUEBRADO, e ele está na função logo abaixo: com 15 GiB de swap o `swap_used_mib`
# do `/health` deixou de discriminar — 7 GB usados é o REGIME NORMAL agora, não alarme. O
# que importa passou a ser quanto FALTA. Quem for mexer no `mem_pressure()`, o campo útil
# é `swap_free_mib`; foi essa a troca feita no monitor externo no mesmo dia.
#
# PENDÊNCIA REAL, para quem pegar isto depois: `--ctx-size` e `--cache-ram` continuam
# independentes no `ud4xl_args()`. Enquanto ficarem assim, a próxima subida de janela
# repete 03/09 — a janela cresce, o cache não é reavaliado, e a RAM fecha a conta sozinha.
# ─────────────────────────────────────────────────────────────────────────────
mem_pressure() {
    awk '/^MemAvailable:/{a=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2}
         END{printf "{\"mem_available_mib\":%d,\"swap_used_mib\":%d}", a/1024, (st-sf)/1024}' /proc/meminfo 2>/dev/null \
      || echo '{"mem_available_mib":null,"swap_used_mib":null}'
}

is_running() {
    local pid_file="$1"
    [[ -f "$pid_file" ]] || return 1
    local pid; pid=$(cat "$pid_file" 2>/dev/null) || return 1
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && e_llama_server "$pid"
}

# PID de quem está REALMENTE escutando numa porta, independente do que o pidfile diz.
# A fonte é o kernel (ss), não um arquivo que alguém pode ter deixado para trás.
pid_na_porta() {
    local port="$1"
    ss -ltnpH "sport = :${port}" 2>/dev/null \
        | sed -n 's/.*pid=\([0-9]\+\).*/\1/p' | head -1
}

# PIDFILE ÓRFÃO (guarda de 2026-08-26) — o pidfile e a realidade divergem com facilidade,
# e quando divergem o launcher MENTE. Dois modos vistos de verdade:
#   - o daemon é reiniciado e perde o rastro do processo que ele mesmo criou; o `/health`
#     passa a dizer `ud4xl_running: false` com o servidor no ar, e o `POST /stop` responde
#     `not_running` sem derrubar nada. Em 25/08 isso levou alguém a matar o processo na mão
#     (com um `pkill -f` que ainda por cima casou o próprio shell).
#   - alguém sobe o llama-server por fora do launcher; não há pidfile nenhum e o launcher
#     acha que a GPU está livre.
# A reconciliação é barata: se o pidfile não bate mas há alguém escutando na porta, ADOTA
# esse PID e regrava o arquivo. Estado derivado do kernel vence estado guardado em disco.
# CONFERÊNCIA DE IDENTIDADE, e ela não é paranoia: durante o teste desta própria guarda
# em 26/08, a porta escolhida para a isca já estava ocupada por um `python3` de outra
# pessoa, e a versão sem esta checagem teria ADOTADO e depois MATADO aquele processo. Um
# pidfile aponta para "o servidor"; uma porta aponta para "quem chegou primeiro". Só
# adotamos quem se parece com o nosso servidor.
e_llama_server() {
    local pid="$1"
    [[ -r "/proc/$pid/cmdline" ]] || return 1
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'llama-server'
}

# ZUMBI SEM LISTEN — 2026-10-24 ───────────────────────────────────────────────
# `is_running` pergunta ao kernel se o PID existe, e essa pergunta NÃO É "o servidor
# atende". Um `llama-server` que recebeu TERM fecha o socket de LISTEN como primeiro ato do
# teardown; se o teardown travar, sobra um processo VIVO que não aceita conexão nenhuma — e
# o pidfile, que só olha o PID, continua dizendo `running`. A partir daí o launcher MENTE
# nas duas direções: `start_model` responde `already_running` e não sobe nada, `stop_model`
# responde `still_running` e não derruba nada. Ninguém escuta na porta e ninguém reclama.
#
# MEDIDO em 2026-10-24, e é a razão desta função existir (incidente completo no cabeçalho
# de `stop_model`): o `reaper-compactor` derrubou o 9B às 14:31:20 por inatividade, o
# teardown travou com as 8 threads em `futex_wait_queue`, e a compactação que chegou 2 s
# depois ficou PRESA — não "lenta", presa, por 11 min até o operador intervir. O processo
# ignorou SIGTERM por 11 min e morreu em 1 s com SIGKILL, o que classifica o estado como
# deadlock de saída, não como shutdown demorado. Custava 6,5 GiB de RSS numa máquina com
# 13 de 15 GiB de swap em uso.
#
# A IDADE MÍNIMA NÃO É FOLGA, É CORRETUDE: entre o `exec` e o primeiro `accept` todo
# servidor passa por uma janela legítima de "vivo e sem LISTEN" — a carga do modelo, medida
# em 12,9 s para o 9B (6,6 GB) e 14 s para o 27B. Sem o piso, esta guarda mataria todo
# servidor durante a própria subida. 90 s é 4,5x a pior carga medida e cabe dentro dos 120 s
# que o `garantirCompactor` do plugin espera, então a recuperação acontece na MESMA
# compactação que encontrou o zumbi, não na seguinte.
ZUMBI_IDADE_MIN_S=${ZUMBI_IDADE_MIN_S:-90}

zumbi_sem_listen() {
    local pid_file="$1" port="$2" pid idade
    [[ -n "$port" ]] || return 1
    pid=$(cat "$pid_file" 2>/dev/null) || return 1
    [[ -n "$pid" ]] || return 1
    # Alguém escuta na porta: o servidor atende, não é zumbi. (Não exigimos que seja ESTE
    # PID — se outro adotou a porta, quem resolve é a reconciliação, não um SIGKILL.)
    [[ -n "$(pid_na_porta "$port")" ]] && return 1
    # MESMA GUARDA DA ADOÇÃO, E PELO MESMO MOTIVO: pidfile é arquivo, o PID dentro dele pode
    # ter sido RECICLADO pelo kernel e pertencer hoje a um processo alheio. Adotar o errado
    # faz o launcher mentir; matar o errado é pior — e um SIGKILL não se desfaz. Só é zumbi
    # quem ainda é um `llama-server`.
    e_llama_server "$pid" || return 1
    idade=$(ps -o etimes= -p "$pid" 2>/dev/null | tr -d ' ')
    [[ "$idade" =~ ^[0-9]+$ ]] || return 1
    (( idade >= ZUMBI_IDADE_MIN_S ))
}

reconciliar_pidfile() {
    local pid_file="$1" port="$2"
    if is_running "$pid_file"; then
        zumbi_sem_listen "$pid_file" "$port" || return 0
        local zumbi; zumbi=$(cat "$pid_file")
        log "AVISO: PID $zumbi vivo há mais de ${ZUMBI_IDADE_MIN_S}s sem LISTEN em :$port — teardown travado, SIGKILL"
        kill -9 "$zumbi" 2>/dev/null || true
        rm -f "$pid_file"
        return 1
    fi
    local real; real=$(pid_na_porta "$port")
    [[ -z "$real" ]] && return 1
    if ! e_llama_server "$real"; then
        log "AVISO: :$port está ocupada pelo PID $real, que NÃO é um llama-server — não adotado"
        return 1
    fi
    echo "$real" > "$pid_file"
    log "pidfile órfão reconciliado: :$port está com o PID $real"
    return 0
}

# Os dois backends não cabem juntos na GPU: o ud4xl pede ~5,7 GB dos 7842 MiB e os tags
# do Ollama ocupam ~7 GB. Sem descarregar antes, o llama-server morre no load com
# `cudaMalloc failed: out of memory` (visto em 2026-08-17 com 690 MiB livres).
# Nada é recarregado aqui: o Ollama sobe o tag sozinho na próxima requisição que receber.
ollama_unload() {
    command -v ollama >/dev/null 2>&1 || return 0

    local m
    for m in $(ollama ps 2>/dev/null | tail -n +2 | awk '{print $1}'); do
        log "unloading ollama model $m"
        ollama stop "$m" 2>/dev/null || true
    done

    # `ollama stop` responde antes de a VRAM ser devolvida
    local waited=0
    while (( waited < 15 )) && [[ -n "$(ollama ps 2>/dev/null | tail -n +2)" ]]; do
        sleep 1
        waited=$((waited + 1))
    done
}

start_model() {
    local name="$1" pid_file="$2" log_file="$3"
    shift 3

    local porta="${PORTA_MODELO:-}"
    [[ -n "$porta" ]] && reconciliar_pidfile "$pid_file" "$porta"
    if is_running "$pid_file"; then
        log "$name already running"
        printf '{"status":"already_running","model":"%s"}' "$name"
        return
    fi

    # PERFIL DE CPU PULA AS DUAS PROTEÇÕES ABAIXO, e as duas por motivo próprio
    # (2026-09-09, com o perfil `compactor`). Elas foram escritas para um perfil que
    # DISPUTA a GPU, e aplicá-las a um perfil `-ngl 0` faz o oposto do que prometem:
    #   * `ollama_unload` existe para devolver VRAM antes de um start que precisa dela. Num
    #     perfil de CPU ele só despejaria o `small_model` do Ollama — que é exatamente o
    #     despejo que servir por servidor próprio veio eliminar. Chamá-lo aqui reintroduziria
    #     o `499 timed out waiting for llama-server to start` medido em 2026-09-09.
    #   * a guarda de VRAM RECUSARIA todo start, sempre: ela exige 6600 MiB livres, e com o
    #     `ud4xl` de pé sobram ~177. Um perfil que não aloca nada em CUDA seria barrado por
    #     não haver CUDA sobrando — reprovação por um recurso que ele não usa.
    # O default é 0, então o caminho do `ud4xl` continua idêntico ao que era.
    if [[ "${PERFIL_CPU:-0}" != 1 ]]; then
    ollama_unload

    # GUARDA (2026-08-25): sem VRAM suficiente, RECUSA em vez de subir um processo
    # condenado. Motivo medido: em 25/08 o plugin `llama-launcher.ts` de uma terceira
    # sessão pediu start quatro vezes durante um benchmark alheio; as quatro morreram em
    # `cudaMalloc failed` alocando 4574 MiB, cada uma vivendo 1,2-1,6 s. Para quem pediu,
    # o sintoma foi "falha ao carregar o modelo" — que manda investigar o lado errado. O
    # piso vem da medição: o processo estabiliza em 6374-6460 MiB (ngl 16 / ub 512 / ctx
    # 64k), então exigimos 6600 para ter folga de alocação transitória.
    # Vive DEPOIS do `ollama_unload` de propósito: é ele quem devolve a VRAM do Ollama, e
    # medir antes reprovaria um start que ia caber.
    local need=${UD4XL_MIN_FREE_MIB:-6600}
    local free; free=$(vram_free_mib)
    if [[ -n "$free" ]] && (( free < need )); then
        log "$name NOT started: only ${free} MiB free, need ${need}"
        printf '{"status":"refused","model":"%s","reason":"insufficient_vram","free_mib":%d,"need_mib":%d,"hint":"outro processo esta com a GPU; veja nvidia-smi --query-compute-apps"}' \
            "$name" "$free" "$need"
        return
    fi
    fi

    mkdir -p "$LOG_DIR"
    log "Starting $name..."
    # CARIMBO DE RELÓGIO DE PAREDE (2026-09-10). O log é append e os timestamps que o
    # llama-server escreve são RELATIVOS ao início do processo, no formato m.ss.mmm.uuu.
    # Sem esta linha não há como saber a que subida pertence um bloco do arquivo sem
    # parear, execução por execução, com os eventos `started` do journal — e esse
    # pareamento é frágil: o log do `ud4xl` tem 92 subidas e o journal, por retenção,
    # cobre só as 16 últimas, então parear pelo começo alinha a execução errada e produz
    # número inválido em silêncio. Aconteceu duas vezes na sessão de medição de 10/09.
    printf '=== wall-clock %s | start %s ===\n' "$(date -Is)" "$name" >> "$log_file"
    # shellcheck disable=SC2086
    setsid $@ >> "$log_file" 2>&1 &
    local pid=$!
    disown "$pid" 2>/dev/null || true
    echo "$pid" > "$pid_file"
    log "$name started (PID $pid)"
    printf '{"status":"started","model":"%s","pid":%d}' "$name" "$pid"
}

stop_model() {
    local name="$1" pid_file="$2"

    local port="${3:-}"
    [[ -n "$port" ]] && reconciliar_pidfile "$pid_file" "$port"
    if ! is_running "$pid_file"; then
        printf '{"status":"not_running","model":"%s"}' "$name"
        return
    fi

    local pid; pid=$(cat "$pid_file")

    # ANTES ISTO MENTIA (2026-09-09). Era `kill "$pid" && rm -f "$pid_file"` seguido de um
    # `stopped` INCONDICIONAL: se o `kill` falhasse, o pidfile ficava e a resposta dizia
    # "stopped" do mesmo jeito. E mesmo quando o sinal ia, o `stopped` saía ANTES de o
    # processo encerrar — o llama-server ainda segurava a porta por instantes.
    # O custo foi medido no mesmo dia, e foi de diagnóstico: parei o `compactor`, li
    # `{"status":"stopped"}`, conferi a porta ainda escutando e RELATEI UM BUG QUE NÃO
    # EXISTIA. O processo tinha morrido certo; a resposta é que era cedo demais.
    #
    # NÃO ESCALA PARA SIGKILL de propósito — COM UMA EXCEÇÃO, abaixo. Um servidor que ignora
    # TERM por 10 s pode estar gravando estado, e matar à força é decisão do operador, não
    # deste laço. Aqui a saída é `still_running`, com o PID, para ele decidir.
    #
    # A EXCEÇÃO É O LISTEN FECHADO — 2026-10-24. O argumento acima protege um servidor que
    # ainda PODE estar fazendo algo útil, e ele deixa de valer no instante em que o socket de
    # LISTEN cai: o `llama-server` fecha esse socket como PRIMEIRO ato do teardown, então
    # processo vivo + porta sem LISTEN é um teardown em curso, não um servidor ocupado. Nesse
    # estado ele não aceita conexão de ninguém — a folga não compra nada e custa o pidfile,
    # que continua dizendo `running` e passa a bloquear todo `start_model`.
    #
    # INCIDENTE QUE PAGOU POR ESTA EXCEÇÃO (2026-10-24, journalctl + log do compactor):
    #   14:31:20  reaper-compactor: "ocioso há 390s (teto 5min)" → POST /stop/compactor
    #   14:31:20  llama-server: "cleaning up before exit..."  ← último byte do log
    #   14:31:22  plugin de OUTRA sessão: compactação {"antes":54212,"depois":43842}
    #   14:31:30  stop_model desiste: still_running, pidfile MANTIDO, sem SIGKILL
    # A corrida de 2 s é inerente ao reaper e é barata (cold start de ~20 s). O que não era
    # barato foi o estado que sobrou: as 8 threads em `futex_wait_queue`, o LISTEN fechado e
    # um socket ESTAB órfão do cliente. O plugin foi escrito contando com `connection
    # refused` para falhar legível no provider ("engolir aqui trocaria uma mensagem clara por
    # um turno que trava sem dizer por quê", `plugin/llama-launcher.ts`) — e o zumbi entregou
    # SILÊNCIO no lugar da recusa. A compactação ficou presa 11 min, até o operador intervir.
    # Com esta escalada o reaper conserta o que ele mesmo quebrou, na mesma chamada.
    if ! kill "$pid" 2>/dev/null; then
        rm -f "$pid_file"
        log "$name: PID $pid não aceitou TERM (já morto ou de outro dono)"
        printf '{"status":"already_dead","model":"%s","pid":%d}' "$name" "$pid"
        return
    fi
    local _i
    for _i in $(seq 1 20); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
    done
    if kill -0 "$pid" 2>/dev/null; then
        if [[ -n "$port" ]] && [[ -z "$(pid_na_porta "$port")" ]]; then
            log "$name: PID $pid vivo 10 s após o TERM com :$port já sem LISTEN — teardown travado, SIGKILL"
            kill -9 "$pid" 2>/dev/null || true
            for _i in $(seq 1 10); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.5
            done
            if kill -0 "$pid" 2>/dev/null; then
                # Sobreviver ao SIGKILL só acontece em `D` (I/O ininterrompível). Numa máquina
                # com 13 de 15 GiB de swap isso é plausível, e aqui não há o que fazer: o
                # kernel entrega quando a página voltar. Devolvemos o PID em vez de girar.
                log "$name: PID $pid sobreviveu ao SIGKILL — provavelmente em I/O ininterrompível"
                printf '{"status":"still_running","model":"%s","pid":%d,"hint":"sobreviveu ao KILL; provavelmente em D state, veja /proc/%d/wchan"}' "$name" "$pid" "$pid"
                return
            fi
            rm -f "$pid_file"
            log "$name killed (PID $pid)"
            printf '{"status":"killed","model":"%s","pid":%d}' "$name" "$pid"
            return
        fi
        log "$name: PID $pid ainda vivo 10 s após o TERM"
        printf '{"status":"still_running","model":"%s","pid":%d,"hint":"ignorou SIGTERM; confira antes de forcar"}' "$name" "$pid"
        return
    fi
    rm -f "$pid_file"
    log "$name stopped (PID $pid)"
    printf '{"status":"stopped","model":"%s","pid":%d}' "$name" "$pid"
}

server_health() {
    local port="$1"
    curl -s --max-time 1 "http://localhost:${port}/health" 2>/dev/null \
        || printf '{"status":"unreachable"}'
}

send_json() {
    local code="$1" body="$2"
    local reason="OK"
    [[ "$code" == "404" ]] && reason="Not Found"
    local len=${#body}
    printf "HTTP/1.1 %s %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" \
        "$code" "$reason" "$len" "$body"
}

# ── Request handler ────────────────────────────────────────────────────────────
handle_request() {
    local request_line method path
    IFS= read -r request_line
    request_line="${request_line%$'\r'}"
    method="${request_line%% *}"
    path="${request_line#* }"; path="${path%% *}"

    # Drain HTTP headers
    while IFS= read -r line; do
        line="${line%$'\r'}"
        [[ -z "$line" ]] && break
    done

    local body code=200

    case "$method:$path" in
        GET:/health)
            local ud4xl_up="false"
            reconciliar_pidfile "$UD4XL_PID" 8009 || true
            is_running "$UD4XL_PID" && ud4xl_up="true"
            local comp_up="false"
            reconciliar_pidfile "$COMPACTOR_PID" 8010 || true
            is_running "$COMPACTOR_PID" && comp_up="true"
            local mtime_now stale="false"
            mtime_now=$(stat -Lc %Y "$SCRIPT_PATH" 2>/dev/null || echo 0)
            [[ "$mtime_now" != "$SCRIPT_MTIME_AT_BOOT" ]] && stale="true"
            local freemib; freemib=$(vram_free_mib); freemib=${freemib:-null}
            local efetivo; efetivo=$(args_efetivos "$UD4XL_PID")
            local mem; mem=$(mem_pressure)
            body="{\"status\":\"ok\",\"ud4xl_running\":$ud4xl_up,\"compactor_running\":$comp_up,\"args_stale\":$stale,\"script_mtime_at_boot\":$SCRIPT_MTIME_AT_BOOT,\"script_mtime_now\":$mtime_now,\"vram_free_mib\":$freemib,\"args_efetivos\":$efetivo,\"mem\":$mem}"
            ;;
        POST:/start/compactor)
            # `PERFIL_CPU=1` pula `ollama_unload` e a guarda de VRAM — ver o comentário no
            # `start_model`. Sem isso este start seria recusado por falta de um recurso que
            # ele não usa, e despejaria o `small_model` que ele existe para não despejar.
            body=$(PERFIL_CPU=1 PORTA_MODELO=8010 start_model "compactor" "$COMPACTOR_PID" "$COMPACTOR_LOG" "$(compactor_args)")
            ;;
        POST:/reavaliar/compactor)
            body=$(reavaliar_compactor)
            ;;
        POST:/stop/compactor)
            body=$(stop_model "compactor" "$COMPACTOR_PID" 8010)
            ;;
        GET:/health/compactor)
            body=$(server_health 8010)
            ;;
        POST:/start/ud4xl)
            body=$(PORTA_MODELO=8009 start_model "ud4xl" "$UD4XL_PID" "$UD4XL_LOG" "$(ud4xl_args)")
            ;;
        POST:/stop/ud4xl)
            body=$(stop_model "ud4xl" "$UD4XL_PID" 8009)
            ;;
        GET:/health/ud4xl)
            body=$(server_health 8009)
            ;;
        *)
            body='{"error":"not found"}'
            code=404
            ;;
    esac

    send_json "$code" "$body"
}

# ── Main loop ──────────────────────────────────────────────────────────────────
mkdir -p "$LOG_DIR"
log "Launcher listening on :8011 (ud4xl→:8009, compactor→:8010)"

while true; do
    # Só loopback (2026-11-29): a porta de controle liga e desliga os modelos e não tem
    # autenticação; em 0.0.0.0 qualquer máquina da LAN ou da VPN podia chamar /start e /stop.
    # Todos os chamadores usam 127.0.0.1. O `nc` é o OpenBSD, que aceita endereço no `-l`.
    coproc NC { nc -lN 127.0.0.1 8011; }
    fd_in=${NC[0]}
    fd_out=${NC[1]}
    handle_request <&"$fd_in" >&"$fd_out"
    exec {fd_out}>&-   # EOF → nc closes TCP connection
    wait "${NC_PID}" 2>/dev/null || true
done
