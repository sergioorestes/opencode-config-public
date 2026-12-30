# OpenCode + llama.cpp + Ollama nesta máquina: guia de configuração local

> **Atualização de 2026-12-29: MCP do WhatsApp, desconectado por padrão.** A entrada `mcp.whatsapp` aponta
> para um servidor local em `http://127.0.0.1:47821/mcp`. Só o agente `whatsapp`, sem shell,
> recebe as tools: 13 das 41, com leitura liberada e envio em `ask`. O token vem de `{file:}`, porque `{env:}` falhou com
> 401 nas sessões já abertas (armadilha 17). Detalhes no [guia do MCP do WhatsApp](guia-whatsapp-mcp-local.md).
> O OpenCode em uso é o 2.7.0. Em 26/12 as `description` de `dotnet`, `python` e `typescript`
> passaram a listar o domínio completo de cada um, com os sites oficiais.

> **Atualização de 2026-12-24: Claude Opus 5.6 e Sonnet 5.6.** Os aliases `claude-agent/opus` e
> `claude-agent/sonnet` passaram a resolver para `claude-opus-5-6` e `claude-sonnet-5-6` com o
> `claude` 2.1.358; no `opencode.jsonc` só mudaram os rótulos do `/model`. O Haiku continua no 5.5.
> Conferido com chamadas reais nos dois perfis pelo `claude` e, pelo `opencode run`, no pessoal.
> O Codex CLI foi de 0.177.4 para 0.180.0 (`codex update`). Seções 8.2 e 8.4 e guia de plugins, 7.5.

> **Atualização de 2026-12-22: pidfile com PID reciclado depois de um reboot.** O OpenCode falhou
> com `llama-server subiu mas não ficou pronto em 300 s` sem que nenhum `llama-server` tivesse
> subido. O pidfile do 27B sobreviveu ao reboot, o PID gravado passou a ser de uma thread de outro
> programa, e o `is_running`, que só fazia `kill -0`, respondeu `already_running`. Agora o
> `is_running` também exige `e_llama_server`. Seções 6.1 e 12 e armadilha 16. O vigia
> `prioridade-27b.sh` lia o pidfile do compactor com a mesma falha e ganhou a mesma conferência
> (seção 6). O hook `pre-commit` deste repositório, que faltava no clone, foi reinstalado (seção 12).

> **Atualização de 2026-12-09: MCP do Visual Paradigm, desconectado por padrão.** A entrada
> `mcp.vp` aponta para `http://127.0.0.1:8931/mcp`, que só responde com o Visual Paradigm aberto.
> As 26 tools passam da folga de schema dos modelos locais; por isso a entrada fica em
> `"enabled": false` e não há filtro em `tools`. Detalhes no
> [guia do MCP do Visual Paradigm](guia-visual-paradigm-mcp-local.md).

> **Atualização de 2026-11-26: o 27B volta a ser instruído em português.** O `idioma-pt-br.ts`
> ficou fora de carga de 13/10 a 26/11, desde a migração para a v2. Nos dados de 23 a 26/11 do
> `opencode.db`, 25 de 258 textos do 27B (≈10%) saíram em inglês, todos narração entre chamadas de
> ferramenta; as 28 respostas finais saíram em português. Na compactação local, 9 de 217 resumos
> saíram com o corpo em inglês, porque o sistema podado de 24/11 não pedia idioma. O plugin
> voltou, na v2, com a regra no fim do system, e o sistema da compactação local ganhou
> `INSTRUCAO_IDIOMA_LOCAL`. Inglês não é mais rápido: em prosa custa 17% menos tokens por
> caractere, mas a narração que derivou saiu 2,4× mais longa. Afeta as seções 8.4 e 10.4.2.
> Detalhes no guia de plugins, 6.2 e 10.1.1.

> **Atualização de 2026-11-24: compactação local mais curta e sem espera.** Três mudanças, todas
> medidas em produção na `ses_df647…`. (1) O pedido de compactação levava o prompt inteiro do
> agente no sistema (61k caracteres, ~15k tokens); o hook `http.request` agora deixa só a
> instrução do plugin: entrada 38.377 → 21.121 tokens e geração 4,78 → 6,23 t/s no replay do
> pedido real. (2) A v2 compacta **em segundo plano** antes do gatilho, e o vigia pausava esse
> trabalho em favor da própria sessão; agora ele só pausa quando o 27B está com **outra** sessão.
> Espera bloqueada: 4 min 32 s (22:33) → 3 min 15 s (00:51, só a poda) → **0 s** (01:22, as
> duas). (3) O `checar-compactacao.py` deixou de marcar "inglês" pelos cabeçalhos `## Objective`,
> que o molde da v2 exige; decide pelo texto. Afeta as seções 6, 9.1, 9.2, 9.3, 10.2, 10.3 e 12.

> **Atualização de 2026-11-23 (noite): com o vigia ativo, o 9B sobe sempre em `10/20`.** O
> `4/4` existia para o 9B não disputar CPU com o 27B; com o `prioridade-27b.service` pausando o
> compactor sempre que a `:8009` calcula, os dois nunca computam juntos e o `4/4` só deixava a
> geração mais lenta — e ainda era escolhido em 7 de 12 subidas do dia. Agora
> `compactor_threads()` devolve `10/20` quando a unit está `active`; sonda de `/slots` falhando
> continua em `4/4`, e sem o vigia vale a regra antiga. Bancada A B C D D C B A
> (`bin/bench-compactacao/bateria-threads.py`, payload real de 22.067 tokens, 27B ocioso, saídas
> idênticas dentro de cada braço): geração `4/4` **4,81 t/s**, `6/20` 5,19, `8/20` 5,51,
> `10/20` **5,91** (+23%); parede 205 s → 172 s. Afeta as seções 5.1, 9.2, 10.2, 10.3 e 12.

> **Atualização de 2026-11-23: o compactor pausa enquanto o 27B calcula.** O perfil de threads
> do 9B é escolhido uma vez, na subida. Às 13:45 ele subiu em `10/20` com o 27B ocioso, e 7 s
> depois outra sessão começou um turno: o 27B caiu de ~6,3 para 3,2 tok/s e o 9B de 4,4 para
> 2,2. O vigia `bin/prioridade-27b.sh` (unit `prioridade-27b.service`) agora manda `SIGSTOP` ao
> compactor enquanto a `:8009` processa e `SIGCONT` quando ela fica ociosa. Bancada A B B A,
> sem tráfego alheio: turno do 27B **113–118 s → 76 s** (7,2 tok/s), compactação
> **176–185 s → 202 s**. Afeta as seções 6, 9.2, 11 e 12.

> **Atualização de 2026-11-21: Claude pelo provider `claude-agent`.** Os aliases `oc-claude-work` e
> `oc-claude-personal` abrem em `claude-agent/opus` (Opus 5.5) e o `plan`/`/escalar` em
> `claude-agent/sonnet`; a compactação dessas sessões sai no `claude-agent/haiku`. O login é o do
> `claude` no `CLAUDE_CONFIG_DIR` do perfil. Detalhes no guia de plugins.

> **Atualização de 2026-11-21: `opencode-quota` 6.3.0.** Pinado na chave `plugins`, com config em
> `opencode-quota/settings.jsonc` e o patch de perfil portado para a 6.x. Detalhes na seção 7.1 do
> guia de plugins.

> **Atualização de 2026-11-21: painel Todo nativo.** O `local.todo-compat` foi removido: o
> `todowrite` e a seção **Todo** da sidebar agora são os nativos do OpenCode 2.2+, ligados por
> `"experimental": { "todo": true }` no `opencode.jsonc`. A lista vive nas chamadas `todowrite`
> da própria sessão, não mais num storage de plugin. Detalhes no guia de plugins.

> **Atualização de 2026-11-18: MCP `roslyn` ligado pela via `dotnet`.** O liga do `roslyn`
> morava no `opencode.jsonc` de projeto (gitignored) de um repo de trabalho e de um repo de trabalho, que não
> existe mais depois do rename dos clones; o servidor ficava com o `enabled: false` do
> o `opencode.jsonc` compartilhado. Agora `bin/opencode` injeta a entrada com `enabled: true` sempre
> que a sessão abre com `--agent dotnet` (seção sobre MCP por via, mais abaixo).

> **Atualização de 2026-11-18: llama.cpp build 12512 e compactador fora do Ollama.** O pente de
> RAM foi instalado (31 GiB). O `/opt/llama.cpp` foi recompilado da tag `b12512` (`bba840882`;
> receita na seção 3.2) e a `:8010` passou a usar o mesmo `llama-server` da `:8009`, com
> `--device none` como queda para CPU (seção 5). Medido pelo launcher: 27B a **5,54 tok/s** com
> MTP (aceitação 0,81), de volta à faixa da seção 4.4; 9B com prompt de 9.180 tokens a
> **752 t/s** de prefill e **5,7 t/s** de decode (no binário do Ollama: 706 e 4,9). `llama-bench`
> b12373 × b12512: empate (27B pp512 216 → 221, tg64 3,86 → 3,77; 9B igual em CPU e GPU).
> O Ollama não é mais dependência do compactador (armadilha 1).

> **Atualização de 2026-11-16: MCP do Slack conectado por padrão e com envio.** A entrada
> `mcp.slack` passou a `enabled: true` e ganhou os escopos `chat:write` e `files:write`; as tools
> de envio (`slack_*send*`, `slack_*schedule*`, `slack_*upload*`) ficam em `ask`. Detalhes no
> [guia do MCP do Slack](guia-slack-mcp-local.md).

> **Atualização de 2026-11-16: modelos pagos atualizados.** Claude Opus 5 → **Opus 5.5**
> (aliases `oc-claude-*`), Sonnet 5 → **Sonnet 5.5** (`model` de topo, `plan`, `/escalar`) e
> Haiku 4.5 → **Haiku 5.5** (`small_model` e compactação das sessões Claude). Na família GPT:
> Sol 5.6 → **GPT-6.2 Sol** (`oc-codex-work`), Terra 5.6 → **GPT-6.1 Terra** (`--gpt`) e Luna
> 5.6 → **GPT-6 Luna** (compactação; não há 6.1 Luna no catálogo). As variantes de esforço
> não mudaram. Medições citadas abaixo continuam com o modelo em que foram feitas.

> **Atualização de 2026-11-13: reinstalação a partir do backup, com CUDA 13.5.** O Ubuntu 26.04
> foi reinstalado e a pilha local voltou do `llama.cpp-backup.zip` do pendrive (seção 3.2.1).
> Faltavam o CUDA e o Ollama: entraram o CUDA Toolkit **13.5.0** (o repositório `ubuntu2604` da
> NVIDIA não tem 13.0) com um pin que mantém o driver 595 do Ubuntu (seção 3.1), e o Ollama
> **0.32.13** fixado por `OLLAMA_VERSION` (seção 3.3). Launcher, template e unit do backup eram
> idênticos aos do repositório. O `reaper-compactor.timer` não estava na receita do README e
> entrou nela. Medido no mesmo dia: 27B com 6.563 MiB de VRAM e 3,34 tok/s de geração, 9B com
> prefill de 645,8 t/s na GPU. A geração do 27B está abaixo da seção 4.4 porque a máquina
> estava com **15 GiB de RAM e 8 GiB de swap** (pente novo a instalar): o GGUF de 17,9 GB não
> cabe no page cache. A configuração foi mantida de propósito; remeça depois do pente.

> **Atualização de 2026-11-08: sessões pagas no OpenCode 2.2.6.** As vias locais
> (`:8009`/`:8010`) não mudaram. A cota OpenAI exige credencial `chatgpt-browser`, e a credencial
> antiga precisa ser removida, ou a barra continua com `OpenAI API error 401`. A linha de cota
> fica abaixo do `esc interrupt`, `session.sidebar` voltou a `auto` e o painel de PR não some
> mais em falha de rede. Detalhe nas seções 7.1 e 8.1 e na armadilha 30 do guia de plugins.

> **Atualização de 2026-10-28: laço do 27B que os guardas não viam.** Uma sessão do agente
> `dotnet` rodou cerca de 22 h sozinha, com 18 compactações e o mesmo erro de execução voltando
> em 8 ciclos, editando o script a cada volta. Os guardas filtravam a ferramenta `bash`, que na
> v2 se chama `shell`, e o `guarda-recontexto` trata qualquer edição como progresso. Os
> conjuntos agora incluem `shell`, e entrou o `guarda-erro-persistente.ts`: no 4º ciclo com o
> mesmo erro, ele manda o modelo rever a hipótese e, se o erro voltar, corta o auto-continue.
> Seção 9.3 e, no guia de plugins, seção 6.13 e armadilha 29.

> **Atualização de 2026-10-24 — compactação PRESA por teardown em deadlock.** Um
> `llama-server` derrubado pelo `reaper-compactor` fechou o socket de LISTEN e travou na saída,
> deixando o pidfile mentindo `running`: o launcher respondeu `already_running` sem servidor na
> porta e a compactação de outra sessão ficou presa 11 min, sem erro e sem resposta. O
> `stop_model` passou a escalar para `SIGKILL` quando o LISTEN já caiu (saída `killed`), o
> `reconciliar_pidfile` trata PID vivo sem LISTEN como morto e o `reavaliar_compactor` deixou de
> engolir um stop falho. Seções 6.1, 12 e armadilha 15. Na mesma apuração, o prefill foi medido
> em **597,7 t/s na GPU, 13,3% do tempo** — o gargalo é a geração, e `-ub 2048` não compensa
> (seção 5.6).

> **Atualização de 2026-10-23 — compactação local do Qwen 9B.** Foram aplicadas a espera
> limitada pela cauda do turno do 27B, a redução da entrada com preservação do início e do fim
> das saídas de ferramentas e a configuração explícita do corpo HTTP da v2. A janela permanece
> em 65.536 tokens e a saída em até 8.192. O ganho de desempenho após a mudança ainda não foi
> medido. Detalhes nas seções 5.5 e 8.3.

> **Atualização de 2026-10-23 — perfil de trabalho do Codex CLI.** O `~/.bashrc` agora
> define `codex-work` como
> `CODEX_HOME=~/.codex-work $HOME/.local/bin/codex`, no mesmo bloco de `claude-work` e
> `claude-personal`. O comando abre o **Codex CLI nativo** com configuração, autenticação e
> histórico isolados em `~/.codex-work`; ele não passa pelo wrapper do OpenCode. Não confundir
> com `oc-codex-work`, que continua abrindo o **OpenCode** em GPT-6.2 Sol `medium`. Um shell
> já aberto precisa recarregar o arquivo com `source ~/.bashrc`; shells novos recebem o alias
> automaticamente.
>
> **Correção de 2026-10-14 — cota da conta errada nas sessões pagas.** A linha de cota de
> `oc-claude-work` mostrava a conta pessoal: a 5.0.2 publicada lê o login Anthropic ativo do
> `opencode.db`, que é um só para os dois perfis. As vias locais e as chamadas ao modelo não
> foram afetadas. Um patch local faz a cota seguir o `CLAUDE_CONFIG_DIR` da sessão, e o pacote
> agora fica pinado em `@5.0.2`. Detalhe na seção 7.1.2 e na armadilha 18 do guia de plugins.
> O mesmo patch normaliza o alias do plano antes de o formatador acrescentar o provider: a
> janela principal e a sidebar mostram `Claude Pro: <e-mail>`, não mais
> `Claude Claude Pro: <e-mail>`. Uma TUI aberta antes da aplicação precisa ser reiniciada.
>
> **Correção de 2026-10-14 — superfícies da sidebar.** A linha de **Quota** ocupa uma linha
> própria imediatamente abaixo de `esc interrupt … ctrl+p commands`. A afirmação anterior de
> que o **Todo** já acompanhava cada `todowrite` confundia a lista persistida, confirmada por
> RPC, com o painel visível: o evento de atualização era efêmero e o `sessionID` do slot havia
> sido congelado. O painel agora preserva a sessão reativa e reconcilia tanto pelo RPC quanto
> pelo evento público `session.tool.success` do host. O painel de PR isola estado por
> `sessionID`, sincroniza o VCS no polling de 60 s e não deixa uma resposta atrasada de outra
> branch sobrescrever a atual. Implementação e testes estão detalhados nas seções 7.1 e 8.1 do
> guia de plugins.
>
> **Atualização de 2026-10-14 — cota das sessões pagas.** O
> `@slkiser/opencode-quota` 5.0.2 está carregado no OpenCode 2.0.28 e mostra porcentagem
> consumida e tempo até o reset das janelas de 5 horas e semanal para OpenAI/Codex e
> Anthropic/Claude, além dos tokens da árvore da sessão. Em sessões locais
> `llamacpp`/`compactor` não existe cota de assinatura; essa ausência é esperada. Instalação,
> configuração e diagnóstico estão na seção 7.1 do guia de plugins.
>
> **Correção de 2026-10-14 — sessões pagas em `OAuth access token has been revoked`.** As vias
> locais (`:8009`/`:8010`) não foram afetadas. A falha atingia só o provider `anthropic`, e
> todas as sessões `anthropic/*` caíam na primeira chamada. A credencial ativa no
> `opencode.db` era a migrada do `auth.json` da v1 (`methodID: "oauth"`, sem `metadata`), que o
> `opencode-claude-auth-v2` ignora. O token dela tinha vencido em 2026-10-12. A correção foi
> `opencode auth login anthropic --method claude-code`. Diagnóstico na seção 7.4 e na
> armadilha 27 do guia de plugins.
>
> **Atualização de 2026-10-14 — aliases e MCPs por agente.** `oc-claude-work` e
> `oc-claude-personal` agora iniciam explicitamente em **Claude Opus 5.5**. O agente `plan`
> permanece em **Claude Sonnet 5.5**. Em toda sessão nova iniciada com `--agent typescript` ou
> `--agent python`, a reconciliação final do wrapper força `context7.enabled=true` e
> `mslearn.enabled=false`, inclusive quando existe `OPENCODE_CONFIG_CONTENT` herdado. O
> `bin/conferir-config.sh` agora reprova tanto a troca acidental do modelo dos aliases quanto
> a perda dessa reconciliação de MCPs.
>
> **Atualização de 2026-10-15 — política de compactação da v2.** O Qwen3.8 27B continua
> compactando no Qwen3.5 9B local da `:8010`. Sessões em Claude Opus 5.5 geram o resumo no
> Claude Haiku 5.5; sessões em GPT-6.1 Terra e GPT-6.2 Sol usam o equivalente rápido da família,
> GPT-6 Luna com variante `low` (o Sol, que antes compactava no próprio Sol `medium`, passou
> ao Luna em 2026-10-20). Como a v2 não expõe `agent.compaction.model`, o
> `llama-launcher.ts` preenche `result` no hook `compaction` para Opus/Terra/Sol e mantém os hooks
> `model.request`/`http.request` para o caminho local 27B → 9B.
>
> **Correção de 2026-10-15 — `oc-codex-work` no TUI v2.** O alias passa
> `openai/gpt-6.2-sol#medium`, mas a configuração interna não aceita a variante concatenada
> ao campo `model`: ela exige `model: openai/gpt-6.2-sol` e `variant: medium` no agente
> primário. O wrapper agora separa os dois valores ao traduzir as flags do TUI. Antes da
> correção, o valor inteiro era copiado para `model`, a seleção era ignorada e a sessão podia
> reaparecer em Terra. O `bin/conferir-config.sh` executa essa tradução como regressão.
>
> **Atualização de 2026-10-13 — OpenCode 2.0.28.** A migração para a v2 removeu o
> `agent.compaction.model` e o provider `compactor` da configuração pública: a compactação usa
> formalmente o modelo da sessão. Para manter o arranjo 27B → 9B, o plugin
> `plugin/llama-launcher.ts` agora intercepta apenas requests com `kind: "compaction"`, garante
> a `:8010` e troca o `baseURL` para `http://127.0.0.1:8010/v1`. No hook de compactação ele
> remove todas as ferramentas, antepõe uma instrução explícita para produzir somente o resumo
> sem delimitadores XML, retira do prompt nativo as linhas isoladas `<template>` e `</template>`
> quando os três cabeçalhos estruturais confirmam que se trata daquele molde, e fixa
> `temperature: 0.2`. A condição preserva conversas que apenas citem essas tags. Isso corrige
> dois incidentes da v2: `Compaction produced no summary` e a cópia literal do envelope pelo
> 9B, observada em 7 de 7 compactações depois da migração. No primeiro caso,
> o request continuava chegando ao 27B com ferramentas disponíveis; o modelo respondeu como
> agente, com apenas 236 tokens e sem texto de resumo reconhecível. As descrições antigas de
> `agent.compaction` e de `small_model` no 9B registram o desenho da v1 e devem ser lidas como
> histórico. O estado atual é o da atualização de 2026-10-15 e dos arquivos vivos.
>
> **Comportamento corrigido do painel Todo em 2026-10-14** (histórico; adaptador removido em 2026-11-21). O adaptador `local.todo-compat` registra a
> ferramenta e persiste itens por `sessionID`. A seção **Todo** só aparece quando a sessão tem
> pelo menos um item; seu título segue o mesmo padrão visual de **MCP** e **Quota** (cor base e
> negrito). Uma lista vazia não ocupa espaço na sidebar. As listas continuam isoladas
> por sessão e não são herdadas automaticamente. O componente preserva o getter reativo de
> `sessionID`, usa o evento RPC como caminho rápido e refaz a leitura em
> `session.tool.success`, de modo que uma reconexão do cliente não deixe a lista congelada.
> Isso ainda depende de a execução reenviar a lista inteira por `todowrite` sempre que o status
> de um item mudar.
>
> **Correção de 2026-10-13 — ferramenta de shell no 27B.** O Code Mode do OpenCode 2.0.28
> não dá autoridade de processo ao sandbox JavaScript: `shell` permanece como ferramenta
> nativa de nível superior. Depois que uma sessão longa do Qwen3.8 27B inventou
> `tools.execute.run_shell`, o histórico reforçou o caminho inexistente e produziu oito
> `Unknown tool`. O `AGENTS.md` global agora explicita a fronteira: comandos chamam `shell`
> diretamente; `execute` só chama os caminhos presentes no catálogo `tools.*`. A regra foi
> confirmada numa sessão nova e num fork da sessão afetada. Veja a armadilha 13 e a armadilha
> 26 do guia de plugins.
>
> **Estado em 2026-10-04, conferido contra o disco e os processos vivos na mesma data; as seções
> 5.1, 9.1, 9.2, 9.3, 10.2 e 12 foram atualizadas e conferidas em 2026-10-07, e a 12 de novo em
> 2026-10-08, com o timer `revisao-resumo-acumula`; as seções 1, 3.1, 5.1, 6, 12 e 13, também em
> 2026-10-08, com o driver NVIDIA trocado sem reboot; as seções 9.3, 12 e 13 de novo na tarde
> de 2026-10-08, com o resumo órfão, e a 9.3 à noite, com a volta repetida do `guarda-ciclo`.** O
> documento descreve a configuração que está rodando hoje nesta
> máquina, e os números vêm das medições registradas em `~/.config/opencode` (comentários do
> `llama-launcher.sh` e do `opencode.jsonc`, `docs/`, mensagens de commit) e dos logs do
> `llama-server`. Quando um número daqui divergir de um arquivo vivo, vale o arquivo: os
> comentários de lá são o diário de engenharia, e este guia é um resumo deles.
>
> **A mudança de 2026-09-30, que atravessa várias seções:** o **Ollama saiu do caminho de
> inferência do OpenCode**. O `small_model` (título de sessão), que era o último uso dele,
> passou para o 9B local da `:8010`; o provider `ollama` não está mais em `enabled_providers`
> nem no bloco `provider`; e `ollama list` devolve só `nomic-embed-text:latest` (274 MB, de
> seis meses atrás, sem papel nenhum aqui). O daemon continua instalado e escutando a `:11434`
> — porque é dele que vêm o `llama-server` e o `libggml-cuda.so` que o compactador usa (seção
> 5) —, mas nenhum agente aponta para lá. O que sobrou do Ollama como *modelo* está marcado
> como histórico na seção 7.
>
> **A mudança de 2026-09-30/10-01: a causa do laço do 27B era a temperatura.** Os agentes do 27B
> mandavam `temperature: 0.1` em cada request, e isso vence o `--temp 0.7` do servidor (seção
> 8.2 e armadilha 10). Hoje mandam 0.7. Na mesma revisão saíram três plugins e um pacote de npm;
> o detalhe está no guia de plugins.
>
> **A mudança de 2026-10-03: as threads do compactador voltaram a ser condicionais.** Na subida,
> o launcher consulta `/slots` do 27B: usa `4/4` se ele estiver processando e `10/20` se estiver
> ocioso; falha da sonda também escolhe `4/4`. A validação real confirmou os dois perfis em
> `/proc/<pid>/cmdline`. O motivo e os números estão nas seções 5 e 10.2.
>
> **A mudança de 2026-10-05: compactação não para mais o processo.** Aumento de itens `completed`
> no `todowrite` conta como progresso mesmo sem escrita em arquivo. Laços são redirecionados e
> cópias literais do resumo geram erro visível, mas nenhum plugin altera `output.enabled`.
>
> **A correção de 2026-10-10: o redirecionamento ganhou degrau terminal de volta.** A mudança
> acima deixou o `guarda-recontexto.ts` sem nada depois do empurrão, e a
> `ses_ede682211ffe…` (agente `dotnet`, 27B) rodou 11 compactações e ~5h30 de GPU
> com 745 leituras e zero escrita, até o cancelamento manual. Recuperação do redirecionamento sozinho:
> 0 de 2 sessões. Hoje, se o ciclo seguinte ao redirecionamento também não escrever, o
> auto-continue é cortado (`output.enabled = false`); o `guarda-copia-resumo.ts` segue só
> avisando.
>
> **A mudança de 2026-10-07: o 9B não vê o que só acumula.** O 9B recopiava o resumo anterior
> quase inteiro a cada compactação, e gerar é ~97% do tempo dela. Pedir só as seções que mudaram
> não funcionou: ele ignorou em 5 de 5 compactações reais. Hoje o `resumo-delta.ts` manda o
> resumo anterior sem o corpo de `## Detalhes Importantes`, `### Concluído` e
> `## Arquivos Relevantes`; o 9B escreve ali só o novo, e o plugin junta tudo antes de gravar,
> então o 27B continua lendo o resumo inteiro. No replay da compactação real, 1.408 e 1.886
> tokens gerados contra 2.528. Afeta as seções 9.1, 9.3, 10.2 e 12; o detalhe está na seção 6.12
> do guia de plugins.
>
> **A mudança de 2026-10-07: a compactação redecide as threads.** A instância que nascia `4/4`
> por causa de um título de sessão ficava assim até o reaper, e compactava a 1,6–2,2 tok/s com o
> 27B parado. Agora toda compactação chama `POST /reavaliar/compactor` (`reavaliar_compactor` no
> `llama-launcher.sh`), que reinicia em `10/20` quando o perfil novo tem mais threads e o
> compactor está ocioso; nunca rebaixa. Launcher sem a rota (404) cai no `/start/compactor`.
> Afeta as seções 5.1, 9.2 e 10.2. Ao conferir no `journalctl`, filtre por
> `grep llama-launcher`, não por `-u`: linhas de subprocesso curto às vezes saem sem a unidade.
>
> **A mudança de 2026-10-08: driver NVIDIA trocado sem reboot derrubava o compactador.** Às 10:52
> o PackageKit atualizou os pacotes do driver de 595.91.07 para 595.99.02, com o módulo do kernel
> ainda em 595.91.07, e o `nvidia-smi` passou a escrever `Failed to initialize NVML:
> Driver/library version mismatch` no stdout. O `vram_free_mib` repassava esse texto, o
> `compactor_args` abortava em `set -u` e o `/start/compactor` rodava `setsid` sem comando. A
> `:8010` nunca subia, e de 11:11 a 11:50 toda compactação terminou em `Cannot connect to API`.
> Desde um commit anterior o `vram_free_mib` só devolve número, e sem leitura o 9B sobe em CPU
> pura. Até o reboot o prefill do 9B fica em CPU (34,8 tok/s medidos, contra ~550 na GPU), e um
> 27B que reinicie não consegue a GPU. Afeta as seções 1, 3.1, 5.1, 6 e 12 e a armadilha 11.
>
> **A mudança de 2026-10-08 (tarde): o resumo órfão.** A compactação das 11:11 que morreu em
> `Cannot connect to API` ficou pendente, e o "Continue" das 11:43 a refez com o pai errado: o
> resumo saiu ligado ao "Continue", e não ao pedido de compactação. O binário não reconhece
> resumo assim, nem como corte do histórico nem como `<prior-summary>`, e na compactação
> seguinte (12:14) o 9B recebeu esse resumo inteiro dentro do histórico e o devolveu byte a
> byte. Os turnos de 12:01 a 12:09 saíram do contexto sem resumo. Desde então o `resumo-delta.ts`
> usa o órfão como anterior e o tira do histórico do pedido. Afeta as seções 9.3 e 12 e a
> armadilha 12; o detalhe está na seção 6.12 e na armadilha 25 do guia de plugins.

---

## Sumário

1. [Hardware e restrições que mandam em tudo](#1-hardware-e-restrições-que-mandam-em-tudo)
2. [Arquitetura: quem roda onde](#2-arquitetura-quem-roda-onde)
3. [Instalação das ferramentas](#3-instalação-das-ferramentas)
4. [llama.cpp: o 27B de trabalho (`:8009`)](#4-llamacpp-o-27b-de-trabalho-8009)
5. [llama.cpp: o 9B de compactação (`:8010`)](#5-llamacpp-o-9b-de-compactação-8010)
6. [O launcher sob demanda (`:8011`) e o systemd](#6-o-launcher-sob-demanda-8011-e-o-systemd)
7. [Ollama (`:11434`): o que sobrou dele](#7-ollama-11434-o-que-sobrou-dele)
8. [OpenCode: providers, limites e compactação](#8-opencode-providers-limites-e-compactação)
9. [Como o 27B e o 9B trabalham juntos](#9-como-o-27b-e-o-9b-trabalham-juntos)
10. [O que foi testado e por que a opção atual venceu](#10-o-que-foi-testado-e-por-que-a-opção-atual-venceu)
11. [Configuração recomendada (resumo final)](#11-configuração-recomendada-resumo-final)
12. [Operação, verificação e diagnóstico](#12-operação-verificação-e-diagnóstico)
13. [Armadilhas conhecidas](#13-armadilhas-conhecidas)
14. [Sites oficiais](#14-sites-oficiais)

---

## 1. Hardware e restrições que mandam em tudo

| Item | Valor medido |
|---|---|
| CPU | Intel Core i7-12700H, 12ª geração: 6 P-cores + 8 E-cores, **20 threads** |
| RAM | 31 GiB (pente reinstalado em 2026-11-18), mais **16 GiB de swap** (`/swap.img`; a reinstalação de 2026-11-13 criou 8, ampliado em 2026-11-18 com `swapoff` → `fallocate -l 16G` → `mkswap` → `swapon`) |
| GPU | NVIDIA GeForce RTX 3070 Ti Laptop, **8.192 MiB** (7.842 utilizáveis) |
| Driver / CUDA | 595.99.02-open do Ubuntu (suporta até CUDA 13.2) / CUDA Toolkit **13.5.0** (`/usr/local/cuda-13` → `cuda-13.5`), reinstalado em 2026-11-13 |
| Vídeo do desktop | iGPU (o Xorg ocupa ~4 MiB da NVIDIA) |

Três restrições decidem quase todas as escolhas deste guia:

1. **A VRAM é o gargalo.** O 27B de trabalho ocupa ~6,6 GiB da GPU parado e chega a ~7,6 GiB
   durante o próprio prefill. Sobram poucas centenas de MiB para qualquer outro processo — e
   esse resto é exatamente o orçamento do buffer de prefill do 9B (~750 MiB, seção 5.2). Foi
   essa conta que empurrou o Ollama para fora: com o 27B no ar, **modelo nenhum do Ollama
   consegue usar a GPU** (ele exige no mínimo 457 MiB livres para considerá-la) e todo tag
   caía para CPU.
2. **A RAM é finita para dois modelos grandes.** O GGUF do 27B tem 17,9 GB e é lido por `mmap`.
   Somando o cache de prompt (`--cache-ram 16384`), o processo do 27B sozinho já foi medido em
   ~29,7 GB de memória residente mais swap. O 9B (5,68 GB no disco) cabe ao lado; um terceiro
   modelo de 20 GB — era o caso do `qwen3-coder30` em CPU, tag já removido — esgota o swap.
   O swap baixo logo depois da subida não dura: em 2026-10-01, com o 27B no ar havia 19h45 e o
   9B derrubado pelo `reaper`, o 27B sozinho tinha 17,6 GiB de RSS (12,6 do GGUF por `mmap` e
   4,8 anônimos) mais **10,9 GiB em swap**, e a máquina estava com **13,5 de 16 GiB** de swap
   usados. A parte anônima do processo (4,8 + 10,9 GiB) é do tamanho do `--cache-ram 16384`.
3. **Em CPU, a geração é limitada pela banda de memória, não pelo número de parâmetros.** Um
   modelo menor não fica proporcionalmente mais rápido (o 1.5B fez 36 tok/s de prefill contra
   44 do 9B na mesma CPU).

---

## 2. Arquitetura: quem roda onde

```
                          ┌───────────────────────────────┐
  opencode (wrapper       │  OpenCode 2.2.6 (TUI)         │
  ~/.local/bin/opencode) ─►  agente build/dotnet/python/  │
                          │  typescript, subagentes       │
                          │  general/explore              │
                          └──────┬──────────────┬─────────┘
          turno normal           │              │  compactação da sessão
                                 ▼              ▼
   :8009  llama-server  /opt/llama.cpp     :8010  llama-server  (binário do Ollama)
          Qwen3.8-27B UD-Q4_K_XL                  Qwen3.5-9B Q4_K_M
          GPU parcial (-ngl 99 + -ot)             pesos e KV em RAM (-ngl 0),
          ctx 65.536, KV q4_0, MTP                prefill na GPU (op offload), ctx 65.536
                 ▲                                       ▲
                 └────────── :8011 llama-launcher ───────┘   (sobe e derruba sob demanda)

   :11434 Ollama 0.32.13 — FORA do caminho de inferência desde 2026-09-30.
          Desde 2026-11-18 o compactador também saiu dele (usa o /opt).
          Único tag: nomic-embed-text.
```

| Porta | Serviço | Modelo | Papel |
|---|---|---|---|
| 8009 | `llama-server` (`/opt/llama.cpp`, build 12512) | Qwen3.8-27B UD-Q4_K_XL | agente principal das sessões locais e subagentes |
| 8010 | `llama-server` (`/opt/llama.cpp`, mesmo binário da 8009) | Qwen3.5-9B Q4_K_M | compactação das sessões Qwen3.8 |
| 8011 | `llama-launcher.sh` (unit systemd de usuário) | — | controle: `/start`, `/stop`, `/health` |
| 11434 | Ollama | `nomic-embed-text` (sem uso no OpenCode) | nenhum (o compactador saiu dele em 2026-11-18) |

Versões em uso: OpenCode **2.3.0** (conferida em 2026-11-14), Ollama **0.32.13**, CUDA **13.5.0** (desde 2026-11-13), `llama-server` de `/opt/llama.cpp`
**build 12512 (bba840882)** nas portas 8009 e 8010 (desde 2026-11-18; antes, build 10812 e o
`llama-server` empacotado pelo Ollama na 8010).
Os tipos v2 vêm dos pacotes `@opencode/*` instalados com o runtime; o pin legado
`@opencode-ai/plugin` 1.18.34 saiu do `package.json` na migração de 2026-10-12.

---

## 3. Instalação das ferramentas

### 3.1 Driver NVIDIA e CUDA

Driver proprietário da NVIDIA mais CUDA Toolkit 13 em `/usr/local/cuda-13`. O launcher precisa
das bibliotecas no `LD_LIBRARY_PATH`, e a unit systemd já o define (seção 6).

**Reinstalação de 2026-11-13 (Ubuntu 26.04): CUDA 13.5.0.** O repositório `ubuntu2604` da NVIDIA
só publica 13.3 ou mais novo, e o driver 595 declara até 13.2. O `llama-server` build 10812
(compilado com 13.0) rodou com a 13.5 pela compatibilidade de versão menor da série 13; desde
2026-11-18 o build é compilado com a própria 13.5 (seção 3.2). Medido:
o 27B carrega com 6.563 MiB de VRAM e o 9B faz prefill a 645,8 t/s. O `cuda-keyring` instala
um pin de **prioridade 600** para todo o repositório da NVIDIA, e com ele o apt preferiria o
driver de lá ao `nvidia-driver-595-open` do Ubuntu, que é o que casa com o
`linux-modules-nvidia-595-open` do kernel. Por isso o pin abaixo é obrigatório **antes** do
`apt-get update`:

```bash
sudo apt-get install ./cuda-keyring_1.1-1_all.deb      # repos/ubuntu2604/x86_64
sudo tee /etc/apt/preferences.d/00-nvidia-driver-so-do-ubuntu <<'PIN'
Package: nvidia-* libnvidia-* cuda-drivers* xserver-xorg-video-nvidia* libxnvctrl* *nvidia-open*
Pin: release l=NVIDIA CUDA
Pin-Priority: -1
PIN
sudo apt-get update
apt-get -s install cuda-toolkit-13-5 | grep -E '^Inst (nvidia-|libnvidia-)'   # tem de sair vazio
sudo apt-get install cuda-toolkit-13-5
```

```bash
nvidia-smi                                  # confere driver e VRAM
nvcc --version                              # confere CUDA 13.5
cat /proc/driver/nvidia/version             # módulo CARREGADO no kernel
modinfo -F version nvidia                   # módulo INSTALADO; se diferir do de cima, falta reboot
```

O driver vem por pacote do Ubuntu, e a atualização chega pelo PackageKit junto com as outras.
Ela só vale depois do reboot. Até lá o `nvidia-smi` falha, e nenhum processo novo consegue a
GPU (armadilha 11).

### 3.2 llama.cpp

O binário fica em `/opt/llama.cpp/` (`llama-server`, `llama-cli`, `llama-bench`,
`llama-gguf-split` e as `.so`, incluindo `libggml-cuda.so`) e serve as duas portas. O clone de
trabalho é `~/projects-research/llama.cpp`. Receita usada em 2026-11-18 (build 12512, ~5 min):

```bash
cd ~/projects-research/llama.cpp
git fetch --tags origin && git merge --ff-only b12512        # tag mais recente do dia
cmake -S . -B build-b12512 -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=86 -DCMAKE_CUDA_COMPILER=/usr/local/cuda/bin/nvcc \
  -DGGML_NATIVE=ON -DGGML_CUDA_FA=ON -DGGML_CUDA_GRAPHS=ON -DGGML_OPENMP=ON -DLLAMA_OPENSSL=ON \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_BUILD_MTMD=OFF \
  -DCMAKE_INSTALL_RPATH='$ORIGIN' -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
cmake --build build-b12512 -j 16 --target llama-server llama-cli llama-bench llama-gguf-split
build-b12512/bin/llama-server --version                     # build 12512 (bba840882)
```

Para trocar o `/opt`, com os dois modelos parados (`/health` com `ud4xl_running` e
`compactor_running` em `false`): copie `build-b12512/bin/.` com `cp -a` (preserva os symlinks
das `.so`) sem tocar no symlink `llama-launcher.sh`, confira `llama-server --version` e suba os
perfis pelo launcher. O `RUNPATH $ORIGIN` faz o binário achar as `.so` ao lado dele. Antes de
trocar, compare `llama-server --help` velho e novo: os flags do launcher precisam continuar lá.

> **Histórico:** o build 10812 **não abria** o GGUF do Qwen3.5 e falhava com
> `key qwen35.rope.dimension_sections has wrong array length; expected 4, got 3`. Por isso o
> 9B rodou no `llama-server` do Ollama até 2026-11-18. Os builds 12373 e 12512 carregam o modelo.

#### 3.2.1 Restaurar do backup do pendrive (feito em 2026-11-13)

O backup `llama.cpp-backup.zip` (23,7 GB) está em 6 partes no pendrive FAT32, e o `unzip` não lê
de pipe: junte num disco ext4 e confira o SHA256 antes de extrair.

```bash
U=/run/media/user/402B-7F9A/ubuntu; D=~/restore; mkdir -p $D
cat $U/llama.cpp-backup.zip.part-* > $D/llama.cpp-backup.zip
cd $D && grep 'llama.cpp-backup.zip' $U/SHA256SUMS | sha256sum -c
```

O zip traz `opt/llama.cpp/` (build 10812), os dois GGUF em `home/user/.ollama/imports/` e
cópias de `llama-launcher.sh`, `qwen35-compactor.jinja` e da unit. **Não** rode o
`unzip -o ... -d /` do `llama.cpp-RESTAURAR.txt` às cegas: ele sobrescreveria esses arquivos do
repositório com a versão do backup. Extraia-os num diretório de trabalho e compare com `cmp`
(em 2026-11-13 eram idênticos). O `/opt/llama.cpp` precisa existir e pertencer ao usuário
antes da extração, e isso exige `sudo`:

```bash
sudo mkdir -p /opt/llama.cpp && sudo chown user:user /opt/llama.cpp
unzip -q -o llama.cpp-backup.zip 'opt/*' -d /
unzip -q -n llama.cpp-backup.zip 'home/user/.ollama/*' -d /
LD_LIBRARY_PATH=/usr/local/cuda-13/lib64 /opt/llama.cpp/llama-server --version   # build 10812
```

O backup ainda traz o build 10812, que não abre o GGUF do 9B: depois de restaurar, recompile
pela receita da seção 3.2.

O RESTAURAR.txt diz que o CUDA já está presente, mas numa instalação nova não está: sem a seção
3.1, o binário falha com `libcudart.so.13: cannot open shared object file`.

### 3.3 Ollama

```bash
curl -fsSL https://ollama.com/install.sh | sudo OLLAMA_VERSION=0.32.13 sh
sudo install -D -m 0644 ~/.config/opencode/systemd/ollama-override.conf \
  /etc/systemd/system/ollama.service.d/override.conf
sudo systemctl daemon-reload && sudo systemctl restart ollama
ollama --version
```

Até 2026-11-18 a versão ficava fixada em 0.32.13 porque o compactador usava o `llama-server`
e o `cuda_v12/libggml-cuda.so` do Ollama. Hoje a `:8010` roda o binário do `/opt` e não depende
mais do Ollama.

### 3.4 OpenCode

```bash
curl -fsSL https://opencode.ai/install | bash
opencode --version
```

A configuração vive em `~/.config/opencode` (este repositório). A
receita completa de restauração, com symlinks e units, está no `README.md` desse diretório.
Depois de clonar, rode `bun install` (os tipos do SDK são necessários para o type-check dos
plugins) e `./bin/conferir-config.sh`, que precisa terminar com código 0.

**Dois falsos positivos do próprio script, corrigidos em 2026-10-14.** Até esta data ele
terminava com código 1 nesta máquina por dois defeitos seus — nenhum dos dois era problema de
configuração. Os dois estão consertados; o registro fica porque ambos falhavam de modo
silencioso e podem voltar.

*A resolução era contaminada pela sessão que rodava o script.* O que aquele bloco resolve é a
config **do repositório** — é o que o nome `RESOLVIDA_DO_REPO` promete, e é contra ela que o
bloco (5f) confere as listas de agentes do wrapper. Só que o `bin/opencode` exporta
`OPENCODE_CONFIG_CONTENT` (linhas 487 e 498) para aplicar o modelo do alias ao agente
primário, e o `api GET /api/config` mescla essa variável por cima da resolução. Rodado de
dentro de uma sessão `oc-claude-work`, o checker via `agent.dotnet.model` como
`anthropic/claude-opus-5` em vez do `llamacpp/qwen3.8-27b` declarado em `opencode.jsonc:780`,
e o (5f) acusava divergência nos dois sentidos:

```
FALHOU — wrapper: `dotnet` está em _AGENTES_DO_LOCAL do bin/opencode mas o agente `dotnet`
         não usa `llamacpp/qwen3.8-27b` no config resolvido
FALHOU — wrapper: o agente `dotnet` usa `anthropic/claude-opus-5` e não está em
         _AGENTES_DO_ALIAS do bin/opencode
```

O pre-commit roda fora da TUI e nunca viu isso; quem rodasse o script à mão, de dentro de uma
sessão, levava duas falhas inexistentes. A chamada passou a desexportar a variável
(`env -u OPENCODE_CONFIG_CONTENT`), e as duas invocações concordam. `_AGENTES_DO_ALIAS` está
deliberadamente vazia desde 2026-10-14 (`bin/opencode:763-767`), porque nenhum agente estático
declara o modelo do alias no config resolvido — a lista vazia é afirmação, não esquecimento.

*O extrator de alvos não entendia substituição de comando.* Os 11 hooks `gsd-*` do perfil
`.claude-work` começam com um resolvedor portátil de interpretador —
`"$(for n in "…/bin/node" "$(command -v node)" …; do …; done)" "…/hooks/gsd-x.js"`. O `shlex`
não entende `$(...)`: não levanta erro, apenas tokeniza errado, e devolvia como primeiro token
o fragmento `$(for n in ~/.nvm/versions/node/v22.15.0/bin/node $(command`, caminho
que nunca existiu em disco. Eram 14 `FALHOU` apontando para um `node` instalado e executável,
e com eles o script **reprovava o commit deste repositório**. Hoje um token com `$(` é tratado
como não conferível estaticamente — executá-lo para descobrir o alvo seria rodar código do
`settings.json` dentro do checker —, e o que passa a ser conferido é o alvo que de fato pode
sumir: o script do hook, sempre sob o config dir em exame. A verificação dele é por
EXISTÊNCIA, sem exigir bit de execução, porque quem o executa é o interpretador e
`gsd-config-reload.js` não precisa de `+x`. O perfil `.claude-work` saiu de 14 falhas para 26
comandos conferidos, e um hook apagado volta a reprovar — conferido caso a caso, inclusive o
alvo via `$CLAUDE_CONFIG_DIR` e o comando resolvido pelo `PATH`.

### 3.5 Modelos (GGUF)

Os GGUF ficam em `~/.ollama/imports/` com **nome estável**, nunca como caminho de blob do
Ollama: o hash do blob muda a cada re-pull, e o servidor só falha na próxima subida.

```bash
# 9B de compactação: Q4_K_M oficial da Unsloth (5,4 GB)
curl -sSL -C - -o ~/.ollama/imports/Qwen3.5-9B-Q4_K_M.gguf \
  https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-Q4_K_M.gguf

# 27B de trabalho: UD-Q4_K_XL da Unsloth (17,9 GB), do repositório unsloth/Qwen3.8-27B-GGUF
#   ~/.ollama/imports/Qwen3.8-27B-UD-Q4_K_XL.gguf  (base; fica para reverter)
# LoRA harness-hub/Qwen3.8-27B-opencode-adapted-GGUF@53ffbb1c (F16, 319 MB)
#   ~/.ollama/imports/Qwen3.8-27B-opencode-lora-F16.gguf
# Em produção: LoRA fundida no BF16 e requantizada com os tipos do UD (seção 10.4.1)
#   ~/.ollama/imports/Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf
```

Os GGUF acima são **todo** o inventário de modelos da máquina hoje (o imatrix da Unsloth fica em `qwen38-bf16-src/`, para refazer a fusão):

```
$ ls -la ~/.ollama/imports/
 5680522464  Qwen3.5-9B-Q4_K_M.gguf
17923394624  Qwen3.8-27B-UD-Q4_K_XL.gguf
  318802400  Qwen3.8-27B-opencode-lora-F16.gguf
17923394528  Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf
   13642656  qwen38-bf16-src/imatrix_unsloth.gguf
```

Nenhum `ollama pull`/`ollama create` faz parte da receita de restauração desde 2026-09-30: os
tags derivados (`qwen25-coder-15b-cpu`, `qwen3-coder30-cpu`, `qwen3-coder30-opencode`) foram
removidos junto com o provider, e os Modelfiles que os geravam só interessam a quem for
reconstituir o histórico da seção 10.

---

## 4. llama.cpp: o 27B de trabalho (`:8009`)

### 4.1 Linha de comando (`ud4xl_args()` no `llama-launcher.sh`)

```bash
/opt/llama.cpp/llama-server \
  --model ~/.ollama/imports/Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf \
  --alias qwen3.8-27b \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  --jinja -rea off --no-mmproj --no-ui --metrics \
  -ngl 99 -ot "$UD4XL_OT" -fit off \
  --flash-attn on \
  --ctx-size 65536 \
  --cache-ram 16384 \
  --cache-type-k q4_0 --cache-type-v q4_0 \
  --parallel 1 --cont-batching \
  --ubatch-size 1024 \
  --threads 12 --threads-batch 20 \
  --temp 0.8 --top-k 0 --top-p 1.0 --min-p 0.0 --presence-penalty 0 \
  --repeat-penalty 1.0 --repeat-last-n 256 \
  --port 8009 --host 127.0.0.1
```

### 4.2 O ponto central: offload por TIPO de camada, não por índice

O Qwen3.8-27B é um **híbrido denso** (não é MoE): dos 65 blocos, 48 são SSM (atenção linear,
estado de tamanho fixo) e 17 são de atenção completa, os únicos com KV cache, nas posições
3, 7, 11, …, 59, 63, 64 (`full_attention_interval = 4`).

`-ngl N` manda para a GPU as N **primeiras** camadas por índice. Com `-ngl 16` só 4 das 17
camadas de atenção iam para a GPU, e o KV das outras 13 ficava na CPU. A solução é
`-ngl 99` combinado com `-ot` (override de tensor) jogando **para a CPU** tudo o que não é
atenção, além do `output` e do `token_embd`:

```bash
UD4XL_OT='blk\.(0|1|2|4|5|6|8|9|10|12|13|14|16|17|18|20|21|22|24|25|26|28|29|30|32|33|34|36|37|38|40|41|42|44|45|46|48|49|50|52|53|54|56|57|58|60|61|62)\.=CPU,output\.weight=CPU,token_embd\.weight=CPU'
```

O `\.` no fim de cada alternativa é obrigatório: sem ele, `3` casaria `blk.30`.

### 4.3 Por que cada flag

| Flag | Motivo medido |
|---|---|
| `--ctx-size 65536` | janela de 49.152 matou três sessões por orçamento de contexto (2026-09-03) |
| `--cache-type-k/v q4_0` | com `-ot`, o KV quantizado é o que permite 64k dentro da VRAM |
| `--cache-ram 16384` | cache de prompt em RAM: **95,6%** dos tokens de prompt servidos do cache (3,41 M de 3,57 M), e cada turno reprocessa só o delta. Duas tentativas de baixar foram medidas e revertidas |
| `--spec-type draft-mtp --spec-draft-n-max 2` | o GGUF traz cabeça MTP; aceitação observada de 0,94 a 1,00 no log |
| `--threads 12 --threads-batch 20` | 12/20 contra 6/12: prefill empata, geração 4,61 contra 3,75 tok/s. Fixar em P-cores ficou dentro do ruído em sistema isolado |
| `taskset -c 0-11` (prefixo do launcher) | ±0% em sistema isolado; sob contenção externa (dotnet test, build pesado) isola das E-cores e recupera parte dos 30–50% perdidos em disputa de banda DDR5 (2026-12-29, seção 5.7) |
| `--ubatch-size 1024` | com o `-ot`, 1024 cabe; `-ub` maior subiu VRAM sem ganho que pagasse |
| `--parallel 1` | uma sessão por vez; mais slots dividiriam a janela |
| `--model …opencode-merged-UD-Q4_K_XL.gguf` | adapter treinado por RL dentro do OpenCode (`harness-hub/Qwen3.8-27B-opencode-adapted-GGUF@53ffbb1c) **fundido** nos pesos desde 2026-11-22. Com `--lora` em runtime (21/11) o adapter custava ~140 MiB de VRAM, a VRAM livre caía abaixo do piso de 1.000 MiB do compactor e o 9B ia para CPU, derrubando o 27B a ~1,2 tok/s. Fundido: VRAM igual à do base, bateria de 30 execuções: 15/15 resolvidas contra 11/15 do base, mediana de 47% do base (seção 10.4.1) |
| `--temp 0.8 --top-k 0 --top-p 1.0 --presence-penalty 0 --repeat-penalty 1.0` | sampler do card do adapter, com o qual ele foi treinado. Substituiu em 2026-11-21 o par `presence 1.5 / repeat 1.05`, que segurava o laço de tool call repetida do modelo base: re-medido com o adapter, o laço voltou em 4/12 gerações contra 5/12 do base com as penalidades (seção 10.4). `--repeat-last-n 256` fica, inerte com repeat 1.0 |

### 4.4 Desempenho real

- **Geração:** ~5–6 tok/s com contexto baixo, caindo para ~3,5 tok/s perto do gatilho de
  compactação. A regressão sobre 1.933 turnos reais dá
  `ms/token = 184,3 + 0,00284 × contexto`: a parte fixa (leitura de pesos) limita a
  ~5,4 tok/s, e a parte que cresce com o contexto vale ~30% do custo no gatilho.
- **Prefill de delta:** 165–195 tok/s em deltas de 1–1,5 mil tokens (log de 2026-09-25). Cada
  ida ao servidor custa ~2,7–2,9 s fixos de restauração de estado.
- **Em 30 dias:** 12.497 turnos, 175,9 h de parede, 2,6 tok/s efetivos de saída.
- **Com 15 GiB de RAM (2026-11-13, reinstalação):** 3,34 tok/s de geração já com o modelo
  carregado, porque o `vmstat` mostra o GGUF sendo relido do disco (~8 MB/s de `bi`) a cada
  token. A culpa é da RAM, não da configuração; os números acima valem com 31 GiB.
- **Com 31 GiB de novo (2026-11-18, build 12512):** 5,54 tok/s de geração numa resposta de
  256 tokens, MTP aceitando 157 de 194 (0,81). Mesma configuração.

---

## 5. llama.cpp: o 9B de compactação (`:8010`)

### 5.1 Linha de comando (`compactor_args()` no `llama-launcher.sh`)

```bash
/opt/llama.cpp/llama-server \
  --model ~/.ollama/imports/Qwen3.5-9B-Q4_K_M.gguf \
  --alias qwen35-9b-q4km \
  --host 127.0.0.1 --port 8010 --metrics \
  -ngl 0 \
  -c 65536 \
  --cache-ram 0 \
  -t "$t" --threads-batch "$tb" \
  -b 2048 -ub 1024 \
  -fa on \
  --parallel 1 \
  --spec-type none \
  --chat-template-file ~/.config/opencode/qwen35-compactor.jinja \
  -rea off --reasoning-budget 0 \
  --temp 0.2 --top-p 0.8 --top-k 20 \
  --presence-penalty 0.0 --repeat-penalty 1.05 --repeat-last-n 256
```

Se houver menos de **1.000 MiB de VRAM livre** no momento da subida, ou se o `nvidia-smi` não
conseguir medir, o launcher sobe o mesmo comando **com** `--device none` e
`-ub 2048`, ou seja, 100% CPU. Uma GPU ocupada ou ilegível torna a compactação mais lenta, mas
nunca a impede de carregar. A GPU ilegível só passou a ser coberta em 2026-10-08: antes, a
mensagem de erro do NVML chegava ao `compactor_args` no lugar do número e o 9B não subia
(armadilha 11).

Os valores `t` e `tb` vêm de `compactor_threads()`. Com o 27B ocioso são `10/20`, o perfil
rápido do 9B. Se `/slots` mostrar `is_processing:true`, são `4/4`: a geração concorrente do
27B fica em 5,06 tok/s, contra 0,78 tok/s sob `10/20` e 6,35 tok/s sozinho. Resposta ausente ou
inválida de `/slots` escolhe `4/4`; `COMPACTOR_THREADS` explícito continua tendo precedência.

**Com o vigia ativo, `10/20` sempre (2026-11-23).** Se `systemctl --user is-active
prioridade-27b.service` responde `active`, o 27B ocupado não leva mais a `4/4`: o vigia já pausa
o 9B enquanto a `:8009` calcula (seção 6), então o perfil defensivo não protegia nada. A
ordem da decisão é: `COMPACTOR_THREADS` → sonda falhou (`4/4`) → vigia ativo (`10/20`) → 27B
ocupado (`4/4`) → ocioso (`10/20`). O log registra `motivo=vigia prioridade-27b ativo`. Bancada
com o 27B ocioso, geração em t/s (A1/A2): `4/4` 4,88/4,74 · `6/20` 5,50/4,88 · `8/20`
5,88/5,14 · `10/20` 5,86/5,95; log em `~/.local/share/llama-launcher/threads-20261123.log`.

**A compactação refaz a decisão (2026-10-07; ampliada em 2026-10-23).** Na época, títulos
de sessão também podiam subir o compactor; desde 15/10, `small_model` usa Haiku 4.5. Em 2026-10-07 ele subiu `4/4` às 15:15,
com o 27B ocupado, e as compactações seguintes da sessão rodaram nessa instância com o 27B parado
à espera delas: 2,2 e 1,6 tok/s de geração, contra 3,3–4,0 nas instâncias `10/20` do mesmo dia
(19 e 28 min em vez de ~11). Agora o `plugin/llama-launcher.ts` chama `POST /reavaliar/compactor`
no hook `model.request` com `kind: "compaction"` da v2 (no caminho legado, `chat.params`),
mesmo com a `:8010` de pé. O `reavaliar_compactor` redecide e reinicia **só para subir** de perfil, e só com o servidor
ocioso. Nunca rebaixa, porque um `4/4` nesse instante pode ser a cauda do turno do próprio
chamador. Launcher sem a rota (404) cai no `/start/compactor` de sempre.

### 5.2 O truque de 2026-09-25: prefill na GPU com `-ngl 0`

> Desde 2026-11-18 o binário é o do `/opt`, com CUDA linkada: o `GGML_BACKEND_PATH` abaixo é
> histórico. O mecanismo (`-ngl 0` + op offload) é o mesmo. A/B com prompt de 9.180 tokens:
> Ollama 706 t/s prefill / 4,9 t/s decode / 920 MiB; `/opt` b12512 752 / 5,7 / 888 MiB.

O `llama-server` do Ollama nunca carregava o backend CUDA sozinho (todo log abria com
`no usable GPU found`), porque procura backends só ao lado do executável e o
`libggml-cuda.so` mora em `cuda_v12/`. Apontando `GGML_BACKEND_PATH` para ele e mantendo
`-ngl 0`:

- **pesos e KV continuam em RAM**: nenhuma camada vai para a GPU;
- a GPU recebe **só as multiplicações de lote grande do prefill** (op offload);
- a geração continua em CPU.

Custa pouca VRAM, e é o único jeito de usar a GPU sem disputar a VRAM do 27B:

| `-ub` | VRAM do 9B | prefill | 23k tokens |
|---|---|---|---|
| 256 | 346 MiB | 192,9 t/s | 120 s |
| 512 | 466 MiB | 313,3 t/s | 74 s |
| **1024** (escolhido) | 496 MiB (752 MiB com `-c 65536`) | **549,9 t/s** | **42 s** |
| 2048 | 774 MiB | 708,7 t/s | 33 s |
| CPU pura (`-ub 2048`) | 0 | 25–34 t/s | ~14 min |

O `-ub 1024` custa 30 MiB a mais que o 512 e quase dobra o prefill. O 2048 renderia mais, mas
com `-c 65536` passaria do orçamento: com o 27B em ~6,6 GiB sobram ~420 MiB, e o pico do 27B
(6.848 MiB) ainda precisa caber.

### 5.3 Por que cada flag

| Flag | Motivo medido |
|---|---|
| binário do `/opt` (desde 2026-11-18) | o build 12512 carrega o GGUF do Qwen3.5 e, contra o do Ollama, deu +6% de prefill e +16% de decode com 32 MiB a menos de VRAM. Queda para CPU por `--device none` |
| `-c 65536` | com 40.960 houve dois `ContextOverflowError` em 7 dias, com resumo **vazio**. O KV custa 32 KiB/token em f16 (só 8 das 32 camadas têm KV): 2,1 GiB a 64k; em `q8_0`, cerca da metade |
| `--cache-type-k/-v q8_0` (desde 2026-10-23) | com o prefill na GPU, quem manda é o decode, e o KV inteiro é lido a cada token: **+55% de decode** (2,77 → 4,30 t/s, payload de 49.981 tokens), RssAnon 2.544 → 1.591 MiB, resumo com similaridade 0,995 e todas as seções. A reprovação de 09-10 (-21% de prefill) era do prefill em CPU |
| `--cache-ram 0` | cada compactação é um prompt diferente; `--cache-reuse` não é suportado nesse contexto |
| `-t/--threads-batch` condicionais | `10/20` com o 27B ocioso maximiza o prefill do 9B; `4/4` com o 27B processando preserva 5,06 de 6,35 tok/s dele. Falha da sonda cai para `4/4`. Com o `prioridade-27b.service` ativo, sempre `10/20` (+23% de geração; 2026-11-23) |
| `--parallel 1` | com 4 slots a janela era dividida; 1 slot deu +12% de prefill |
| `--spec-type none` | `draft-mtp` no 9B em CPU: **7 a 10× mais lento** (0,65–0,88 contra 6–8 tok/s) |
| `--chat-template-file` | cópia fiel do template do GGUF com **uma** linha trocada (a 85): o original levanta `System message must be at the beginning`, e o OpenCode manda mensagem de sistema no meio da conversa |
| `-rea off --reasoning-budget 0` | resumo não precisa pensar; com o template próprio, o `--reasoning-budget 0` é o que desliga o `enable_thinking` |
| `--temp 0.2` e penalidades | sampler estável para resumo |

### 5.4 Desempenho real em produção (log de 2026-09-25)

| Caminho | n | Entrada | Prefill | Geração | Total |
|---|---|---|---|---|---|
| CPU (antes de um commit anterior) | 6 | 7–14 mil tokens | ~35 t/s | 5,0–7,1 t/s | 481–897 s |
| GPU op offload | 5 | 13–27 mil tokens | **474–609 t/s** | 3,0–3,7 t/s | 363–606 s |

Na bancada controlada (payload p50 real de 23.212 tokens, 2 réplicas) o tempo total caiu de
**1.273 / 1.259 s** em CPU para **393 / 401 s** na GPU, com geração empatada e todas as seções
do resumo presentes.

> Em produção a geração nas compactações da GPU ficou menor (3,0–3,7 contra 5,0–7,1 t/s). As
> entradas dessas compactações eram quase o dobro das de CPU, e a atenção fica mais cara com o
> contexto. Isso ainda não foi isolado; a bancada, com entrada fixa, deu empate.

Nessa medição de setembro, o custo restante era principalmente a **geração** (~1,2–2 mil
tokens a 3–5 tok/s). O custo não é fixo: depende do tamanho do resumo, do contexto e da
concorrência. A amostra de outubro abaixo registra outro regime.

---

### 5.5 Ajustes aplicados em 2026-10-23 e como verificar

Antes da alteração, as últimas 20 execuções concluídas do `llama-server-compactor.log`
tinham as seguintes medianas: entrada **53.808 tokens**, prefill **103,35 s**, geração
**772,85 s** e saída **1.392 tokens**. A mediana da parcela de geração no processamento
era **87,61%**. São observações anteriores à mudança, não um benchmark de ganho.

Na execução observada em 23/10 às 13:45, o compactador nasceu `4/4` porque o 27B estava
ocupado. Às 13:50, o launcher já desejava `10/20`, mas registrou que o compactador estava
ocupado e manteve o perfil. A nova `compactor_threads_para_compactacao()` consulta o perfil
antes do despacho e, se obtiver `4/4`, faz até três novas consultas, separadas por dois
segundos. São até seis segundos de espera deliberada, além do tempo das sondas. Se o 27B
continuar ocupado ou a sonda falhar, mantém `4/4`; um `COMPACTOR_THREADS` explícito dispensa
a espera. O launcher só reinicia um compactador ocioso para aumentar threads. Não muda
threads no meio da geração, não rebaixa um perfil existente e não elimina a fila de
`--parallel 1`.

O plugin passou a reduzir entradas grandes para um alvo suave de **40.960 tokens**, pedir
resumos concisos e escrever os parâmetros do 9B no corpo HTTP final. O contrato completo,
incluindo o teto real de **57.344 tokens de entrada**, está na
[seção 10.1.1 do guia de plugins](guia-plugins-opencode-local.md#1011-contrato-efetivo-da-compactação-local-na-v2-2026-10-23).

---

### 5.6 Confirmação de 2026-10-24: o prefill não é o gargalo, e o swap mexe na geração

Quinze compactações do `llama-server-compactor.log`, todas pelo caminho CUDA — as oito subidas
do dia registraram `compactor prefill na GPU (1182 MiB livres, piso 1000), -ub 1024` no journal:

| | tokens | tempo | taxa | parcela |
|---|---|---|---|---|
| prefill | 45.984 | 77 s | **597,7 t/s** | 13,3% |
| geração | 1.798 | 500 s | **3,60 t/s** | **86,7%** |

Os 86,7% reproduzem por outro caminho a mediana de 87,61% da seção 5.5, e fecham a questão de
onde está o tempo. **Subir `-ub` para 2048 não compensa**: a tabela de 5.2 dá +29% de prefill
(549,9 → 708,7 t/s), o que vale 17 s de um total de 576 s — 2,9% —, e leva o processo de 752
para ~1.030 MiB de VRAM contra os **1.344 MiB que sobram no pico medido do `ud4xl`** (6.848 de
7.842 MiB, armadilha 4). Um `cudaMalloc failed` derruba o perfil para prefill em CPU, 25–34 t/s,
~23 min para 46 mil tokens: arrisca-se 20 min para ganhar 17 s.

**O achado novo está na geração.** Na mesma amostra, as cinco compactações anteriores geraram a
**209–212 ms/token (4,70–4,78 t/s)** e a última a **277,81 ms/token (3,60 t/s)** — 23% de
regressão, com 13,7 de 15 GiB de swap em uso e **3,4 milhões de major faults** no processo do
9B. Não é flag: é o working set de 6,6 GB do 9B disputando RAM com os ~20 GiB de RSS do 27B numa
máquina de 31 GiB (armadilha 3). Recuperar isso vale ~100 s por compactação, seis vezes o que o
`-ub 2048` ofereceria — e é a melhor justificativa medida para o `reaper-compactor` existir.

**Ativação:** depois de editar o shell, recarregue somente `llama-launcher.service` e confira
`args_stale: false` em `GET :8011/health`. A unidade usa `KillMode=process`, preservando os
servidores dos modelos; a alteração do plugin depende de uma nova instância do OpenCode
carregar o arquivo. Abrir outra conversa numa instância antiga não comprova recarga. Na
aplicação de 23/10, os PIDs dos dois modelos foram preservados e as sessões ativas não foram
reiniciadas.

```bash
# Somente leitura: configuração carregada, threads escolhidas e tempos separados.
curl -s http://127.0.0.1:8011/health
journalctl --user -u llama-launcher.service --no-pager -n 100
rg 'compactação:' ~/.local/share/llama-launcher/plugin.log | tail -n 10
rg 'prompt eval time|eval time' ~/.local/share/llama-launcher/llama-server-compactor.log | tail -n 20
```

**O que ficou igual:** `-ngl 0`, prefill com op offload quando o backend CUDA é selecionado,
`-b 2048`, `-ub 1024` nesse caminho, Q4_K_M, KV f16, `--cache-ram 0` e `--spec-type none`.
(O KV passou a `q8_0` mais tarde no mesmo dia; ver a tabela de flags da seção 5.)
A GPU tinha **347 MiB livres** na consulta, insuficientes para presumir segurança de um
microbatch maior. O 9B tinha cerca de **1,5 MiB em swap**, apesar do swap global cheio;
o swap global, sozinho, não demonstrava paginação do compactador.

**Validação da implementação:** 80 testes Bun passaram (72 existentes e 8 novos), além de
`tsc --noEmit`, `bash -n`, suíte shell e `git diff --check`. ShellCheck não ganhou ocorrências;
as três anteriores permanecem. Ainda falta comparação pareada de compactações reais para
medir latência e fidelidade semântica do resumo após o corte da entrada.

### 5.7 2026-12-29: contenção externa + swap derrubam a geração em 34%; limpeza devolve o número

Medido numa sessão com o `ProjetoE.Persistence.IntegrationTests` do `dotnet` disputando CPU
(62% sustentado, 30 min) e com **942 MiB do processo do 27B em swap** apesar de 23 GiB
disponíveis:

| Estado | Taxa TG | Contexto |
|---|---|---|
| Em contenção (durante request real, `n_gen=1.781/8.192`) | **3,82 tok/s** | `swappiness=60`, threads do 27B migrando entre P (0–11) e E-cores (12–19), `VmSwap=942 MiB`, `dotnet test` em P-core |
| Limpo (prompt fixo 128 tokens, sem contenção) | **5,81 tok/s** (+52%) | `swappiness=10`, `swapoff -a && swapon -a`, `dotnet test` encerrado, `taskset -apc 0-11` no PID vivo |
| Limpo + `taskset` persistido no launcher (novo spawn) | **5,78 tok/s** | mesmo acima, com o prefixo `/usr/bin/taskset -c 0-11` no `ud4xl_args()` do `llama-launcher.sh` |

**O que o número reafirma:** a geração está no limite de banda da DDR5 (ver cabeçalho do
`llama-launcher.sh`, seção "TETO REAL"), então pinagem em P-cores sozinha não move o número.
O ganho veio de **tirar quem disputava a mesma banda**: processo em P-core com 62% sustentado
e página do modelo em swap (page fault durante decode custa milissegundos por token).

**Aplicado permanentemente:**

- `/etc/sysctl.d/99-llm-swap.conf` com `vm.swappiness=10`; o default de 60 permite o kernel
  jogar páginas quentes do GGUF para swap quando há pressão transitória de outro app.
- `taskset -c 0-11` como prefixo em `ud4xl_args()` do `llama-launcher.sh`. Em isolamento é
  ±0% (confirmado nas duas medições acima — 5,81 vs 5,78 tok/s está no ruído), mas sob
  contenção impede que threads caiam em E-core, onde o clock máximo é 3,5 GHz contra 4,6–4,7
  dos P-cores. A conferência é `grep Cpus_allowed_list /proc/$(cat
  ~/.local/share/llama-launcher/llama-server-ud4xl.pid)/status` — deve dar `0-11`.
- Hábito: antes de culpar flag do servidor, rodar
  `awk '/VmSwap/{print}' /proc/$(cat ~/.local/share/llama-launcher/llama-server-ud4xl.pid)/status`
  e `ps aux --sort=-%cpu | head -5`. Se o 27B tem swap > 0 ou um processo em user space
  passou de 50% CPU por mais de ~10 min, o gargalo está fora do llama-server.

**`--mlock` testado e descartado neste host.** O flag garantiria que páginas do modelo não
voltassem para swap sob pressão futura, mas:

1. `RLIMIT_MEMLOCK` user default é 8 MiB; o modelo precisa de ~16 GiB. Sem elevar, `mmap +
   mlock` falha silencioso e `VmLck` no `/proc/<pid>/status` fica em 0.
2. Elevar via `setcap cap_ipc_lock+ep /opt/llama.cpp/llama-server` colocaria o binário em
   modo seguro do dynamic linker, que **ignora `LD_LIBRARY_PATH`**. A unit do launcher
   exporta `LD_LIBRARY_PATH=/usr/local/cuda-13/lib64:/usr/local/cuda-13/lib`; sem esse path,
   `libcudart` não carrega e o servidor cai antes do primeiro token.
3. Elevar via `/etc/security/limits.d/` exige `sudo` e logout/relogin para a sessão do user
   pegar o novo hard limit.

Com `swappiness=10` + `--cache-ram 16384` mantendo o prompt cache em RAM, o retorno marginal
do `--mlock` ficou abaixo do custo de contornar as três armadilhas acima.

## 6. O launcher sob demanda (`:8011`) e o systemd

`~/.config/opencode/llama-launcher.sh` é um daemon em bash que escuta na `:8011` e sobe ou
derruba os dois `llama-server`. `/opt/llama.cpp/llama-launcher.sh` é symlink para ele, e o
arquivo **original** é o de `~/.config/opencode` (versionado). Edite sempre esse.

```bash
curl -s localhost:8011/health                 # estado, VRAM livre, args efetivos, RAM/swap
curl -X POST localhost:8011/start/ud4xl       # sobe o 27B
curl -X POST localhost:8011/start/compactor   # sobe o 9B
curl -X POST localhost:8011/stop/compactor
```

O `/health` lê os argumentos **do `/proc/<pid>/cmdline`**, não do arquivo, e marca
`args_stale: true` quando o script foi editado depois da subida do daemon. O `vram_free_mib`
vem `null` quando o `nvidia-smi` não mede (até 2026-10-08 vinha o texto do erro, e o JSON saía
inválido). Depois de editar:

```bash
systemctl --user restart llama-launcher.service
```

Unit `~/.config/systemd/user/llama-launcher.service` (o essencial):

```ini
[Service]
Environment=LD_LIBRARY_PATH=/usr/local/cuda-13/lib64:/usr/local/cuda-13/lib
ExecStart=/opt/llama.cpp/llama-launcher.sh
Restart=always
RestartSec=3
KillMode=process                 # o llama-server sobrevive ao restart do launcher
ExecStopPost=/bin/sh -c 'pkill -f "^nc -lN 8011" || true'   # libera a porta de controle
```

**Prioridade ao 27B (desde 2026-11-23).** `~/.config/systemd/user/prioridade-27b.service`
roda `bin/prioridade-27b.sh` (`Restart=always`). A cada 1 s, se a `:8009` e a `:8010` estão
processando, o vigia pausa o compactor com `SIGSTOP`; quando a `:8009` fica ociosa (ou sai do
ar), retoma com `SIGCONT`. Ao subir, e ao sair, ele sempre retoma, para o compactor nunca
ficar congelado. Com o compactor pausado, o `/health` da `:8010` não responde; o reaper
interpreta isso como "fora do ar" e não derruba nada. Um `/stop/compactor` durante a pausa
responde `still_running` e o processo só termina quando o vigia o retoma.

Desde 2026-12-22 o vigia só manda sinal se o PID do pidfile for de um `llama-server`
(`pid_compactor`). O pidfile sobrevive ao reboot, e o PID gravado pode passar a ser de outro
programa: sem a conferência, o `SIGCONT` da subida iria para ele (seção 6.1).

**A própria sessão não é pausada (desde 2026-11-24).** O hook `http.request` do
`plugin/llama-launcher.ts` grava o `sessionID` do último pedido local ao 27B em
`~/.local/share/llama-launcher/dono-27b` e o da última compactação local em `dono-compactor`.
Quando os dois coincidem, o vigia não pausa o 9B — e retoma um 9B que já tinha pausado —,
porque a compactação em segundo plano é da sessão que está usando o 27B: pausá-la só move o
trabalho para depois do gatilho, quando a sessão fica parada esperando. Arquivo ausente ou vazio
mantém a pausa de antes. Subagentes têm `sessionID` próprio e continuam pausando o 9B. Teste em
`tests/prioridade-27b.test.sh`. Na primeira compactação com a regra, o log do vigia ficou sem
nenhuma pausa, o resumo ficou pronto 6 min antes do gatilho e a espera bloqueada foi 0 s.

```bash
systemctl --user status prioridade-27b.service
journalctl --user -u prioridade-27b.service -f     # "pausado PID …" / "retomado PID …"
systemctl --user disable --now prioridade-27b.service   # reverter
```

**Quem chama o launcher é o próprio OpenCode**, pelo plugin `plugin/llama-launcher.ts`: no
gancho `chat.params`, antes da requisição sair, ele confere se o modelo pedido
(`qwen3.8-27b` ou `qwen35-9b-q4km`) está no ar e o sobe se não estiver. O plugin também
descarrega o Ollama antes e depois da carga do 27B e tenta a subida uma segunda vez; essa
retentativa preserva a defesa contra qualquer processo que tome a GPU durante a alocação.

> **Para testar à mão, use outra porta (ex.: `:8012`).** O launcher adota qualquer
> `llama-server` que esteja na porta do perfil, e um `/stop/compactor` mataria o seu servidor
> manual na `:8010`.

### 6.1 O ciclo de parada, e o estado que não existia antes de 2026-10-24

`stop_model` manda **SIGTERM** e espera até 10 s (20 × 0,5 s). As saídas:

| Saída | Quando | Pidfile |
|---|---|---|
| `stopped` | o processo saiu dentro dos 10 s | removido |
| `already_dead` | o PID não aceitou o sinal — já morto, ou de outro dono | removido |
| `killed` | **novo em 24/10**: TERM ignorado por 10 s **e** a porta já sem LISTEN | removido |
| `still_running` | TERM ignorado com a porta ainda escutando, ou sobrevivência ao próprio KILL | **mantido** |

A escalada para `SIGKILL` é estreita de propósito. A regra geral continua sendo *não* forçar:
um servidor que ignora TERM pode estar gravando estado, e matar à força é decisão do operador.
Ela deixa de valer no instante em que o socket de **LISTEN** cai, porque o `llama-server` fecha
esse socket como primeiro ato do teardown — processo vivo com a porta sem LISTEN é saída em
curso, não servidor ocupado, e nesse estado ele não atende ninguém.

**O incidente que pagou por isso** (journal do `reaper-compactor` + `llama-server-compactor.log`):

```
14:31:20  reaper-compactor: "ocioso há 390s (teto 5min)" → POST /stop/compactor
14:31:20  llama-server :8010: "cleaning up before exit..."   ← último byte do log
14:31:22  plugin de OUTRA sessão: compactação {"antes":54212,"depois":43842}
14:31:30  stop_model desiste: still_running, pidfile MANTIDO, sem SIGKILL
```

O `reaper` derrubou o 9B **2 s antes** de chegar uma compactação — corrida inerente a ele e
barata, porque a subida custa ~13–20 s. Caro foi o estado que sobrou: as 8 threads em
`futex_wait_queue`, o LISTEN fechado, um socket ESTAB órfão do cliente e 6,5 GiB de RSS presos.
O processo ignorou SIGTERM por 11 min e morreu em 1 s com SIGKILL, o que classifica o estado
como **deadlock de saída**, não shutdown demorado. Com o pidfile mantido, `start_model` passou a
responder `already_running` e `reavaliar_compactor` — que descartava a saída do stop com
`>/dev/null` — devolveu HTTP 200 sem ninguém escutando na porta. A compactação ficou presa até
o operador intervir (o lado do cliente está no
[guia de plugins, 6.1](guia-plugins-opencode-local.md#61-llama-launcherts--sobe-o-servidor-sob-demanda)).

Daí as três guardas de hoje, todas presas por teste em `tests/llama-launcher.test.sh`:

- **`zumbi_sem_listen`** — PID vivo **+** porta sem LISTEN **+** ainda é um `llama-server`
  **+** idade ≥ `ZUMBI_IDADE_MIN_S` (90 s, ajustável por env). As quatro condições são
  necessárias: entre o `exec` e o primeiro `accept` todo servidor fica legitimamente
  vivo-sem-LISTEN enquanto carrega o modelo (12,9 s medidos no 9B, 14 s no 27B), e sem o piso a
  guarda mataria a própria subida. Os 90 s são 4,5× a pior carga medida e cabem dentro dos 120 s
  que o `garantirCompactor` espera, então a recuperação acontece na mesma compactação que
  encontrou o zumbi. A checagem `e_llama_server` antes do sinal é a mesma do caminho de adoção,
  e pelo mesmo motivo: o PID gravado no arquivo pode ter sido **reciclado** pelo kernel, e um
  `SIGKILL` no processo errado não se desfaz.
- **`reconciliar_pidfile`** — passou a tratar zumbi como morto: `SIGKILL`, pidfile removido,
  retorno 1. Antes ele só cobria o caso inverso (pidfile órfão com a porta ocupada).
- **`reavaliar_compactor`** — lê a saída do `stop_model` e **aborta** o reinício em
  `still_running`, em vez de cair num `start_model` que responderia `already_running`.

**O caso que essas guardas não cobriam: PID reciclado (2026-12-22).** Os pidfiles ficam em
`~/.local/share/llama-launcher/`, que sobrevive ao reboot. Depois de um boot às 15:22, o
`llama-server-ud4xl.pid` ainda dizia `15753`, número que o kernel já tinha dado a uma thread do
Slack. `kill -0` aceita ID de thread, então o `is_running` dizia "vivo"; `zumbi_sem_listen` via que
não era um `llama-server` e, corretamente, não matava nada; e o `reconciliar_pidfile` devolvia
"está tudo certo". Resultado: `/start/ud4xl` respondeu `already_running` com a `:8009` vazia, e o
plugin esperou 300 s por um servidor que nunca foi iniciado. Pelo mesmo caminho, um
`/stop/ud4xl` teria mandado SIGTERM ao programa errado.

O `is_running` agora só responde sim se o PID existe **e** o `cmdline` é de um `llama-server`
(`e_llama_server`). Com o pidfile velho tratado como morto, o start sobe o servidor e regrava o
arquivo. A regressão está em `tests/llama-launcher.test.sh` ("PID reciclado").

---

## 7. Ollama (`:11434`): o que sobrou dele

> **Desde 2026-09-30 o Ollama não serve mais nenhum modelo ao OpenCode**, e desde 2026-11-18
> também não fornece mais o binário do compactador da `:8010` (que passou para o `/opt`, build
> 12512). Um upgrade dele não derruba mais a compactação.
>
> `ollama list` hoje:
>
> ```
> NAME                      ID            SIZE    MODIFIED
> nomic-embed-text:latest   0a109f422b47  274 MB  6 months ago
> ```
>
> Esse tag é resto de um experimento de embeddings e não é chamado por agente nenhum. As
> subseções 7.1 e 7.2 abaixo ficam como **histórico**: o override segue no disco (e segue
> valendo se alguém voltar a carregar modelo por lá), e a tabela de tags registra o arranjo
> que existiu até 2026-09-29, porque as seções 9 e 10 se referem a ele.

### 7.1 Override do serviço (`/etc/systemd/system/ollama.service.d/override.conf`)

```ini
[Service]
Environment="CUDA_VISIBLE_DEVICES=0"
Environment="OLLAMA_HOST=127.0.0.1"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_KEEP_ALIVE=60m"
Environment="OLLAMA_FLASH_ATTENTION=1"
```

- `MAX_LOADED_MODELS=1`: com o 27B segurando a VRAM, o Ollama vê a GPU como inutilizável e
  mantém **um runner só** qualquer que seja o valor. Subir para 2 foi testado e não mudou nada.
- `KV_CACHE_TYPE=q8_0`: metade da memória de KV. Ele já força a flash attention, e o `=1`
  explícito existe para que ela não caia junto se alguém voltar o KV para f16.
- `KEEP_ALIVE=60m`: o reload dos tags grandes custa dezenas de segundos.
- `OLLAMA_NUM_GPU` **não existe** no Ollama. Não reintroduza.
- O arquivo tem espelho versionado em `~/.config/opencode/systemd/ollama-override.conf`, e o
  `bin/conferir-config.sh` reprova o commit quando o espelho e o `/etc` divergem.

### 7.2 Tags que existiram até 2026-09-29 (histórico)

| Tag | Modelfile | Papel que tinha | Situação |
|---|---|---|---|
| `qwen25-coder-15b-cpu` | `FROM qwen2.5-coder:1.5b`, `num_gpu 0`, `num_ctx 16384`, `num_keep 512` | `small_model` (título de sessão) | removido; o papel passou pelo 9B e hoje está no Haiku 5.5 |
| `qwen3-coder30-cpu` | `FROM qwen3-coder30-opencode`, `num_gpu 0` | subagentes `general`, `explore`, `geral`, `editor` | removido; `general`/`explore` foram para o 27B e `geral`/`editor` deixaram de existir |

`num_gpu 0` não era preferência: com o 27B no ar, até um tag com 0 camadas na GPU pedia buffer
de compute em CUDA e morria em `cudaMalloc failed`. Só o tag 100% CPU carregava — e foi essa
restrição, somada às duas abaixo, que tornou o arranjo insustentável.

> **Truncamento silencioso do Ollama:** o `num_ctx` do Modelfile manda e o da requisição não o
> sobrepõe. Prompt acima da janela é cortado sem erro na API (medido: 26 mil tokens enviados,
> 16.640 lidos), e o `limit.input` do `opencode.jsonc` tinha de ficar abaixo disso. Foram 18
> cortes em 7 dias no tag do `small_model`, e é o motivo direto da troca: um servidor
> `llama-server` devolve erro de contexto em vez de cortar calado.

---

## 8. OpenCode: providers, limites e compactação

### 8.1 Providers locais (`~/.config/opencode/opencode.jsonc`)

```jsonc
"provider": {
  "llamacpp": {
    "npm": "@ai-sdk/openai-compatible",
    "options": { "baseURL": "http://localhost:8009/v1", "apiKey": "llamacpp",
                 "headerTimeout": 1800000 },
    "models": {
      "qwen3.8-27b": {
        "id": "qwen3.8-27b",
        "options": { "parallel_tool_calls": false,
                     "chat_template_kwargs": { "enable_thinking": true, "reasoning_effort": "low" } },
        "tool_call": true, "reasoning": true,
        "capabilities": { "reasoning": { "supported": true, "effort": ["low"] } },
        "variants": {
          "low": {
            "options": { "parallel_tool_calls": false,
                         "chat_template_kwargs": { "enable_thinking": true, "reasoning_effort": "low" } },
            "reasoning": true,
            "capabilities": { "reasoning": { "supported": true, "effort": ["low"] } }
          },
          "exec": {
            "options": { "parallel_tool_calls": false,
                         "chat_template_kwargs": { "enable_thinking": false } },
            "reasoning": false,
            "capabilities": { "reasoning": { "supported": false } }
          }
        },
        "limit": { "input": 61440, "context": 65536, "output": 8192 }
      }
    }
  },
  "compactor": {
    "npm": "@ai-sdk/openai-compatible",
    "options": { "baseURL": "http://localhost:8010/v1", "apiKey": "compactor",
                 "headerTimeout": false },
    "models": {
      "qwen35-9b-q4km": {
        "id": "qwen35-9b-q4km",
        "tool_call": false, "reasoning": false,
        "limit": { "input": 40960, "context": 65536, "output": 8192 }
      }
    }
  }
}
```

São **estes dois** os providers locais — o `"ollama"` que existia aqui foi removido em
2026-09-30, junto com a entrada dele em `enabled_providers`, que hoje lista
`anthropic`, `openai`, `llamacpp` e `compactor`.

- `headerTimeout: 1800000` (30 min) no `llamacpp`: o default de 300.000 ms matou 16 turnos
  legítimos num só dia, com prefill acima de 50 mil tokens.
- `headerTimeout: false` no `compactor`: uma compactação na fila não pode ser perdida por
  timeout, porque isso deixa o resumo vazio.
- Os `apiKey` são literais exigidos pelo SDK e ignorados pelos servidores locais.
- Na configuração legada, `compactor.limit.input` é **40.960** contra 61.440 do 27B. Na v2,
  a identidade pública continua sendo a do 27B; não se deve presumir que limites ou timeouts
  do provider `compactor` foram herdados apenas por trocar a URL. Desde 23/10, o plugin
  aplica diretamente o alvo suave de 40.960 e o teto de entrada de 57.344 (seção 8.3).
- **O `chat_template_kwargs` é o piso, não um "opcional".** Com `-rea on` no servidor e o
  template do Qwen3 default (`enable_thinking: true`, `reasoning_effort: xhigh`), tirar
  o bloco do `options` não desliga o pensamento — faz o contrário: libera o esforço máximo.
  Validado em 2026-12-29: mesmo pedido de "2+2" sem `chat_template_kwargs` gerou 170 chars
  de `reasoning_content` e 48 tokens; com `enable_thinking: false` gerou 0 e 3 tokens. Se
  um dia a intenção for desligar, troque para `{ "enable_thinking": false }` — ou volte o
  `-rea off` no launcher, que é a tranca servidora.
- **Rótulo de effort no TUI para modelo custom: TRÊS peças (2026-12-30, revisado).** Em modelo
  catalogado (Claude Opus, GPT-6.2 Sol) o OpenCode gera a lista de variantes a partir do
  catálogo externo e `capabilities.reasoning.effort: [...]` basta como declaração. Em modelo
  custom o `opencode debug config` DESCARTA `capabilities.reasoning` na normalização V2 — só
  sobram `tools`, `input`, `output` em `capabilities`. A variante tem de ser declarada
  explicitamente em `models.<chave>.variants.<name>` para existir no runtime, e o TUI só
  mostra o rótulo quando TRÊS peças coincidem: (1) a VARIANTE existe em `variants.<name>` do
  modelo no `opencode.jsonc`, (2) `capabilities.reasoning.effort: ["low"]` também está no
  modelo (o catálogo interno de efforts, ainda necessário para a família de variants mesmo
  normalizada fora) e (3) `providerID/configKey: "low"` no user-state
  `~/.local/state/opencode/model.json`, gravado por `preferences.saveVariant` quando o usuário
  escolhe a variante no TUI. A chave do state é a **chave do config** (`llamacpp/qwen3.8-27b`),
  não o `id` resolvido. Em máquina nova a seleção precisa ser feita uma vez no TUI — o
  `opencode.jsonc` versionado sozinho não basta — e a sessão aberta carrega a lista uma vez;
  depois de editar o jsonc, feche e reabra. A `variants.low` do modelo espelha o default do
  modelo-base (thinking on + `reasoning_effort: low`) só para dar um id reconhecível ao TUI;
  sem ela, o state `variant["llamacpp/qwen3.8-27b"] = "low"` aponta para variante inexistente,
  o OpenCode cai para default e o rótulo some. O modo `exec` (sem thinking) declara
  `capabilities.reasoning: { supported: false }` dentro de `variants.exec` para que o TUI
  não mostre rótulo quando a variant estiver ativa; o `compactor` carrega a mesma declaração
  no nível raiz pelo mesmo motivo.
- **Variant `#exec` (2026-12-29, noite): um só modelo, dois modos de operar.** A entrada
  `variants.exec` declara um modo sem thinking em cima do MESMO `qwen3.8-27b`. Agentes de
  execução/busca (`build`, `general`, `explore`) referenciam `llamacpp/qwen3.8-27b#exec`;
  agentes de raciocínio (`dotnet`, `python`, `typescript`, `pentest`, `whatsapp`) usam
  `llamacpp/qwen3.8-27b` direto, herdando o `enable_thinking: true` do modelo-base. Para
  um turno pontual sem thinking há o slash command `/exec` (bloco `command.exec` no jsonc),
  cujo `model: llamacpp/qwen3.8-27b#exec` vence o do agente primário e do alias — a doc do
  OpenCode garante isso textualmente. O shape `variants.<name>` NÃO é público nos docs de
  `/config/` (confirmado 2026-12-29 via web-fetch e `opencode debug config`); espelha a raiz
  do modelo e foi validado em runtime com `opencode run -m llamacpp/qwen3.8-27b#exec "..."`
  devolvendo `reasoning: 0` tokens. Se um `opencode debug config` futuro recusar o shape,
  reverter para dois modelos separados — o backup do split anterior fica em
  `/tmp/claude-1000/s/.../opencode.jsonc.bak-pre-unify`.

### 8.2 Agentes

| Agente | Modelo |
|---|---|
| `dotnet`, `python`, `typescript` (primárias de código, análise pesada), `pentest`, `whatsapp` | `llamacpp/qwen3.8-27b` (thinking on, effort low) |
| `build` (padrão do `opencode` puro), `general`, `explore` (subagentes) | `llamacpp/qwen3.8-27b#exec` |
| `plan` | `claude-agent/sonnet` (Sonnet 5.6) |
| `model` (topo do config) | `claude-agent/sonnet` (Sonnet 5.6) |

O modelo unificado (2026-12-29, noite) é UM só perfil OpenCode em cima do `llama-server`
(alias `qwen3.8-27b` em :8009) — a variant `#exec` troca o `chat_template_kwargs` para
desligar o `<think>`. Thinking liga só nas primárias que fazem análise e escrita de código
(os "afinados" do `plugin/llama-launcher.ts`); os loops de execução e busca ficam na variant
`#exec` (`enable_thinking: false`), onde o `<think>` só queima token. Para um turno
pontual sem thinking a partir de um agente que roda com thinking, use `/exec <pedido>`
(bloco `command.exec` do jsonc; o `model` dele vence o do agente primário).
| `small_model` | `claude-agent/haiku` (Haiku 5.5) |

Os seis agentes do 27B (`build`, `dotnet`, `python`, `typescript`, `general` e `explore`) rodam
com `temperature 0.7` e `top_p 0.8`, os mesmos valores do servidor, e é o do agente que vale na
requisição. Até 2026-09-30 era 0.1, quase greedy, e o 27B entrava em laço de cópia literal
(`docs/laco-27b-causa-20260929.md`).

Três entradas desta tabela mudaram em 2026-09-29/30 e vale registrar o que saiu:

- **`general` e `explore` subiram para o 27B.** Até 2026-09-29 rodavam um tag de 36B pelo
  Ollama que se abstinha sozinho ("não conheço") quando saía do próprio teto. Ele foi removido,
  e com os subagentes no mesmo modelo das vias primárias **não existe mais via local que avise
  o operador de que está fora do teto** — a checagem passou a ser inteiramente do prompt.
- **`geral`, `editor` e `compilador` deixaram de existir.** Não há mais agente apontando para
  `claude-agent/sonnet` além do `plan` e do `/escalar`. Desde 2026-11-21 o Claude roda pelo provider
  nativo `claude-agent` (aliases `opus`, `sonnet` e `haiku`), e o `anthropic` saiu do
  `enabled_providers`. Se a TUI abrir num `anthropic/*` e acusar "not available in this
  session's location", é o modelo antigo em `~/.local/state/opencode/model.json`: ver o guia de
  plugins, seção 7.5.
- **`agent.compaction` deixou de existir na v2.** O hook do plugin aplica a política atual:
  Qwen3.8 → Qwen3.5 9B local, Opus 5.6 → Haiku 5.5 e Terra → Luna `low` (seção 8.4).

O provider `openai` (`gpt-6.2-sol`, `gpt-6.1-terra` e `gpt-6-luna`) também está registrado.
O lançamento `oc-codex-work` usa Sol com variante `medium`; o comando `/escalar` usa Terra
(seção 8.4). Além dos
agentes do `opencode.jsonc` há três definidos em arquivo, em `~/.config/opencode/agents/`
(`codebase-memory.md`, `codebase-memory-scout.md`, `codebase-memory-auditor.md`, de
2026-09-29), que são os três níveis de evidência do MCP `cbm`.

### 8.3 Bloco `compaction` e o gatilho

```jsonc
"tool_output": { "max_bytes": 6000 },
"compaction": {
  "buffer": 20480,
  "prune": true,
  "reserved": 6144,
  "preserve_recent_tokens": 6000
}
```

O gatilho, lido do binário, é `limit.input − buffer`:

```
gatilho = 61.440 − 20.480 = 40.960 tokens
```

- `buffer: 20480`: é o nome **canônico** do campo que o binário subtrai do `limit.input` para
  achar o gatilho. `reserved` é alias legado do MESMO campo, e o canônico vence quando os dois
  estão no arquivo — conferido em 2026-12-01 com `opencode debug config`, que resolve o bloco
  para `{keep:{tokens:6000}, buffer:20480}` (o `reserved: 6144` não aparece no resolvido; o
  `preserve_recent_tokens` é, pela mesma regra, alias de `keep.tokens`). Efeito: o gatilho cai
  de 55.296 para 40.960, e 40.960 passa a coincidir com o alvo suave de corte do plugin
  (`cortarParaCaber`, guia de plugins) — a compactação nativa agora dispara na mesma marca em que
  o plugin já encurtava o pedido, e não 14.336 tokens depois.
- `reserved: 6144`: **alias legado de `buffer`, hoje inerte** (o canônico acima vence). Fica como
  degrau documentado: em 10.093 turnos, a maior saída do 27B foi 5.232 tokens; 6.144 cobria esse
  pior caso e compactava 55% menos que 8.192. Era o último degrau seguro ENQUANTO o gatilho era
  `limit.input − reserved`.
- `preserve_recent_tokens: 6000`: a cauda recente mantida depois do resumo. É um **piso**, e
  subir a cauda encolhe a janela útil de cada ciclo (12.000 foi medido e rejeitado).
- `prune: true`: descarta saídas antigas de ferramenta, mas só age acima de ~60 mil tokens de
  saída acumulada. Hoje é praticamente inerte, e entra porque o default (`false`) está errado.
- `tool_output.max_bytes` **não** reduz o payload da compactação. O corte de 2.000 caracteres por
  resultado de ferramenta era da v1 (1.18.32) e **não existe na v2**: o pedido de resumo leva cada
  saída inteira.

**Correção de 2026-10-20 — prompt de compactação maior que a janela do 9B.** O 9B sobe com
`-c 65536`, a mesma janela do 27B. Na `ses_eb8678711ffe` (17/10) um `read` de 52.400 caracteres
(18.710 tokens) chegou depois do último turno do 27B; a compactação montou 65.462 tokens, o 9B
gerou 74 e parou (`stop processing: n_tokens = 65535, truncated = 1`), e o OpenCode reportou
`Compaction summary reached the output token limit`. A falha é determinística: cada nova
tentativa monta o mesmo prompt. Foram 2 de 1.236 compactações, as únicas com prompt ≥ 60 mil; o
maior prompt concluído tinha 58.074 e o resumo ficava em p99 3.335. Na correção de 20/10, o `http.request` do
`plugin/llama-launcher.ts` conta o corpo final com o tokenizador do próprio 9B (`/apply-template`
+ `/tokenize`) e, acima de 65.536 − 4.096, encurta a maior saída de ferramenta (piso de 2.000
caracteres) até caber. Medido no caso real: 66.252 → 61.319 tokens, com 73% do `read`
preservado. Essa era a política de 20/10, substituída em 23/10:

- Alvo suave **40.960**; teto real **57.344** = 65.536 − 8.192 de saída.
- Encurta somente conteúdo textual de mensagens `tool`, preservando início e fim, com piso
  de 2.000 caracteres por parte candidata. Usuário, assistente, sistema, argumentos de
  chamadas e partes não textuais não são cortados. Não há garantia de preservar fatos no
  meio da saída removida; a fidelidade precisa de avaliação em compactações reais.
- Se o alvo suave não puder ser atingido, aceita a entrada que ainda caiba no teto real.
  Contagem necessária que falha ou entrada irredutível acima do teto produz erro explícito,
  em vez de enviar um pedido sem orçamento validado.
- O `plugin.log` registra contagens, cortes, tempo de contagem e parâmetros, sem conteúdo
  da conversa. Resumos são pedidos de forma concisa, sem reduzir o teto de saída.

O gatilho da sessão do 27B hoje é 40.960 (§8.3); não confundir esse gatilho com o orçamento
do pedido enviado ao 9B. Detalhes do corpo efetivo no guia de plugins, seção 10.1.1.

**Correção de 2026-12-13 — mesmo erro, causa oposta: o RESUMO estoura o teto de saída.** O
erro `Compaction summary reached the output token limit` tem uma segunda causa, independente do
prompt grande da correção de 20/10. Na `ses_d99b16473ffe` (sessão mantida viva ~2 dias, 31
compactações seguidas) a falha veio do **crescimento recursivo do resumo**, não da entrada: cada
compactação recebe o `<conversation-checkpoint>` anterior e é instruída a consolidá-lo com o
histórico novo, e o 9B **não comprime o checkpoint carregado — acumula**. A saída gerada subiu
de forma monótona ao longo dos ciclos (≈1.157 → 5.999 → 6.241 → … → 8.161 → 8.192) até bater o
`max_tokens` do posto (= `limit.output: 8192`). No servidor o sinal é o oposto do caso de 20/10:
`eval time = … / 8192 tokens` com `truncated = 0` (o modelo gera até o teto e para por `length`,
não por janela de entrada cheia). Uma das falhas gerou 8.192 com apenas 2.200 de entrada
(`cache.read` 28.319): a entrada cabia; o alvo é que não cabia na saída.

Por que **não** subir `limit.output`/`max_tokens`: na 9B em CPU pura, gerar 8.192 tokens já custa
43–55 min por compactação (`eval time` 2,6–3,3 M ms medidos no `llama-server-compactor.log`);
dobrar o teto dobra o tempo e ainda disputa a GPU/CPU com o 27B (soma-zero — §9.2 do guia de
plugins). O teto não é o defeito; a recursão é. Correção = **higiene de sessão**: uma sessão nova
reinicia o checkpoint (a 1ª compactação volta a ~1–2k de saída); não manter uma sessão única viva
por dias nem deixá-la acumular dezenas de compactações. Atenção: `opencode --continue` reabre a
sessão condenada e dispara a compactação automática de novo — na recuperação, suba o OpenCode
**sem `--continue`**. Diagnóstico: `session_message` com `type=compaction` em `opencode.db` (ver
`tokens.output` crescer ciclo a ciclo) e `eval time = … / 8192 tokens` no log do compactador.

### 8.4 O plugin escolhe o compactador pelo modelo efetivo

O OpenCode v2 não possui `agent.compaction.model`. A política vive no
`plugin/llama-launcher.ts` e é avaliada quando o evento de compactação ocorre:

| Modelo da sessão | Modelo que produz o resumo | Mecanismo |
|---|---|---|
| `llamacpp/qwen3.8-27b` | `compactor/qwen35-9b-q4km` | mantém o modelo público, troca o `baseURL` para `:8010` e fixa `model: qwen35-9b-q4km` no corpo HTTP |
| `claude-agent/opus` (Opus 5.6) | `claude-agent/haiku` (Haiku 5.5) | o hook `compaction` chama `generate.text` e preenche `result` |
| `openai/gpt-6.2-sol`, variante `medium` | `openai/gpt-6-luna`, variante `low` | o hook `compaction` chama `generate.text` e preenche `result` |
| `openai/gpt-6.1-terra` | `openai/gpt-6-luna`, variante `low` | o hook `compaction` chama `generate.text` e preenche `result` |

Para Opus, Terra e Sol, preencher `result` faz o núcleo pular a chamada de compactação no modelo da
sessão. O prompt dedicado preserva caminhos, símbolos, comandos, erros e valores exatos, e
exige um resumo estruturado em português. Para o Qwen, `result` fica ausente: seguem valendo a
remoção de ferramentas, a temperatura 0.2, a limpeza do envelope XML e o redirecionamento para
o 9B local. Desde 2026-11-26 o sistema da compactação local também pede o conteúdo em português
(`INSTRUCAO_IDIOMA_LOCAL`), e os títulos continuam os do molde.

Os fragmentos `_CFG_COMPACTA_HAIKU`, `_CFG_COMPACTA_9B` e `_CFG_COMPACTA_LUNA` do wrapper são
objetos vazios na v2. Permanecem apenas como compatibilidade estrutural; não escolhem mais o
modelo de compactação. Trocar de modelo com `/model` passa a afetar a próxima compactação,
porque o hook lê o modelo efetivo do evento, não o lançamento original.

Nas sessões abertas com `--agent typescript` ou `--agent python`, o sidebar deve mostrar
`context7` habilitado e `mslearn` desabilitado. Isso vale também nos aliases pagos e com
`OPENCODE_CONFIG_CONTENT` herdado. A decisão ocorre na subida: trocar de agente pelo Tab numa
sessão já aberta não reinicia servidores MCP; abra uma nova sessão para mudar o estado exibido.

O servidor remoto do `mslearn` sobe na via `dotnet` local e no alias pago quando a via permite
suas tools; `typescript` e `python` são a exceção explícita e o mantêm desligado. O `context7`
sobe para `typescript`, `python` e `plan`. Nas demais vias o wrapper evita servidor sem tool
entregue, porque processo ou conexão sem capacidade é custo sem retorno.

O MCP `roslyn` (`cwm-roslyn-navigator`, ~255 MB) sobe **só** com `--agent dotnet` ou
`--agent=dotnet`, no `opencode` puro e nos aliases pagos. A definição continua em
o `opencode.jsonc` compartilhado com `enabled: false`; o wrapper repete a entrada inteira (a v2 descarta
`mcp` sem `type`) com `enabled: true` em `OPENCODE_CONFIG_CONTENT`, que é a última camada e vence
o config de projeto. As tools entregues são as seis da allowlist global (`roslyn_find_symbol`,
`roslyn_find_references`, `roslyn_find_implementations`, `roslyn_get_public_api`,
`roslyn_get_project_graph`, `roslyn_get_diagnostics`). Com `OPENCODE_CONFIG_CONTENT` herdado do
ambiente, o wrapper avisa e não liga. O recorte é pelo agente, não pelo repositório: `--agent
dotnet` fora de um repo .NET também sobe o servidor. `opencode mcp list` responde "No MCP servers
configured" até para o `cbm` e não serve de prova; confira no sidebar da sessão.

| Lançamento | Modelo | Compactação |
|---|---|---|
| `opencode` puro | Qwen3.8 27B local | **Qwen3.5 9B local (`:8010`)** |
| `oc-qwen-local` (alias + `llamacpp/qwen3.8-27b`) | Qwen3.8 27B local (thinking on, effort low) | Qwen3.5 9B local (`bin/opencode:860-862`) |
| `/exec <pedido>` (slash command, turno único) | Qwen3.8 27B local (variant `#exec`, thinking off) | Qwen3.5 9B local |
| `oc-claude-work` / `oc-claude-personal` | Claude Opus 5.6 | Claude Haiku 5.5 |
| alias + `--agent plan` | Claude Sonnet 5.6 | Claude Haiku 5.5 |
| `oc-codex-work` | GPT-6.2 Sol (`variant: medium`) | GPT-6 Luna (`variant: low`) |

Os aliases do **OpenCode** são de shell, definidos no bloco iniciado em `~/.bashrc:235`, e
todos entram pelo mesmo wrapper:
`oc-claude-work` é `opencode --work`, `oc-claude-personal` é `opencode --personal`,
`oc-codex-work` é `opencode --work --model openai/gpt-6.2-sol#medium`. Há também o do 27B
local (2026-12-29, noite, modelo unificado): `oc-qwen-local` é `opencode --work --model
llamacpp/qwen3.8-27b` — mesmo wrapper, perfil de trabalho carregado, thinking on por padrão
com `reasoning_effort: low`. Para desligar o thinking num turno pontual a partir de
qualquer agente que use thinking, use `/exec <pedido>` (o `command.exec` do `opencode.jsonc`
tem `model: llamacpp/qwen3.8-27b#exec` e vence o do agente primário). Também `opencode-gpt`
(`--gpt`) e, mais abaixo no mesmo arquivo (`~/.bashrc:272`), `opencode-codex` (`--model
openai/gpt-6.1-terra`, sem perfil).

O alias `codex-work`, em `~/.bashrc:156`, pertence a outra superfície: chama diretamente
`$HOME/.local/bin/codex` com `CODEX_HOME=~/.codex-work`. Portanto, usa a autenticação e o
estado do Codex CLI desse diretório e não carrega plugins, agentes, modelos ou regras do
wrapper `bin/opencode`. A diferença nominal é intencional:

| Comando | Aplicação | Perfil/estado | Modelo selecionado aqui |
|---|---|---|---|
| `codex-work` | Codex CLI | `~/.codex-work` via `CODEX_HOME` | o configurado pelo próprio Codex CLI |
| `oc-codex-work` | OpenCode | conta work via wrapper | GPT-6.2 Sol (`medium`) |

No TUI v2, `bin/opencode` consome o sufixo `#medium` antes de chamar o binário: grava
`openai/gpt-6.2-sol` em `model` e `medium` em `agent.build.variant`. Passar a string inteira
para o campo `model` não seleciona a variante e pode fazer o OpenCode restaurar outro modelo.

Com `--agent dotnet`, `python` ou `typescript` em modelo pago (`-m`/alias `anthropic/*` ou
`openai/*`, como `oc-claude-work` em Opus 5.6 e `oc-codex-work` em Sol), a mesma tradução troca
o prompt do agente por `prompts/<agente>-pago.md` e os comandos da via por
`prompts/<comando>-pago.md`: `/csharp14` no `dotnet`, `/python312` e `/python314` no `python`
(2026-10-20). Os prompts do `opencode.jsonc` foram calibrados no Qwen3.8 27B e diziam ao modelo
pago que o conhecimento dele parava no C# 12 / Python 3.12, citavam sondas do Qwen como medidas
"em você" e a latência do `:8009`. As versões pagas mantêm os alvos (.NET 10 / C# 14,
Python 3.12+, TypeScript 5.7–5.9 em Node 22.15 e bun 1.3) e as regras que valem para qualquer
modelo: sondar o interpretador, `uv run` acima do 3.12, `pyright`/`tsc` como diferencial, não
reformatar, não replanejar. Só vale para o TUI: `opencode run` não passa por essa tradução e
continua com os textos do Qwen. O `bin/conferir-config.sh` cobra as duas pontas (pago recebe,
local não).

Eles se chamavam `opencode-work` / `opencode-personal` até um commit anterior
(2026-09-25), que os renomeou e registrou o `oc-codex-work`. O alias **vence** o modelo próprio
do agente (`oc-claude-personal --agent typescript` roda em Opus, não no 27B); `--agent plan` é a
exceção, e `-m` explícito vence tudo.

A regra: a sessão que escolheu **não gastar assinatura** (a do 27B) compacta de graça no 9B.
Opus compacta no Haiku 5.5; Terra e Sol `medium` compactam no Luna `low`.

O alias do modelo tem de bater em **três lugares**: `--alias` no `compactor_args()`,
`provider.compactor.models` no `opencode.jsonc` e `MODELO_COMP` no `plugin/llama-launcher.ts`
(`plugin/llama-launcher.ts:100`). O `bin/conferir-config.sh` (pre-commit) reprova divergência.

O `small_model` voltou ao Haiku 5.5. Portanto, criar o título de uma sessão não sobe mais a
`:8010`; o compactador local é iniciado somente quando uma sessão Qwen3.8 realmente compacta.

---

## 9. Como o 27B e o 9B trabalham juntos

### 9.1 O ciclo

0. Ao abrir a sessão, o `small_model` gera o nome dela no **Haiku 5.5**; a `:8010` permanece
   parada enquanto não houver compactação local.
1. A sessão roda no **27B** (`:8009`), turno a turno, reaproveitando o cache de prompt.
2. Quando o total de tokens da sessão passa de **40.960**, o OpenCode dispara a compactação.
   Antes disso, na v2 (`session-compaction` com `background: true`), o `precompute` já começa a
   compactar **em segundo plano** a partir de ~metade do caminho até o gatilho; se a conversa não
   cresceu demais desde então, o gatilho usa esse resultado e a sessão não espera. Com a sessão
   ociosa antes do gatilho, o resultado pronto não é gravado; numa sessão reaberta, ele se perde.
3. `SessionCompaction` monta o pedido nativo com os turnos selecionados, o resumo anterior e o
   molde de seções. Na v2.0.28 esse molde vinha literalmente entre `<template>` e `</template>`,
   embora a própria instrução dissesse para não devolver as tags. O 9B copiou o envelope em 7
   de 7 compactações medidas. O hook `compaction` acrescenta a regra de responder em Markdown
   sem XML, desliga ferramentas e fixa `temperature: 0.2`; como o core só anexa o molde depois
   desse hook, o hook `http.request` remove as duas linhas do corpo HTTP final quando o texto
   também contém `## Objective`, `## Work State` e `## Next Move`. Um checkpoint anterior já
   contaminado passa pela mesma limpeza antecipada no `compaction`. Desde 2026-11-24 o mesmo
   hook também poda a mensagem de sistema para só a instrução do plugin (o core mandava junto o
   prompt inteiro do agente, ~15k tokens) e grava o último corpo enviado em
   `~/.local/share/llama-launcher/ultima-compactacao.json` (`0600`, só o mais recente), para
   replay exato com `bin/bench-compactacao/replay-dump.py`. Nas compactações seguintes à
   primeira, o resumo anterior entra na conversa como `<conversation-checkpoint>` (resumo +
   `<recent-context>`) e o pedido final em inglês manda atualizá-lo.
4. Formalmente, a compactação mantém o modelo da sessão (`llamacpp/qwen3.8-27b`) nos metadados.
   O hook `model.request` reconhece `kind: "compaction"`, garante que a `:8010` esteja de pé,
   pede ao launcher que suba as threads se a instância nasceu `4/4` e troca somente o
   `baseURL` da requisição para o servidor OpenAI-compatible do 9B.
5. O **9B** faz o prefill na GPU (~500–600 t/s) e gera o resumo em CPU (~3–5 t/s com `10/20`,
   ~1,5–2 t/s com `4/4`). Gerar é ~97% do tempo. A mediana de entrada fica em ~14–23 mil tokens
   e a de saída em ~1,2–1,7 mil, medidas com o resumo inteiro; na sessão longa de 07/10 a saída
   foi de 1,4 a 2,7 mil por compactação. No replay de uma delas (2.528 tokens) o pedido novo
   gerou 1.408 e 1.886. Esses números são do fluxo v1 com `resumo-delta.ts`; na v2, o núcleo do
   OpenCode grava diretamente o resumo devolvido pelo request de compactação.
6. A sessão volta ao 27B com **resumo + cauda de 6.000 tokens**. O 27B paga um prefill novo
   desse prefixo e o trabalho continua.

### 9.2 Por que a divisão faz sentido

- **A compactação normalmente é bloqueante.** Em 78% do tempo o 27B está ocioso, esperando o
  resumo; nesse caso o 9B usa `10/20`. Quando outra sessão mantém o 27B processando, o launcher
  escolhe `4/4`: o resumo demora mais, mas a geração concorrente do 27B não colapsa. Com o vigia
  ativo (o normal desde 2026-11-23) o 9B sobe sempre em `10/20`, porque a pausa já protege o
  27B. A escolha é
  refeita a cada compactação, e só para subir de perfil (seção 5.1). Se o 27B começa a calcular
  **depois** da subida em `10/20`, o vigia da seção 6 pausa o 9B até o turno acabar: o turno
  interativo fica 34% mais curto e a compactação ~13% mais longa (bancada de 2026-11-23). Desde
  2026-11-24 isso vale só quando o 27B está com **outra** sessão: a compactação em segundo plano
  da própria sessão roda junto com os turnos dela, mais devagar (2,90 t/s de geração na primeira
  medição), mas terminou antes do gatilho e a sessão não esperou.
- **Não disputam VRAM.** O 27B mantém os ~6,6 GiB dele; o 9B usa ~750 MiB de buffer de compute
  e nenhum peso na GPU.
- **O 27B resumindo a si mesmo falhava.** Seis compactações em 37 min (43% do tempo de parede)
  e três resumos com SHA idêntico: o resumo congelava o "próximo passo" e o agente entrava em
  laço de progresso zero.
- **O 9B passou em qualidade** onde os menores falharam (seção 10). No payload p50 ele preencheu
  8 de 8 seções e produziu conteúdo novo exatamente onde o 27B tinha copiado o resumo anterior.

### 9.3 O que ainda pode dar errado: a "catraca" de cópia

Em ciclos longos sem progresso entregue, o 9B às vezes reemite o resumo anterior quase
inteiro. Medido em produção: 2 cópias byte a byte em 33 merges (10/09–16/09), e 5–6 em 40–47
merges nas janelas seguintes (~12–13%). Tentativas de remédio por prompt (`resumo-com-achados`)
não mudaram a taxa e deixaram o resumo maior e mais lento. O plugin saiu em 22/09.

Na v1 a defesa era detectar e reagir. Os dois primeiros plugins abaixo saíram de carga na migração
para a v2 (2026-10-13) e do repositório em 2026-11-21, junto com o `lib/resumo-delta.ts`:

- `guarda-copia-resumo.ts` (v1, removido) avisava na hora quando o resumo novo herda pelo menos 90% das
  linhas do anterior e marca como erro a cópia byte a byte. A categoria entra na deduplicação,
  então uma catraca de 100% não silencia a cópia literal posterior. Nunca decide a continuação.
  Em resumo mesclado do delta (desde 2026-10-07) ela mede a herança **do delta** e só avisa
  quando ele não trouxe nenhuma linha nova; a cópia literal continua sendo erro;
- `resumo-delta.ts` (v1, removido; 2026-10-07) tirava a maior parte do que podia ser copiado: o 9B não
  vê o corpo das três seções que acumulam (~3/4 do resumo) e só pode recopiar as que reescreve
  inteiras (`Objetivo`, `Em andamento`, `Bloqueado`, `Próximo Passo`). Se uma compactação
  terminar sem o merge, ele dá toast de erro. Desde 2026-10-08 ele também trata o **resumo
  órfão** (compactação refeita depois de uma falha, ligada ao pai errado): usa-o como anterior e o
  tira do histórico do pedido, onde o 9B o copiava byte a byte (armadilha 12);
- `plugin/guarda-recontexto.ts` considera progresso tanto escrita concluída quanto aumento dos
  itens `completed` no `todowrite`. Ao detectar laço, mantém o auto-continue por **um** ciclo e
  injeta a ordem de escrever antes de ler; se esse ciclo também fechar sem escrita, corta o
  auto-continue (`output.enabled = false`), e a sessão espera o operador — um `Continue` seco
  rearma;
- `checar-compactacao.py [dias]` audita o `opencode.db` (resumo vazio, SHA repetido,
  similaridade ≥ 0,98, truncado, curto demais, marca `<think>` e, desde 2026-10-01, resumo em
  inglês) e roda a cada 5 min pelo `veredito-compactacao.timer`, que só avisa quando o veredito
  reprova. Resumo em inglês anterior ao conserto de idioma aparece no relatório sem pontuar.
  Desde 2026-11-24 a classe de inglês decide pelo **texto**: os cabeçalhos `## Objective` são
  exigência do molde da v2, e marcavam todo resumo (174 em 30 dias, contra 5 de inglês real). A
  "catraca" (herança por linha ≥ 90%) só é reportada e não entra no veredito: uma atualização
  legítima com pouco trabalho novo também herda quase tudo.

**A cópia de 2026-11-23 na v2.** Às 22:33 a `ses_df647…` gravou um resumo byte a byte idêntico
ao das 20:54 (SHA `2e4e9c1c`), com 22 turnos e uma decisão nova do usuário ("Opção 1.") no meio:
três compactações seguidas com o mesmo objetivo vencido. O núcleo da v2 não regrava o checkpoint
— o texto gravado é sempre a resposta do 9B —, então a cópia é do modelo. Ela é estocástica: o
replay do pedido seguinte, capturado byte a byte, gerou resumo novo nas quatro variantes
(similaridade 0,03–0,33), e a compactação real seguinte também. A instrução reforçada contra
cópia (`replay-dump.py`, variante `reforco`) ficou pronta e não foi aplicada, por falta de caso
que a reproduza.
  Resumos mesclados do delta da v1 eram reconhecidos pelo `resumo-delta.log`; o script segue
  lendo esse log para o histórico.

Guardas vizinhos, que atacam o mesmo laço por outro lado (em `plugin/`, salvo os removidos):

- `guarda-laco-tool.ts`: corta a repetição da mesma chamada de ferramenta com o mesmo resultado;
- `guarda-leitura-sem-achado.ts` (DESLIGADO em 2026-09-30, removido em 2026-11-21):
  obrigava o 27B a escrever o achado antes da leitura seguinte, mas a recusa não podia ser
  cumprida na 1ª tentativa e ensinava a cópia literal (`../laco-27b-causa-20260929.md`);
- `guarda-sem-producao.ts` (DESLIGADO em 2026-10-01, removido em 2026-11-21): avisava
  quando a sessão lia muito e não escrevia nada; o eixo é coberto pelo `guarda-ciclo` e pelo `guarda-recontexto`;
- `guarda-ciclo.ts` (novo em 2026-09-29): recusa a próxima leitura quando as últimas 8 caem
  concentradas em 3 alvos. Existe porque os guardas que havia em 29/09 tinham um vão entre eles — uma
  sessão de 40 chamadas, zero escritas e três arquivos alternados não bate no limiar de
  nenhum: curta demais para o eixo de compactação (`guarda-recontexto` conta 2), diluída
  demais para o de repetição idêntica (`guarda-laco-tool` trava em 4 iguais), pequena demais
  para o de volume (`guarda-sem-producao` conta 150 leituras). E, de propósito ao contrário do
  `guarda-laco-tool`, **a compactação não zera a contagem dele**: um ciclo que atravessa o
  corte de contexto é o sinal, não o ruído. Desde 2026-10-08 ele recusa também a **volta
  repetida**: as últimas 2p leituras são a mesma volta de p chamadas (2 a 8) duas vezes, com a
  mesma saída, em 15 min. Essa volta zera na compactação e no pedido novo do operador. Sem ela,
  volta de 5 chamadas ou mais girava sem fim: a concentração só pega período até 3, e o
  `guarda-laco-tool` só trava período até 4 (seção 6.11 do guia de plugins);
- `lista-estagnada.ts`: cobra o `todowrite` quando o painel para no plano com itens pendentes. O
  aumento de itens concluídos também alimenta o sinal de progresso do `guarda-recontexto.ts`;
- `guarda-erro-persistente.ts` (novo em 2026-10-28) cobre o laço que edita a cada ciclo sem mudar
  o resultado, que o `guarda-recontexto` não enxerga porque toda edição zera a contagem dele. O
  plugin extrai a assinatura de erro das saídas de `shell`/`bash` e, quando a mesma assinatura
  aparece em 4 ciclos de compactação desde o último pedido humano, redireciona; se o erro voltar
  em seguida, corta o auto-continue. No replay de 140 sessões, esse critério cortou uma só, a do
  laço de origem (seção 6.13 do guia de plugins). Nessa mesma data, `guarda-ciclo` e
  `guarda-recontexto` passaram a contar o `shell`, nome do `bash` na v2: sem ele, o
  `guarda-ciclo` não travou nada desde a migração (armadilha 29 do guia de plugins).

---

## 10. O que foi testado e por que a opção atual venceu

### 10.1 Quem deve resumir

| Candidato | Resultado | Veredito |
|---|---|---|
| O próprio 27B (default do OpenCode) | 3 resumos idênticos numa sessão; laço de progresso zero | reprovado |
| `qwen3.5:4b` (Ollama) | 35 s, ~13× mais barato, mas **append-only**: nunca remove item, o resumo cresce a cada ciclo; com `think` apagou arquivo relevante | reprovado (qualidade) |
| `qwen2.5-coder:1.5b` (CPU) | não é mais rápido (36 t/s), **truncou** 26k em 16.640 e **inventou** conteúdo | reprovado |
| `qwen3-coder30` via Ollama | com a GPU ocupada não carrega; a versão CPU esgota o swap (674 tokens em 2m04s) | reprovado (operacional) |
| Claude Haiku 4.5 | ~22 s de mediana, zero cópias; vazios eram infraestrutura (rate-limit de token) | medição de referência; em produção hoje é o Haiku 5.5 |
| `qwen3.5:9b` via Ollama | qualidade **aprovada** (8/8 seções, similaridade 0,043), mas 18,8 min no p50 e prende o único runner do Ollama, travando os outros modelos locais | reprovado nesse arranjo |
| **Qwen3.5-9B em `llama-server` próprio (`:8010`)** | mesma qualidade, sem a trava do Ollama, com os três modelos convivendo | **aprovado** |

### 10.2 Como o 9B ficou rápido

| Data | Teste | Resultado | Decisão |
|---|---|---|---|
| 09-09 | tirar o 9B do Ollama e servir em `llama-server -ngl 0` | 27B, 9B e `small_model` convivem, 16 GB livres | adotado |
| 09-10 | `-t 10 --threads-batch 20 -b/-ub 2048` (#23262) | prefill 48,4 t/s, p50 10,5 → 8,3 min | adotado |
| 09-10 | KV `q8_0` | -21% de prefill | rejeitado; KV f16 |
| 09-10 | `--cache-ram`/`--cache-reuse` | não suportado nesse contexto | `--cache-ram 0` |
| 09-10 | `--parallel 1` | +12% de prefill | adotado |
| 09-16 | janela 40.960 → 65.536 | acaba o `ContextOverflowError` (resumo vazio) | adotado |
| 09-17 | `-ngl N` no 9B | cabem só 2 camadas (6% do modelo), com risco de OOM no 27B | rejeitado |
| 09-22 | portão de threads 4/4 quando o 27B computa | prefill caiu para 7,9–16,6 t/s, compactações de 25–90 min | removido naquele momento; 10/20 fixo |
| 09-22 | fixar o 9B nos P-cores (`taskset -c 0-11`) | mediana 27,6 contra 33,0 t/s sem afinidade | rejeitado |
| 09-22 | `--spec-type draft-mtp` no 9B | 7–10× mais lento em CPU | rejeitado |
| 09-22 | compactar mais vezes, com fatias menores | geração é custo fixo, ~+45% de relógio total | rejeitado |
| 09-22→24 | IQ4_XS (4,9 GB) × Q4_K_M (5,4 GB) | Q4_K_M: prefill **+59%**, geração empata, qualidade empata | **Q4_K_M oficial** |
| **09-25** | **backend CUDA + `-ngl 0` (op offload), `-ub 1024`** | prefill **~550 t/s** contra ~30; p50 **~6,6 min** contra ~21 | **adotado** |
| **10-03** | **seleção condicional `4/4` ocupado, `10/20` ocioso** | integração real confirmou os dois `cmdline`; sob concorrência, o 27B medido faz 5,06 tok/s em `4/4` contra 0,78 em `10/20` | **adotado**, fallback `4/4` se `/slots` falhar |
| **10-07** | **a compactação redecide e só sobe de perfil** (`/reavaliar/compactor`) | instância `4/4` subida por título: compactações a 2,2 e 1,6 tok/s contra 3,3–4,0 em `10/20` | **adotado**; `tests/llama-launcher.test.sh` e a rota viva |
| **10-07** | **o 9B não vê as seções que acumulam** (`resumo-delta.ts`, guia de plugins 6.12) | replay da #5, versão final: 1.408 e 1.886 tokens gerados contra 2.528, nenhum item perdido | **adotado** |
| **10-23** | **KV `q8_0` de novo, com prefill na GPU** (`bateria-kv-q8.py`) | decode **+55%** (2,77 → 4,30 t/s), prefill empata, resumo equivalente | **adotado** |
| **11-23** | **vigia ativo → `10/20` sempre** (`bateria-threads.py`, 27B ocioso) | geração 4,81 t/s em `4/4` contra 5,91 em `10/20` (+23%); parede 205 → 172 s; saídas idênticas por braço | **adotado**; `4/4` só se a sonda falhar ou sem o vigia |
| **11-24** | **sistema da compactação só com a instrução do plugin** (`replay-dump.py`, pedido real) | entrada 38.377 → 21.121 tokens (−45%); geração 4,78 → 6,23 t/s (+30%); resumo novo nos dois braços | **adotado** |
| **11-24** | **vigia não pausa a compactação da própria sessão** (`dono-27b` / `dono-compactor`) | 0 pausas; resumo pronto antes do gatilho; espera bloqueada 3 min 15 s → 0 s | **adotado** |

### 10.3 Evolução do tempo de uma compactação típica (~20 mil tokens)

| Arranjo | Tempo |
|---|---|
| 9B no Ollama, CPU, 4 threads | ~18,8 min (p50) |
| `llama-server` próprio, 10/20 threads, IQ4_XS | ~21,6 min |
| `llama-server` próprio, 10/20 threads, Q4_K_M | ~13–16 min |
| **Q4_K_M + prefill na GPU (`-ngl 0`, `-ub 1024`)** | **~6–10 min** (bancada: 393–401 s) |
| + KV `q8_0` e `10/20` com o vigia (bancada de 2026-11-23, 22 mil tokens) | **~3 min** (171–173 s) |
| + sistema podado e compactação em segundo plano sem pausa (produção, 2026-11-24, 20.555 tokens) | **0 s de espera bloqueada** (353 s em paralelo com a sessão) |
| Referência: Claude Haiku 4.5 | ~22 s |

---

### 10.4 LoRA `opencode-adapted` sobre o 27B (2026-11-21)

Plano e critérios fixados antes de medir; detalhe em `../teste-lora-27b-20261121.md`. Cinco tarefas reais
(2 bugs, 2 features, 1 de config) × 1 tentativa, servidor de teste com os args de produção:

| Configuração | Resolvidas | Mediana de tempo | Mediana de idas | Geração (microbench) |
|---|---|---|---|---|
| base (produção até 2026-11-21) | 4/5 | 481 s | 17 | 5,15 tok/s |
| base + LoRA, sampler antigo | 4/5 | 427 s (89%, empate) | 11 | 4,85 tok/s |
| **base + LoRA, sampler do card** | **5/5** | **315 s (65%)** | **9** | 4,85 tok/s |

O ganho vem de menos idas e menos tokens gerados, não de vazão. Tool call: 6/9 nos três.
Laço de `read` repetido, 3 pontos reais de 20/11, 12 gerações por braço
(`../replay-laco-lora-20261121*`): base com penalidades 5/12, LoRA com sampler antigo 7/12,
**LoRA com o card 4/12**, LoRA com card e penalidades 3/12. Se o laço reaparecer, o último braço é o primeiro a testar.

#### 10.4.1 LoRA fundida no modelo (2026-11-22)

**Por que mudou.** Depois de ligar o `--lora`, o desempenho em sessão caiu. A causa: o adapter
ocupa ~126–144 MiB de VRAM, a VRAM livre com o 27B carregado foi de 1.054 para ~910 MiB, abaixo do
piso `COMPACTOR_CUDA_MIN_FREE_MIB=1000`. O compactor passou a fazer prefill em CPU (`--device none`,
~40 tok/s, ~1.800% de CPU) concorrendo com o 27B, que caía para ~1,2 tok/s durante a compactação.
O journal confirma: compactor sempre na GPU antes do LoRA, em CPU depois.

**Alternativa descartada.** `--ubatch-size 512` devolve VRAM (1.212 MiB livres), mas o prefill do
27B cai 33% (190 contra 285 tok/s).

**Fusão.** BF16 da Unsloth → `gguf-split --merge` (remover `split.*` com `gguf_new_metadata.py`, senão
o `llama-export-lora` recusa) → `llama-export-lora` no BF16 → `llama-quantize --imatrix
imatrix_unsloth.gguf --tensor-type-file` com o tipo de cada um dos 866 tensores do UD-Q4_K_XL
(866/866 idênticos). Scripts em `~/Downloads/files/opencode/test/teste-lora-fundida-27b/fundir.sh`.

| Braço | VRAM livre mín. | Prefill | Geração | KLD contra BF16 fundido |
|---|---|---|---|---|
| base | 1.054 MiB | 310 tok/s | 6,11 tok/s | 0,142 |
| base + `--lora` | 912 MiB | 286 tok/s | 5,88 tok/s | 0,129 |
| **fundido** | **1.054 MiB** | **312 tok/s** | **5,99 tok/s** | **0,115** |

**Bateria** (critérios em `criterios.md` fixados antes; 5 tarefas × 3, compactor no ar como em produção):

| Braço | Resolvidas | Mediana de tempo | Mediana de idas | Geração |
|---|---|---|---|---|
| base, sampler antigo | 11/15 | 624 s | 22 | 5,95 tok/s |
| **fundido, sampler do card** | **15/15** | **295 s (47%)** | **11** | **6,22 tok/s** |

A tarefa 4 separa: base 0/3 (três timeouts de 3.600 s), fundido 3/3 (mediana 1.514 s). Compactor
12× na GPU, 0× em CPU. Uma run do base que leu o commit da solução pelo `git log --all` foi
invalidada e refeita; desde então o harness usa clone isolado, sem refs nem alternates.

**Reverter:** em `llama-launcher.sh`, `UD4XL_MODEL` de volta para `Qwen3.8-27B-UD-Q4_K_XL.gguf` e `--lora …opencode-lora-F16.gguf` em `ud4xl_args()` (custa ~140 MiB de VRAM; confira o compactor).
**Regra:** um adapter novo que custe VRAM em runtime só entra se a VRAM livre seguir ≥ 1.000 MiB; senão, fundir.
Versão para publicação (inglês, formato de model card do HF): `artigo-hf-qwen38-27b-opencode-lora-8gb.md`, nesta pasta.

#### 10.4.2 Idioma depois da LoRA (2026-11-26)

Em produção, com a LoRA fundida e o sampler do card (`--temp 0.8 --top-k 0 --top-p 1.0`,
presence 0), 25 de 258 textos do 27B saíram em inglês entre 23 e 26/11. Todos são narração no meio
do laço ("Now let me look…", "The issue is…", com `finish=tool-calls`). As respostas finais
(`stop`) saíram em português: 28 de 28. As causas comprovadas estão na camada de plugins: o
`idioma-pt-br.ts` estava fora de carga desde a v2, e a compactação local não pedia idioma
(guia de plugins, 6.2 e 10.1.1). Ambas foram corrigidas em 2026-11-26.

**Hipótese ainda não testada:** a LoRA, treinada por RL dentro do OpenCode, mais o sampler sem
corte de cauda, empurram a narração para o inglês. A bateria de 10.4 e 10.4.1 não tinha critério
de idioma, e o `opencode.db` não guarda sessões do base anteriores a 23/11 para comparar. O teste
seria um replay A/B de um ponto real de deriva, `top-p 1.0/top-k 0` contra `0.8/20`, com o 27B
ocioso.

**Custo em tokens**, medido com o `/tokenize` da `:8009` sobre as narrações reais:

| | n | caracteres (mediana) | tokens (mediana) | tokens/caractere (prosa) |
|---|---|---|---|---|
| português | 205 | 211 | 54 | 0,284 |
| inglês | 25 | 470 | 132 | 0,243 |

Pela densidade, o inglês pouparia uns 16 tokens (~3 s) por narração típica. Na prática, a narração
que derivou saiu mais longa, então o ganho não aparece. A resposta fica em português, e o tempo se
controla pelo tamanho da narração (`AGENTS.md`, "Estilo").

## 11. Configuração recomendada (resumo final)

**Para sessão local, sem custo de assinatura:**

- **Trabalho:** Qwen3.8-27B UD-Q4_K_XL com a LoRA `opencode-adapted` fundida (seção 10.4.1) e o sampler do card, no `llama-server` do `/opt`, com `-ngl 99` mais `-ot`
  que deixa na GPU só as 17 camadas de atenção, KV `q4_0`, ctx 65.536, MTP `n-max 2`,
  `--cache-ram 16384`, `-t 12 -tb 20`.
- **Compactação:** Qwen3.5-9B **Q4_K_M oficial da Unsloth** no `llama-server` do `/opt`,
  **`-ngl 0`** (prefill na GPU por op offload, pesos em RAM), `-ub 1024`, ctx 65.536, KV `q8_0`, `--cache-ram 0`, threads condicionais (`10/20` com o vigia ativo;
  sem ele, `4/4` com o 27B processando e `10/20` ocioso), `--parallel 1`,
  `--spec-type none`, template próprio, raciocínio desligado, `--temp 0.2`. Cai sozinho para CPU
  com menos de 1.000 MiB de VRAM livre (`--device none`). Pausado pelo `prioridade-27b.service`
  enquanto o 27B calcula.
- **OpenCode:** `limit.input 61440` no 27B, `buffer 20480` (nome canônico; vence o alias legado
  `reserved 6144`, gatilho em 40.960), `preserve_recent_tokens 6000`, `prune true`, `headerTimeout` de 30 min no `llamacpp` e
  desligado no `compactor`; `small_model` no Haiku 5.5; política de compactação no plugin:
  Qwen3.8 → 9B local, Opus 5.6 → Haiku 5.5, Terra → Luna `low` e Sol `medium` → Luna `low`.
- **Métricas de assinatura:** `@slkiser/opencode-quota` 6.3.0 com as janelas de 5 horas e
  semanal, porcentagem consumida, contagem regressiva até o reset e tokens da árvore da
  sessão; em modelos locais ficam apenas as métricas que não dependem do provider pago.
- **Ollama:** nenhum modelo e, desde 2026-11-18, nenhum binário em uso pelo compactador.

**Para sessão Claude Opus 5.6:** compactação no Claude Haiku 5.5 (o Haiku 4.5 media ~22 s). **Para sessão
GPT-6.1 Terra:** compactação no GPT-6 Luna, variante `low`. **Para o lançamento
`oc-codex-work`:** sessão no GPT-6.2 Sol, variante `medium`; compactação no GPT-6 Luna,
variante `low`.

---

## 12. Operação, verificação e diagnóstico

Na v2, confirme primeiro o roteamento e o carregamento reais:

```bash
# plugin com as três superfícies ativas e launcher que roteia a compactação
opencode api plugin.list --param location.directory="$PWD"

# plugin de cota: versão carregada, patches, credenciais e sondas OpenAI/Anthropic
opencode plugin list
python3 ~/.config/opencode/bin/patch-quota-perfil.py --conferir
npx --yes @slkiser/opencode-quota@6.3.0 status   # sem patch: mostra o login do banco
# dentro da TUI: /quota e /quota_status (conta do perfil)

# regressões do adaptador v2 e do launcher
cd ~/.config/opencode
bunx tsc --noEmit
bun test tests/guardas.test.ts tests/pr-da-branch.test.ts
bin/conferir-config.sh
```

A seção **Todo** é a nativa (`opencode.sidebar.todo`): mostra o último `todowrite` concluído da
sessão e fica oculta enquanto não houver itens. Se ela não aparecer, confira se
`experimental.todo` está `true` em `opencode debug config` e se a sessão realmente chamou `todowrite`.

Uma compactação saudável do 27B continua registrada com o modelo da sessão, mas o request
interno deve alcançar a `:8010`; `Compaction produced no summary` indica que o resultado não
continha texto reconhecível como resumo. Verifique primeiro se `local.llama-launcher` está
ativo e se a `:8010` responde.

```bash
# estado geral
curl -s localhost:8011/health | jq
nvidia-smi --query-compute-apps=pid,process_name,used_memory --format=csv
systemctl --user status llama-launcher.service
ss -ltnp | grep -E '8009|8010|8011'      # quem está de pé agora
tr '\0' ' ' < /proc/$(pgrep -f 'port 8009')/cmdline   # args EFETIVOS, não os do arquivo

# desempenho do compactador (lê o log do llama-server)
python3 ~/.config/opencode/bin/medir-compactor.py --desde 2026-09-25 --detalhe

# qualidade das compactações (resumo vazio, cópia, similaridade)
python3 ~/.config/opencode/checar-compactacao.py 7


# o que o launcher decidiu: caminho do prefill (GPU ou CPU), perfil de threads e reavaliações
# na compactação. As linhas vão para o journal, não para os *.log; e `-u llama-launcher` perde
# as de subprocesso curto, por isso o filtro é o grep
journalctl --user --since today | grep llama-launcher | grep -E 'compactor (prefill|threads|em )' | tail

# pausas do compactor pelo vigia de prioridade (seção 6); bancada A/B em
# bin/bench-compactacao/bateria-prioridade.py, log em ~/.local/share/llama-launcher/prioridade-*.log
journalctl --user -u prioridade-27b.service --since today | grep -E 'pausado|retomado' | tail
tr '\0' ' ' < /proc/$(cat ~/.local/share/llama-launcher/llama-server-compactor.pid)/cmdline

# compactação em `Cannot connect to API`: a :8010 subiu? O journal diz "compactor started"
# mesmo quando o comando saiu vazio; quem prova é a porta e o log do servidor
curl -s localhost:8010/health
tail -5 ~/.local/share/llama-launcher/llama-server-compactor.log   # `setsid: no command specified` = comando vazio
cat /proc/driver/nvidia/version; modinfo -F version nvidia          # versões diferentes = falta reboot

# compactação PRESA (sem erro e sem resposta): procure o zumbi da seção 6.1 — processo vivo
# com o LISTEN fechado. `ss` sem linha LISTEN e com uma ESTAB é a assinatura; `cleaning up
# before exit...` como último byte do log confirma, e as threads em `futex_wait_queue` fecham
# o caso. A partir de 24/10 o próprio `/stop/compactor` resolve (saída `killed`)
ss -ltnp | grep 8010 || echo 'SEM LISTEN na 8010'
ss -tnp  | grep 8010                                               # ESTAB órfã do cliente
P=$(cat ~/.local/share/llama-launcher/llama-server-compactor.pid 2>/dev/null)
[ -n "$P" ] && { grep -E 'VmRSS|VmSwap' /proc/$P/status; cat /proc/$P/wchan; echo; }
curl -s -X POST localhost:8011/stop/compactor                      # `killed` = zumbi removido

# `subiu mas não ficou pronto em 300 s`: o servidor chegou a ser iniciado? Sem linha
# `=== wall-clock` deste boot no log, não. Confira de quem é o PID do pidfile (armadilha 16);
# use /proc, porque `ps -p` não mostra ID de thread
uptime -s; grep -a '=== wall-clock' ~/.local/share/llama-launcher/llama-server-ud4xl.log | tail -1
P=$(cat ~/.local/share/llama-launcher/llama-server-ud4xl.pid)
grep -E '^(Name|Tgid|Pid)' /proc/$P/status; tr '\0' ' ' < /proc/$P/cmdline; echo
curl -s localhost:8011/health | grep -o '"args_stale":[a-z]*'      # true = daemon com script antigo

# regressão da seleção (ocioso=10/20, ocupado=4/4, falha=4/4, vigia ativo=10/20,
# vigia ativo com sonda falhando=4/4, override preservado), da
# reavaliação na compactação (sobe 4/4 ocioso, nunca rebaixa, não derruba ocupado) e do
# `vram_free_mib`, que só devolve número
cd ~/.config/opencode && bash tests/llama-launcher.test.sh

# vigia: só cede à compactação da própria sessão e não sinaliza PID reciclado; donos
# registrados pelo plugin
bash ~/.config/opencode/tests/prioridade-27b.test.sh
for f in ~/.local/share/llama-launcher/dono-*; do echo "$(basename $f)=$(cat $f)"; done

# replay exato da última compactação local (o corpo fica em 0600; contém a conversa)
python3 -I ~/.config/opencode/bin/bench-compactacao/replay-dump.py \
  ~/.local/share/llama-launcher/ultima-compactacao.json exato 8010

# tempo de parede por via, 30 dias
bun run ~/.config/opencode/bin/medir-vias.ts 30

# reproduzir o request exato de um ponto de sessão em braços (detalhe no guia de plugins, seção 12);
# conte ~2,5 min por geração no 27B, porque o estado SSM recomeça do último checkpoint de contexto
python3 ~/.config/opencode/bin/replay-sessao.py --help

# guarda da configuração (roda também no pre-commit, ~18 s por commit)
~/.config/opencode/bin/conferir-config.sh
# o git não versiona hook: clone novo vem sem ele, e nada avisa. Confira e, se faltar, instale
# (o comando escreve também nos repos de `bin/repos-aderentes.sh`; preserva hook de outra origem)
ls -l ~/.config/opencode/.git/hooks/pre-commit
~/.config/opencode/bin/conferir-config.sh --instalar-hooks

# a config resolvida NÃO cabe no buffer de pipe (65.536 bytes): leia por arquivo, nunca por
# `| less`, ou o JSON chega cortado. Detalhe na armadilha 11 do guia de plugins.
opencode debug config > /tmp/opencode-config.json
```

**O retrato dos servidores MCP do Claude Code, e o que ele não garante.** O `.claude.json` de
cada perfil não pode ser versionado — são dezenas de KB de estado volátil, com
`customApiKeyResponses` e o histórico de projetos no meio. Mas a parte que alguém edita à mão
e cuja quebra é silenciosa é só o bloco `mcpServers`: foi um caminho de binário apagado ali
que custou um dia inteiro de sessões subindo com `ENOENT` em 2026-09-09. O
`bin/snapshot-mcp-servers.sh` destaca esse bloco num arquivo determinístico — chaves ordenadas
e indentação fixa, para o diff não virar ruído — em cada um dos três perfis:

```bash
bin/snapshot-mcp-servers.sh    # ~/.claude, ~/.claude-work e ~/.claude-personal
```

O `conferir-config.sh` compara CONTEÚDO recalculado, não mtime (o `.claude.json` muda a cada
sessão, e mtime diria "atrás" sempre), e emite AVISO — não falha — quando o retrato envelhece.

**Medido em 2026-10-14, e é a ressalva que importa: o retrato não está versionado em lugar
nenhum.** Ele é gravado em `<perfil>/mcp-servers.json`, dentro de `~/.claude*`, e esses
diretórios não são repositórios git nem são rastreados por este repositório, que versiona o
script e não a saída dele. "Versionável", no cabeçalho do script, descreve o FORMATO — e o
formato cumpre o que promete: a varredura por `token|key|secret|password|pat|authorization` no
retrato do `~/.claude` não casou nada, então nada impede de versioná-lo. O que não existe hoje
é o estado: **não há reversão por git do bloco `mcpServers`**, que era o propósito declarado.
O arquivo serve para `diff` manual e para o aviso do checker; quem quiser a garantia precisa
versionar os três retratos em algum lugar.

A rodada de 2026-10-14 acrescentou ao retrato do `~/.claude` os servidores `mcp-grafo`
(`~/.local/bin/codebase-memory-mcp`) e `mcp-docs`, este com `type` e `url` e **sem
`command`** — servidor remoto, que a checagem de binário existente não alcança, porque ela só
olha entradas com `command`. Os perfis `.claude-work` e `.claude-personal` já estavam em dia.
A de 2026-12-22 acrescentou o `visual-paradigm`, também remoto; os outros dois perfis não mudaram.

Logs:

- `~/.local/share/llama-launcher/llama-server-ud4xl.log`: 27B (`prompt eval time`, `eval time`,
  `draft acceptance`);
- `~/.local/share/llama-launcher/llama-server-compactor.log`: 9B;
- `~/.local/share/llama-launcher/plugin.log`: o plugin que sobe os servidores;
- `~/.local/share/opencode/opencode.db`: histórico das sessões, fonte de todas as medições.

Units de usuário em `~/.config/opencode/systemd/`, todas com symlink em
`~/.config/systemd/user/` (além do `llama-launcher.service`):

> **Reinstalação de 2026-11-13:** todos os timers da tabela foram religados e entraram na
> receita do README. O `opencode.db` criado pelo OpenCode 2.2.7 só tem o esquema v2
> (`session_v2`, `session_message`, `session_part`), e o `avisa-compactacao` saía com
> `no such table: message`. O `checar-compactacao.py` passou a ler os dois esquemas: na v2 a
> compactação é uma linha de `session_message` com `type = 'compaction'`, o resumo no campo
> `summary` e um `status` (`failed`/`error` contam como infraestrutura; `pending`/`running`
> ficam fora do placar). Essa linha grava o modelo **da sessão**, não o compactador. Por isso o
> script lê a política do `modeloCompactadorV2()` do `plugin/llama-launcher.ts` (seção 8.4) e
> atribui o resumo ao compactador efetivo. Sem isso, nenhuma compactação contava como do modelo
> atual, e o veredito nunca reprovava. A v2 não grava `tokens`, então as checagens de
> truncamento e de resumo curto ficam inertes nela. Na mesma limpeza saíram do repositório os
> timers de disparo único já vencidos (`revisao-compactacao` de 02/10, `revisao-idioma-copia`
> de 08/10 e `revisao-resumo-acumula`, revisão da mudança de 07/10) e as medições pontuais que
> só liam o esquema v1 sem ninguém chamá-las (`medir-achado.py`, `medir-retrabalho.py`,
> `bin/medir-laco-27b.py`); continuam no histórico do git. O `bin/replay-sessao.py` passou a
> achar o diretório da sessão nos dois esquemas, e a bancada `bin/bench-compactacao/` ficou,
> ainda só no v1.

| Unit | Cadência | O que faz |
|---|---|---|
| `reaper-compactor` | 2 min | derruba o 9B ocioso (e é o que cria a espera de ~13 s do próximo título). Desde 24/10 a parada escala para `SIGKILL` quando o LISTEN já caiu, então ele conserta o teardown travado que ele mesmo dispara (seção 6.1) |
| `veredito-compactacao` | 5 min | veredito contínuo sobre as compactações recentes |
| `avisa-plugin-quebrado` | 1 h | **novo em 2026-09-30**; ver abaixo |
| `avisa-compactacao` | diária | resumo das medições de compactação |
| `avisa-versao-plugins` | diária | avisa plugin de npm com versão nova disponível |
| `manutencao-opencode` | semanal (dom 04:30) | **novo em 2026-09-30**: rotação do log e `VACUUM` do `opencode.db`; o VACUUM pula sozinho se houver `opencode` aberto |
| `guarda-wrappers` | 2 min | confere que os wrappers não foram sobrescritos |
| `amostra-termica-compactor` | manual | amostra calor e disputa com o 27B durante a compactação |

Também em `systemd/`, sem ser unit: `ollama-override.conf` (espelho do drop-in da seção 7.1) e
`codebase-memory-daemon-caminho.conf` (espelho do drop-in do daemon do cbm). O
`conferir-config.sh` confere os dois contra o que roda. As units de usuário que não são
symlink para cá (`codebase-memory-daemon`, `rodada-gabarito`, os túneis SSH) não pertencem
a esta configuração.

O `avisa-plugin-quebrado` existe porque a checagem do `conferir-config.sh` **só roda no
commit**: o `guarda-ciclo.ts` passou dez horas sem carregar em 2026-09-29 depois de uma
atualização do OpenCode, sem commit nenhum no meio, e o único rastro era uma linha no
`opencode.log`. Ele aplica a mesma regra do commit (`bin/falhas-de-carga.py`) de hora em hora
e, enquanto houver plugin quebrado, deixa uma marca em
`~/.local/share/opencode-plugins/.plugin-quebrado` que o `bin/opencode` imprime na subida de
**toda** sessão — aviso gravado só em log é aviso que ninguém lê. Desde 2026-10-01 ele também
marca o caso inverso, arquivo em `plugin/` ou `plugins/` que carrega sem estar declarado
(`bin/plugins-fora-da-lista.py`). O caso real é o `plugins/cbm-augment.ts`, que o
`codebase-memory-mcp install`/`update` regrava.

Para medir alguma coisa, suba **outra** instância na `:8012` e use ordem **A B B A**. Anote a
carga da máquina durante a medição: uma instância de bancada esquecida já fez o 27B parecer em
thrashing (VmSwap 12,4 GB) quando o problema era a bancada.

---

## 13. Armadilhas conhecidas

1. **Atualizar o `/opt` mexe nas duas portas.** Desde 2026-11-18 o 9B usa o mesmo
   `llama-server` do 27B (antes dependia do binário do Ollama, que podia derrubá-lo num
   upgrade). Um build novo que quebre o carregamento do Qwen3.5 derruba a compactação junto:
   teste `/start/compactor` sempre que trocar o `/opt`.
2. **Editar o launcher não entra em vigor sozinho.** Rode
   `systemctl --user restart llama-launcher.service` e confira `args_stale: false`. Não reinicie
   o 27B no meio de um turno: o cache de prompt morre junto, e o reprefill de 27 mil tokens
   custa ~90 s.
3. **Swap.** Com os dois modelos no ar o swap já chegou a 15,5 de 16 GiB (2026-09-25). Tirar o
   terceiro modelo grande não resolveu isso de vez: em 2026-10-01, com o 27B de pé havia ~20 h e
   nenhum outro modelo carregado, eram **13,5 de 16 GiB**, 10,9 deles do próprio 27B (seção 1).
   O swap baixo só vale logo depois da subida. **Não carregue modelo de ~20 GB pelo Ollama**
   (era o caso do `qwen3-coder30-cpu`, já removido): o swap esgota e o 27B entra em thrashing.
4. **Corrida de VRAM na subida do 27B.** Era o `small_model` no Ollama tomando a GPU enquanto o
   27B alocava; hoje o título sai no Haiku 5.5, então essa corrida específica acabou. O que
   **não** acabou é a margem: o buffer de prefill do 9B (~750 MiB com
   `-ub 1024` e `-c 65536`) e o pico do 27B (6.848 MiB) somam quase os 7.842 MiB utilizáveis.
   Se aparecer `cudaMalloc failed`, o problema é margem de VRAM, não o modelo. O plugin ainda
   chama `ollama stop` nos dois lados da carga, por segurança e porque é barato.
5. **`-ngl N` em modelo híbrido** offloada camadas por índice e erra as de atenção. Use `-ot`.
6. **Truncamento silencioso do Ollama** quando o prompt passa do `num_ctx` do Modelfile. Deixou
   de nos afetar em 2026-09-30, com o último tag saindo do caminho, mas continua verdadeiro —
   e é a razão de não voltar a pendurar nada do OpenCode no Ollama sem reler a seção 7.2.
7. **O slot de compactação não tem guarda para um terceiro modelo.** Apontá-lo para um modelo
   ruim é uma mudança de uma linha que só a auditoria diária percebe.
8. **Prefixo caro.** Um turno trivial no agente `typescript` gravou ~15 mil tokens de prefixo
   (base do OpenCode, schemas de tool, `AGENTS.md`), 27% do gatilho. Cada tool MCP ligada
   encarece todo turno e antecipa a compactação.
9. **O `opencode.jsonc` é reescrito por terceiro, e o `git` é a única defesa.** O
   `codebase-memory-mcp install/update` regrava o config dos clientes que detecta. Em
   2026-09-27, o update para o 0.11.0 voltou o arquivo re-serializado como JSON puro: 1.449
   linhas viraram 502 e as **952 linhas de comentário foram apagadas**, com os valores todos
   intactos. Tudo o que este guia documenta sobre a seção 8.1 (providers, limites, `compaction`)
   continua valendo depois disso — mas o *porquê* de cada número, que mora nos comentários, some
   sem aviso. `git checkout -- opencode.jsonc` recupera. Confira `git status` depois de todo
   update do cbm.
10. **A temperatura do agente vence a do servidor.** *(Não vale mais no OpenCode 2.3.2: em
    2026-11-21 o `/slots` mostrou a temperatura do SERVIDOR, 0.8, com o agente configurado em 0.7,
    e o request capturado do agente `dotnet` não traz `temperature`. Conferir de novo a cada update.)*
    O `--temp 0.7` do `ud4xl_args()` só vale
    para cliente que não manda `temperature`, e o OpenCode manda a do agente. Até 2026-09-30 os
    agentes do 27B mandavam 0.1, e o 27B reabria passo após passo com o mesmo parágrafo, byte a
    byte. O que está valendo se confere no servidor, não no arquivo:
    `curl -s localhost:8009/slots` mostra o `params` do request em curso.
11. **Driver NVIDIA atualizado sem reboot.** Em 2026-10-08 o PackageKit trocou os pacotes do
    driver (595.91.07 para 595.99.02), e o módulo carregado no kernel continuou o antigo. O que
    já estava na GPU segue funcionando: o 27B, de pé desde 06/10, não sentiu nada. Processo
    novo, porém, não consegue a GPU, e o `nvidia-smi` responde `Failed to initialize NVML:
    Driver/library version mismatch` **no stdout**, com código 18. Até um commit anterior, esse
    texto chegava ao `compactor_args` no lugar da VRAM livre e o 9B não subia. O sintoma no
    OpenCode era `Cannot connect to API: Unable to connect` em toda compactação, de ~2 em ~2 min,
    que é o prazo de 120 s do plugin esperando a `:8010` (seção 6.1 do guia de plugins). O
    journal mostrava `compactor started (PID …)` mesmo assim. Hoje o 9B sobe em CPU, com prefill a
    34,8 tok/s (6.749 tokens em 193,8 s, medidos no mesmo dia). O conserto é o reboot. Antes dele,
    não reinicie o 27B, porque ele voltaria sem GPU. Para conferir, compare
    `cat /proc/driver/nvidia/version` com `modinfo -F version nvidia`.
12. **Compactação que falhou e é refeita sai com o pai errado.** Uma compactação que termina em
    erro (a armadilha 11, por exemplo) fica pendente, e o próximo prompt a refaz com `parentID`
    igual a esse prompt, não ao pedido de compactação. O resumo órfão não corta o histórico do
    27B e entra inteiro no histórico da compactação seguinte. Foi assim que, em 2026-10-08, o 9B
    devolveu às 12:14 o resumo das 11:43 byte a byte, e a `guarda-copia-resumo` acusou
    `CÓPIA 100%`. O `resumo-delta.ts` cobre o pedido do 9B; o 27B, até a compactação seguinte,
    continua com o histórico longo. Pelo código do 1.18.35 (não testado), depois de uma
    compactação com erro prefira `/compact` a "Continue": ele cria pedido novo e o resumo sai
    com o pai certo. Detalhe na armadilha 25 do guia de plugins.
13. **`shell` é uma tool nativa; `execute` não é um terminal.** No OpenCode 2.0.28, o runtime
    de Code Mode só enxerga as ferramentas enumeradas no catálogo `tools.*`, enquanto `shell`
    é registrado fora dele (`codemode: false`). Por isso `tools.execute.run_shell` e
    `tools.shell` sempre falham, mesmo quando a chamada direta `shell` funciona no turno
    seguinte. Não desligue `execute`: ele é a superfície que agrega os MCPs em Code Mode.
    Corrija a instrução ao modelo e valide no evento da sessão que o comando saiu como
    `tool: "shell"`. O diagnóstico completo, o texto do erro e as sondas de regressão estão na
    armadilha 26 do guia de plugins.

14. **Sessão paga em `OAuth access token has been revoked` com o perfil do Claude válido.** Se o
    `.credentials.json` do perfil estiver em dia e o erro persistir, o problema está na
    credencial ativa do OpenCode, não no Claude. A credencial que a migração v1 → v2 copiou do
    `auth.json` não passa pelo `opencode-claude-auth-v2`: ela leva para a API um token
    estático, que deixa de valer na renovação seguinte do perfil. Confira se a ativa tem
    `methodID: "claude-code"` e, se não tiver, rode
    `opencode auth login anthropic --method claude-code`. Trocar de modelo ou reiniciar o
    service não muda a credencial ativa. O passo a passo está na seção 7.4 e na armadilha 27 do
    guia de plugins.

15. **Compactação PRESA não é compactação lenta, e o culpado é um `llama-server` vivo sem
    LISTEN.** Uma compactação do 9B custa 6–10 min de relógio, então "parece travada" é o estado
    normal dela. O que distingue: a presa não tem erro, não tem resposta e não avança no
    `llama-server-compactor.log`, cujo último byte é `cleaning up before exit...`. A causa é um
    teardown em deadlock — SIGTERM aceito, socket de LISTEN fechado, threads em
    `futex_wait_queue` — que deixa o pidfile mentindo `running` e faz o launcher responder
    `already_running` e `still_running` sem servidor nenhum na porta. **Não diagnostique pelo
    `/health` do launcher nem pelo `is_running`:** os dois olham o processo (PID e, desde
    2026-12-22, se é um `llama-server`), e o processo existe. Quem
    prova é `ss -ltnp | grep 8010` vindo vazio com uma ESTAB aberta. Desde 2026-10-24 o
    `stop_model` escala para `SIGKILL` nesse caso específico e devolve `killed`, então um
    `POST /stop/compactor` resolve; a receita de diagnóstico está na seção 12 e o incidente
    completo na 6.1. **O que NÃO consertamos:** a corrida de 2 s entre o `reaper` e uma
    compactação que chega logo depois do stop continua existindo — ela agora custa a subida de
    ~13–20 s, não o turno. E o `fetch` do provider segue sem timeout de requisição, de modo que
    qualquer outra forma de servidor mudo volta a prender o turno; é por isso que a guarda mira
    em não deixar servidor mudo existir.

16. **`subiu mas não ficou pronto em 300 s` pode significar que nada subiu.** A mensagem é do
    plugin, que confia no HTTP 200 do launcher, e `already_running` também é 200. Se o log citado
    não tem linha `=== wall-clock` deste boot, o `llama-server` não foi iniciado. Em 2026-12-22 a
    causa foi um pidfile anterior ao reboot com o PID reciclado (seção 6.1), corrigida no
    `is_running`. Editar o `llama-launcher.sh` não muda o daemon que já está no ar: com
    `args_stale: true` no `/health`, rode `systemctl --user restart llama-launcher.service`. O
    modelo carregado não cai, porque a unit usa `KillMode=process`.

17. **Variável de ambiente nova não chega a sessão já aberta.** `{env:VAR}` no `opencode.jsonc` é lida
    do ambiente do processo do OpenCode. Exportar a variável no `.bashrc` não alcança terminal aberto
    antes nem o `opencode serve --service`: o MCP falha com `needs_auth` e HTTP 401. Para segredo
    local, use `{file:caminho}`; o OpenCode recarrega o config e reconecta sozinho. Para conferir, use
    `grep -a 'server=<nome>'` no `opencode.log`: sem `-a` o `grep` para num trecho binário do log.

---

## Cópias locais em Markdown, PDF e configuração

Os fontes ficam em `~/.config/opencode/docs/guias-configuracao-local/`. Para atualizar as
cópias de consulta depois de alterar os guias, execute na raiz de `~/.config/opencode`:

```bash
bash bin/gerar-pdf-guias.sh $(basename -s .md docs/guias-configuracao-local/*.md)
cp opencode.jsonc llama-launcher.sh "$HOME/Downloads/files/opencode/config/"
cp agents/*.md "$HOME/Downloads/files/opencode/agents/"
```

O script usa Pandoc e Google Chrome headless e, com os nomes acima, atualiza todos os guias (sem
argumento, só os dois principais) em
`~/Downloads/files/opencode/md/` e `~/Downloads/files/opencode/pdf/`. A cópia de
`opencode.jsonc` fica em `config/` nesse destino, junto com a do `llama-launcher.sh` (os args
dos dois `llama-server`), e as duas representam os arquivos no momento da exportação. Elas não incluem os plugins, os arquivos de autenticação nem os overrides de
projeto e de ambiente; portanto, não é um backup completo da instalação ou da configuração
efetiva de cada sessão. Os diretórios `archive/` existentes são preservados.

Confira as cópias Markdown e a configuração com `cmp`, e a integridade dos PDFs com
`pdfinfo`. O conteúdo versionado continua sendo o Markdown do repositório; os PDFs são
gerados para consulta em Downloads.

---

## 14. Sites oficiais

**OpenCode**
- Site: https://opencode.ai
- Documentação: https://opencode.ai/docs
- Configuração e schema: https://opencode.ai/docs/config e https://opencode.ai/config.json
- Providers: https://opencode.ai/docs/providers
- Agentes: https://opencode.ai/docs/agents
- Plugins: https://opencode.ai/docs/plugins
- Código-fonte: https://github.com/sst/opencode

**llama.cpp**
- Repositório: https://github.com/ggml-org/llama.cpp
- `llama-server` (flags e API): https://github.com/ggml-org/llama.cpp/tree/master/tools/server
- Compilação com CUDA: https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md
- Receita de prefill (`--threads-batch`/`-ub`): https://github.com/ggml-org/llama.cpp/discussions/23262
- Formato GGUF: https://github.com/ggml-org/ggml/blob/master/docs/gguf.md

**Ollama**
- Site e biblioteca de modelos: https://ollama.com e https://ollama.com/library
- Documentação: https://docs.ollama.com
- Modelfile: https://docs.ollama.com/modelfile
- FAQ (variáveis `OLLAMA_*`): https://docs.ollama.com/faq
- Código-fonte: https://github.com/ollama/ollama

**Modelos**
- Qwen3.5-9B GGUF (Unsloth): https://huggingface.co/unsloth/Qwen3.5-9B-GGUF
- Qwen3.8-27B GGUF (Unsloth): https://huggingface.co/unsloth/Qwen3.8-27B-GGUF
- Documentação da Unsloth (quantizações UD, parâmetros recomendados): https://docs.unsloth.ai
- Qwen (Alibaba): https://qwen.ai e https://github.com/QwenLM
- Hugging Face: https://huggingface.co

**Infraestrutura**
- Drivers NVIDIA: https://www.nvidia.com/Download/index.aspx
- CUDA Toolkit: https://developer.nvidia.com/cuda-toolkit
- AI SDK, provider OpenAI-compatible (usado pelo OpenCode para os locais):
  https://ai-sdk.dev/providers/openai-compatible-providers/
- systemd (units de usuário): https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html
- Bun (type-check e testes dos plugins): https://bun.sh

**Compactação paga (sessões Opus/Sonnet)**
- Anthropic / Claude: https://www.anthropic.com e https://docs.anthropic.com

**Métricas de assinatura**
- OpenCode Quota: https://github.com/slkiser/opencode-quota
- Pacote npm: https://www.npmjs.com/package/@slkiser/opencode-quota

---

*Fontes locais deste guia: `~/.config/opencode/llama-launcher.sh`, `~/.config/opencode/opencode.jsonc`,
`~/.config/opencode/bin/opencode`, `~/.config/opencode/systemd/`, `~/.config/opencode/docs/`
(`catraca-compactacao-20260916.md`, `vias-onde-o-trabalho-roda-20260916.md`,
`compactacao-1.5b-reprovado-20260910.md`, `laco-27b-causa-20260929.md`), `git log` do
repositório de configuração e os logs em `~/.local/share/llama-launcher/`.*

*Conferido em 2026-10-03 contra: `opencode --version`,
`ollama --version`, `ollama list`, `nvidia-smi`, `nvcc --version`, `ss -ltnp`, `swapon --show`,
`/proc/<pid>/cmdline` e `/proc/<pid>/status` do `llama-server` da `:8009`, `GET /health` da `:8011`,
`bin/conferir-config.sh` (código 0), `tests/llama-launcher.test.sh`, os dois ramos reais de
`compactor_threads()` conferidos em `/proc/<pid>/cmdline`,
`systemctl --user list-timers` e os `.timer` de `systemd/`, `GET /slots` da `:8009`,
`~/.bashrc`, `ls ~/.ollama/imports/` e as seções `plugin`,
`enabled_providers`, `small_model`, `compaction`, `mcp`, `tools`, `agent` e `provider` do
`opencode.jsonc`. A parte do driver foi conferida em 2026-10-08 contra
`cat /proc/driver/nvidia/version`, `modinfo -F version nvidia`, `/var/log/apt/history.log`, o
journal do `llama-launcher`, o `llama-server-compactor.log` e o `opencode.log`.*

*Complemento de 2026-10-13: o fluxo de compactação da v2.0.28 e a remoção guardada do envelope
XML foram conferidos contra `plugin/llama-launcher.ts`, `tests/guardas.test.ts` (61 casos, 0
falhas), o type-check do TypeScript e `bin/conferir-config.sh` (código 0).*

*Complemento de 2026-10-14: o `@slkiser/opencode-quota` 5.0.2 foi conferido no runtime v2 por
`opencode plugin list` e `opencode-quota status`, com sondas válidas para OpenAI e Anthropic.*

*Complemento de 2026-10-14 (cota por perfil): `opencode plugin list` mostra
`SOURCE @slkiser/opencode-quota@5.0.2`; `bin/patch-quota-perfil.py --conferir` passou nas cópias
v4 e v5; e o provider patchado, chamado com `CLAUDE_CONFIG_DIR=~/.claude-work`, devolveu a conta
de trabalho. A regressão adicional do rótulo confirma `[Claude Pro: conta@perfil]`, sem repetir
`Claude`, para a fonte usada tanto pela janela principal quanto pela sidebar.*

*Complemento de 2026-10-14 (segunda rodada): o painel `pr-da-branch` passou a logar por
`lib/aviso.ts`, conferido contra `bun test tests/pr-da-branch.test.ts` (3 testes, 0 falhas),
`grep` de `console.` no `tui.tsx` (zero ocorrências) e três rodadas de
`bin/conferir-config.sh` — a versão em `HEAD` (17 falhas), a da árvore de trabalho (16) e a
mesma com `env -u OPENCODE_CONFIG_CONTENT` (14). As diferenças isolaram, nessa ordem, a
correção da âncora da quota e o falso positivo do bloco (5f) descrito na seção 3.4. As 14
falhas remanescentes foram conferidas contra o `settings.json` do perfil `.claude-work` e
contra `ls -la` do `node` que os hooks resolvem; corrigidos os dois defeitos do checker
descritos naquela seção, a rodada de dentro da própria sessão termina com **código 0 e zero
falhas**, e o extrator foi exercitado caso a caso — hook presente, hook apagado, caminho
absoluto inexistente, alvo via `$CLAUDE_CONFIG_DIR`, resolvedor sem alvo e comando de `PATH`.
Rodado `bin/snapshot-mcp-servers.sh` em seguida, o checker passa a terminar com **zero falhas
e zero avisos** — estado em que o último AVISO remanescente, o do retrato, também sai.*

*Complemento de 2026-10-24 (commit anterior): `bin/conferir-config.sh` e o hook
pre-commit terminaram com código 0. `bash tests/llama-launcher.test.sh`,
`bash -n llama-launcher.sh` e `git diff --check` também passaram. Os testes cobrem o piso
de 90 s, a proteção de PID alheio, a remoção do pidfile, a escalada para `SIGKILL` com
LISTEN fechado e o bloqueio do reinício após `still_running`. A suíte emitiu dois avisos
de `Broken pipe` nas verificações com `head`, sem falha das asserções. Essa validação usa
mocks de processo e porta; não equivale a uma nova reprodução do deadlock no servidor real.*

*Revisão de 2026-11-21: seções 8.2, 8.4, 9.3 e 12 atualizadas para o provider `claude-agent`, o
`opencode-quota` 6.3.0 e a remoção dos plugins obsoletos; conferidas contra `opencode.jsonc`,
`plugin/llama-launcher.ts`, `systemctl --user list-timers` e `bin/conferir-config.sh` (código 0).*

*Revisão de 2026-11-23: seção 8.2 aponta o erro "not available in this session's location" para o
`recent` antigo do `model.json`; conferido com `opencode run -m claude-agent/opus` (OK) e
`-m anthropic/claude-opus-5-5` (`Model unavailable`).*

*Complemento de 2026-12-22: o teste de PID reciclado falhou antes da correção do `is_running` e
passou depois, com o resto de `tests/llama-launcher.test.sh`. No launcher real, sem o pidfile velho,
o 27B ficou pronto em 14 s e respondeu a um prompt curto. Depois do restart da unit, o `/health`
deu `args_stale: false` e o 27B seguiu com o mesmo PID. O ciclo completo com reboot não foi repetido.
No vigia, o teste de PID reciclado também falhou antes e passou depois; a unit foi reiniciada com o
código novo, mas nenhuma pausa real do compactor foi observada ainda. O hook `pre-commit` foi
exercitado nos dois sentidos: recusou `bin/` fora do stage e passou com tudo em stage.*
