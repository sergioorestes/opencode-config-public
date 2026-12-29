# Plugins do OpenCode nesta máquina: instalação, configuração e ajuste para o 27B e o 9B

> **Atualização de 2026-12-29: MCP do WhatsApp, desativado por padrão.** Servidor MCP remoto em loopback
> (`http://127.0.0.1:47821/mcp`), separado dos plugins deste guia. As tools ficam só no
> agente `whatsapp`, sem shell e com envio sob confirmação. Consulte o [guia do MCP do WhatsApp](guia-whatsapp-mcp-local.md).

> **Atualização de 2026-12-24: aliases do `claude-agent` na família 5.6.** `claude-agent/opus` e
> `claude-agent/sonnet` resolvem para `claude-opus-5-6` e `claude-sonnet-5-6`; o `haiku` segue no 5.5.
> Nenhum plugin mudou. Sessão aberta e `serve --service` mostram o rótulo antigo até reiniciar.
> Detalhes em 7.5.

> **Atualização de 2026-12-22: `llama-server subiu mas não ficou pronto em 300 s` sem servidor
> nenhum.** O `llama-launcher.ts` não mudou; a causa era o launcher responder `already_running` por
> causa de um pidfile com PID reciclado depois de um reboot. Detalhes em 6.1.

> **Atualização de 2026-12-09: MCP do Visual Paradigm, desativado por padrão.** Servidor MCP
> remoto em loopback (`http://127.0.0.1:8931/mcp`), separado dos plugins deste guia, servido pelo
> plugin do Visual Paradigm CE 18.1. Entrada `mcp.vp` com `"enabled": false`: habilite em /mcps com
> o Visual Paradigm aberto. Consulte o [guia do MCP do Visual Paradigm](guia-visual-paradigm-mcp-local.md).

> **Atualização de 2026-11-26: `idioma-pt-br.ts` de volta, agora na v2.** O plugin ficou fora de
> carga de 13/10 a 26/11: a migração para a v2 o arquivou e ninguém o portou, embora o hook
> `experimental.chat.system.transform` continue existindo. Medido no `opencode.db` (23–26/11, 258
> textos do `llamacpp/qwen3.8-27b`): 25 (≈10%) saíram em inglês, todos narração entre chamadas de
> ferramenta (`finish=tool-calls`); as 28 respostas finais (`stop`) saíram em português. Na
> compactação local, 9 de 217 resumos saíram com o corpo em inglês, porque o sistema podado não
> pedia idioma. Agora o plugin põe a regra no **fim** do system de todo turno, e o
> `llama-launcher.ts` acrescenta `INSTRUCAO_IDIOMA_LOCAL` ao sistema da compactação local.
> Detalhes em 6.2 e 10.1.1.

> **Atualização de 2026-11-24: o `llama-launcher.ts` encurta e destrava a compactação local.** O
> hook `http.request` poda o sistema do pedido de compactação para só a instrução do plugin (o
> core mandava o prompt inteiro do agente, ~15k tokens), grava o último corpo em
> `ultima-compactacao.json` para replay e registra a sessão dona do 27B e da compactação em
> `dono-27b`/`dono-compactor`, que o vigia `prioridade-27b.sh` usa para não pausar a compactação
> em segundo plano da própria sessão. O `checar-compactacao.py` decide "inglês" pelo texto, não
> pelos cabeçalhos da v2. Detalhes em 10.1.1 e no guia do llama.cpp (seções 6, 9 e 10.2).

> **Atualização de 2026-11-21: plugins obsoletos removidos.** Saíram do repositório o
> `plugin-desligado/` inteiro (8 arquivos, inclusive o `normaliza-tool-input`), os plugins v1 de
> `archive/plugins-v1/` com o `lib/resumo-delta.ts` e os 30 testes que só exercitavam esse código,
> o `bin/renova-credencial-claude.sh` com as duas units, e os patches V4/V5 do
> `bin/patch-quota-perfil.py`, que agora só carrega o V6 (A6, H6, K). As cópias
> `opencode-claude-auth-v2@0.4.0-beta.6` e `opencode-quota@5.0.2` saíram do cache do OpenCode.
> Tudo continua no histórico do git; as seções que citam esses arquivos ficam como histórico.

> **Atualização de 2026-11-21: Claude pelo provider nativo `claude-agent`.** O
> `opencode-claude-auth-v2` saiu: o Claude agora roda pelo provider `claude-agent` do OpenCode
> 2.2.3+, que usa o `claude` instalado e o login dele (`claude auth login`), conectado uma vez
> com `opencode auth login claude-agent --method claude-login`. A conta continua vindo do
> `CLAUDE_CONFIG_DIR` que o wrapper fixa por perfil: conferido que `--work` grava a sessão do
> Claude Code em `~/.claude-work` e `--personal` em `~/.claude-personal`. Os modelos são os aliases
> `claude-agent/opus`, `sonnet` e `haiku`, que hoje resolvem para a família 5.5; o `anthropic`
> saiu do `enabled_providers`. A compactação dedicada mapeia `claude-agent/opus` → `claude-agent/haiku`
> (conferido com uma compactação real). As ferramentas continuam sendo as do OpenCode, com
> permissões e guardas, mas rodam uma de cada vez nesse provider. A cota vem do caminho do Claude
> Code no `opencode-quota` 6.x, coberto pelo (A6). O `renova-credencial-claude.sh` e a seção 7.4
> ficam como histórico.

> **Atualização de 2026-11-21: `opencode-quota` 6.3.0 na chave `plugins`.** O pacote saiu da
> chave legada `plugin` (5.0.2) para `plugins`, pinado em `@6.3.0`. A config agora é
> `opencode-quota/settings.jsonc`, convertida pelo próprio pacote; o `quota-toast.jsonc` foi
> removido (a versão antiga de `opencode-quota/quota-toast.jsonc`). A 6.x ainda lê o Claude Code em
> `~/.claude` fixo e os logins do `opencode.db` global, então o `bin/patch-quota-perfil.py` ganhou
> o conjunto V6: (A6) caminho da credencial pelo `CLAUDE_CONFIG_DIR` e (H6) login do perfil em
> `readAnthropicLogins`, de onde também sai a identidade do cache; o (K) continua. O patch de TUI
> da 5.0.2 caiu: a 6.x põe a linha de status no espaço livre do rodapé (conferido renderizando o
> TUI em 150 e 90 colunas, inclusive durante uma resposta) e o wrapper recolhe a seção Quota a cada sessão, como já fazia com a MCP. A 6.1+ também
> mede a cota do provider `claude-agent`. Sessão aberta sem `--model` usa o `serve --service`
> compartilhado, que só carrega o código patcheado depois de `opencode service restart`.

> **Atualização de 2026-11-21: Todo nativo e `normaliza-tool-input` desligado.** O OpenCode 2.2+
> tem `todowrite` e o painel **Todo** da sidebar nativos, ligados por `"experimental": { "todo": true }`
> no `opencode.jsonc`. O `plugins/todo-compat/` e seus testes foram removidos; o `zod`, que só ele
> usava, saiu do `package.json`. A `lista-estagnada` foi conferida com o `todowrite` nativo. O
> `local.normaliza-tool-input` foi para `plugin-desligado/`: duas sessões Anthropic na v2.3.2, com
> chamadas paralelas e edições grandes, não reproduziram o `tool_use.input` escalar. Se o erro
> voltar, mova o arquivo de volta para `plugin/` e restaure o teste com `git show`. As seções 8.1
> e 8.2 ficam como histórico.

> **Atualização de 2026-11-18: llama.cpp build 12512 nas duas portas.** O `/opt/llama.cpp` foi
> recompilado e a `:8010` deixou o `llama-server` do Ollama pelo mesmo binário da `:8009`.
> Nenhum plugin mudou: o `plugin/llama-launcher.ts` continua chamando `/start/compactor`, e o
> alias `qwen35-9b-q4km` é o mesmo. Detalhes no guia do llama.cpp.

> **Atualização de 2026-11-16: MCP do Slack conectado por padrão e com envio.** Servidor MCP
> remoto, separado dos plugins deste guia. Escopos novos `chat:write` e `files:write`; as tools de
> envio pedem confirmação via `permission`. Consulte o [guia do MCP do Slack](guia-slack-mcp-local.md).

> **Atualização de 2026-11-16: modelos pagos atualizados.** No `llama-launcher.ts`, a
> compactação dedicada passou a mapear Opus 5.5 → Haiku 5.5 e GPT-6.1 Terra/GPT-6.2 Sol → GPT-6 Luna
> `low`. Os detalhes da troca estão no guia do llama.cpp.

> **Atualização de 2026-11-13: servidores locais reinstalados, plugins sem mudança.** O Ubuntu
> 26.04 foi reinstalado e o `/opt/llama.cpp`, os GGUF, o CUDA (agora 13.5.0) e o Ollama
> 0.32.13 voltaram (guia do llama.cpp, seções 3.1 a 3.3). Nenhum plugin nem o `opencode.jsonc`
> mudou. O `llama-launcher` respondeu `/start/ud4xl` e `/start/compactor` chamado à mão, e
> passaram o `bin/conferir-config.sh` e o `tests/llama-launcher.test.sh`. A subida disparada
> pelo `plugin/llama-launcher.ts` dentro de uma sessão do OpenCode (seção 6.1) ainda não foi
> exercitada depois da reinstalação.

> **Atualização de 2026-11-08: cota OpenAI, painel de PR e sidebar no OpenCode 2.2.6.** A cota
> OpenAI só funciona com credencial `chatgpt-browser`: com `chatgpt-token-sharing`, o endpoint
> de uso responde 401 mesmo com token válido. A credencial antiga também precisa sair, porque o
> plugin de cota consulta todas, inclusive as inativas (seção 7.1 e armadilha 30). O painel de
> PR não some mais em falha de rede: o timeout do `gh` subiu para 20 s e a falha mantém o PR
> exibido (seção 8.1). `session.sidebar` voltou a `auto`, porque `show` não é valor válido na
> 2.2.6. O `opencode-openai-codex-auth` não aparece mais em `opencode plugin list` (seção 7.3).

> **Atualização de 2026-10-28: os guardas não viam o `shell` da v2, e editar não prova
> progresso.** A sessão `ses_e87a2ffb7ffe…` (agente `dotnet`, 27B) rodou cerca de
> 22 h sem prompt humano, passou por 18 compactações e repetiu o mesmo erro de execução em 8
> delas. Nenhum guarda agiu, por dois motivos:
> (1) desde a migração de 2026-10-12 a ferramenta `bash` se chama `shell`, e os conjuntos `LEITURA`
> do `guarda-ciclo` e do `guarda-recontexto` só listavam `bash`. No replay sobre o v2, o
> `guarda-ciclo` travou **0** vezes; com `shell`, travaria 5 vezes em 4 sessões do 27B;
> (2) o `guarda-recontexto` zera a contagem em qualquer `edit`, e a sessão editava a cada ciclo
> sem mudar o resultado. Os dois conjuntos agora incluem `shell`, e entrou o
> `guarda-erro-persistente.ts`, que acompanha a mensagem de erro entre os ciclos de compactação.
> Seções 3.0, 6.6, 6.11, 6.13, 10.3, 11 e 12, e armadilha 29.

> **Atualização de 2026-10-24 — o limite do "deixe falhar no provider".** O
> `garantirCompactor` desiste depois de 120 s e deixa a requisição seguir, contando com o
> `Cannot connect to API` da porta fechada. Um `llama-server` com teardown em deadlock fechou o
> LISTEN mas manteve o socket ESTAB do cliente, e o `fetch` do provider — que não tem timeout de
> requisição — prendeu o turno por 11 min, sem erro e sem resposta. A correção foi no launcher;
> o plugin segue sem timeout. Seção 6.1 e armadilha 28.

> **Atualização de 2026-10-23 — compactação local do Qwen 9B.** Foram aplicadas a espera
> limitada pela cauda do turno do 27B, a redução da entrada com preservação do início e do fim
> das saídas de ferramentas e a configuração explícita do corpo HTTP da v2. A janela permanece
> em 65.536 tokens e a saída em até 8.192. O ganho de desempenho após a mudança ainda não foi
> medido. Contrato atual na seção 10.1.1.

> **Atualização de 2026-10-23 — `codex-work` não é um lançamento do OpenCode.** O alias
> `codex-work`, definido no `~/.bashrc`, executa
> `CODEX_HOME=~/.codex-work $HOME/.local/bin/codex`: ele abre o **Codex CLI nativo** e isola
> configuração, autenticação e histórico em `~/.codex-work`. Nenhum plugin documentado neste
> guia participa desse caminho. O nome parecido `oc-codex-work` continua sendo o lançamento
> do **OpenCode** autenticado pelo `opencode-openai-codex-auth`, com GPT-6.2 Sol `medium`.
>
> **Correção de 2026-10-14 — a cota mostrava a conta do outro perfil.** Numa sessão
> `oc-claude-work`, a linha de cota exibia `[Claude Claude Pro: <e-mail da conta pessoal>]`.
> A 5.0.2 lê os logins Anthropic da tabela `credential` do `opencode.db`, que é uma só para os
> dois perfis, e o login ativo ali era o importado de `~/.claude-personal`. As chamadas ao
> modelo não foram afetadas: o `opencode-claude-auth-v2` assina cada request com o
> `.credentials.json` do `CLAUDE_CONFIG_DIR` do processo. O `bin/patch-quota-perfil.py` ganhou
> patches para a v5 e voltou a rodar no `conferir-config.sh`, de onde tinha saído na migração;
> o pacote foi pinado em `@5.0.2`, e o `tui.json` legado perdeu a entrada da 4.8.2. Detalhe na
> seção 7.1.2 e na armadilha 18.
>
> **Complemento de 2026-10-14 — nome do provider sem repetição.** Mesmo depois de a conta
> correta ser selecionada, o patch (H) entregava o alias `Claude Pro: <e-mail>` para
> `formatCredentialDisplayNames`, que já acrescenta `Claude`. A janela principal e a sidebar
> exibiam, por isso, `Claude Claude Pro`. O patch (J) passou a guardar somente
> `Pro: <e-mail>` como alias; as duas superfícies agora mostram `Claude Pro: <e-mail>`. A
> regressão roda depois de todos os patches v5 e confere o rótulo final e o token do perfil.
>
> **Correção de 2026-10-14 — atualização ao vivo da sidebar Todo.** A redação anterior
> confundia persistência correta com atualização visual comprovada. O `todowrite` gravava e a
> leitura RPC devolvia a lista nova, mas o painel podia permanecer com o estado anterior: a
> TUI dependia somente do evento RPC efêmero e o `render` destruía a reatividade do slot ao
> desestruturar `sessionID`. O componente agora preserva o getter reativo, mantém o evento RPC
> como caminho rápido e também reconcilia em `session.tool.success`, evento público acompanhado
> pelo host depois de reconexões. O painel de PR continua isolando estado por sessão, usando a
> localização do `sessionID`, sincronizando o VCS no polling e descartando respostas atrasadas.
>
> **Atualização de 2026-10-14 — métricas de cota no OpenCode 2.0.28.** O
> `@slkiser/opencode-quota` foi atualizado para a **5.0.2**, versão compatível com o runtime
> v2. O plugin está carregado como `@slkiser/opencode-quota.server`, consulta as credenciais
> do `opencode.db` e exibe consumo percentual, contagem regressiva das janelas de 5 horas e
> semanal e tokens da árvore da sessão. As sondas ao vivo confirmaram OpenAI/Codex e
> Anthropic/Claude. A seção 7.1 descreve a instalação atual; a antiga 4.8.2 e seus patches
> locais ficaram documentados apenas como legado.
>
> **Correção de 2026-10-14 — `OAuth access token has been revoked`.** Toda sessão
> `anthropic/*` falhava na primeira chamada com `AI.Error.Authentication: OAuth access token
> has been revoked.` A migração v1 → v2 (2026-10-11 23:59) copiou o `auth.json` para a tabela
> `credential` do `opencode.db` como `methodID: "oauth"`, sem `metadata`. O
> `opencode-claude-auth-v2` só assina o request quando a credencial ativa tem
> `methodID: "claude-code"` e a marca `opencode-claude-auth/claude-code-oauth: "v1"`; com a
> credencial migrada, o hook `http.request` sai sem agir e o provider nativo envia o token
> congelado na migração, vencido desde 2026-10-12 03:22 e já substituído pelas rotações do
> `~/.claude-personal`. A correção foi `opencode auth login anthropic --method claude-code`, que importa a
> credencial do Claude Code sem abrir navegador. Detalhe na seção 7.4 e na armadilha 27.
>
> **Atualização de 2026-10-14 — parser, aliases e sidebar.** O erro
> `Unterminated string constant (3:102)` vinha do JavaScript malformado gerado para uma
> chamada de `execute`, não do shell nem do backend da ferramenta; a chamada corrigida fecha
> a string e usa o campo `status: "completed"`. Os atalhos `oc-claude-work` e
> `oc-claude-personal` foram alinhados ao **Claude Opus 5.5**. Para `typescript` e `python`, o
> wrapper mantém `context7` ligado e `mslearn` desligado no sidebar de toda sessão nova, com
> uma checagem dedicada no `bin/conferir-config.sh` para impedir regressão.
>
> **Atualização de 2026-10-13 — estado atual no OpenCode 2.0.28.** A API de plugins mudou da
> função v1 para definições `Plugin.define({ id, setup })`. A camada ativa tem quatro plugins
> locais de servidor (`guarda-ciclo`, `guarda-laco-tool`, `guarda-recontexto` e
> `llama-launcher`), o plugin híbrido `local.todo-compat` (`server` + `tui` + `rpc`) e o pacote
> `opencode-claude-auth-v2@0.4.0-beta.6`. Os plugins v1 retirados foram preservados em
> `archive/plugins-v1/`; as seções históricas abaixo continuam úteis para o racional e as
> medições, mas não representam o inventário carregado. A fonte operacional é
> `opencode api plugin.list`.
>
> **Correção de 2026-10-13 — `shell` não pertence ao Code Mode.** No OpenCode 2.0.28,
> `shell` é uma ferramenta nativa de nível superior e fica deliberadamente fora do catálogo
> executável por `execute`. A sessão `ses_ec8c264b2ffe…`, no agente `dotnet` com
> o Qwen3.8 27B, inferiu o caminho inexistente `tools.execute.run_shell` oito vezes e recebeu
> `Unknown tool 'execute.run_shell'`. A regra global agora manda chamar `shell` diretamente e
> reserva `execute` aos caminhos exatos exibidos em seu catálogo `tools.*`. Uma sessão nova e
> um fork da sessão contaminada executaram `shell` corretamente; veja a armadilha 26.
>
> Duas correções motivaram esta revisão. Primeiro, a v2 não oferece `todowrite`,
> `session.todo` nem `todo.updated`: manter a permissão no JSONC não cria a ferramenta, e por
> isso a sidebar abaixo do MCP ficava vazia. O `plugins/todo-compat/` agora registra
> `todowrite`, persiste a lista por sessão, publica `updated` por RPC e acrescenta o painel
> **Todo** em `sidebar.content`; ele não substitui uma implementação nativa futura. O painel
> só é renderizado quando a sessão tem pelo menos um item, evitando ocupar espaço na sidebar
> com um estado vazio. Segundo, a v2 removeu o modelo separado de compactação. Desde
> 2026-10-15, o `llama-launcher` mantém Qwen3.8 no compactador 9B local e usa o `result` do
> hook `compaction` para gerar o resumo em Haiku 5.5 nas sessões Opus 5.5 e em Luna `low` nas
> sessões Terra.
>
> **Estado em 2026-10-04, conferido contra o disco na mesma data; as seções 1, 2.2, 3.1, 3.3,
> 6.1, 6.3, 6.8, 6.12, 10.3, 10.4, 12 e 13 foram atualizadas e conferidas em 2026-10-07** (6.1,
> 6.3, 6.8, 6.12, 10.3 e as armadilhas 4 e 23 de novo à noite, com a segunda versão do
> `resumo-delta.ts` e a reavaliação das threads do compactor; 3.1 e 6.12 de novo em 2026-10-08,
> com a regra do Concluído, o filtro de item vazio, a marca `pedido=acumula` e a revisão
> agendada; 6.1 e 12 também em 2026-10-08, com o compactor que não subia por causa do driver
> NVIDIA trocado sem reboot; 3.1, 6.8, 6.12, 10.3, 12 e a armadilha 25 na tarde de 2026-10-08,
> com o resumo órfão; 3.1, 6.11, 11 e 12 na noite de 2026-10-08, com a volta repetida do
> `guarda-ciclo.ts`). Este documento é o
> companheiro de `guia-opencode-llamacpp-ollama-local.md`: aquele descreve os servidores
> (`llama.cpp` em `:8009` e `:8010`) e os limites de janela; este descreve
> a camada de plugins que roda por cima deles. Os números e as constantes vêm dos próprios
> arquivos em `~/.config/opencode/plugin/`, do `opencode.jsonc` e do `cli.json`. Quando um
> valor daqui divergir de um arquivo vivo, vale o arquivo: os cabeçalhos de comentário dos
> plugins são o diário de engenharia, e este guia é um resumo deles.
>
> **O que mudou de 2026-09-29 a 2026-10-08 e atravessa o documento.**
>
> 1. **Entrou o `guarda-ciclo.ts`** (seção 6.11).
> 2. **O Ollama saiu do caminho de inferência.** Em 2026-09-30 o `small_model` passou para o
>    compactador da `:8010`; hoje ele está no Haiku 5.5. Nenhum agente aponta para a `:11434`.
>    Onde este guia cita o Ollama, é
>    histórico, e o histórico importa: parte das decisões de plugin (as duas cópias da regra
>    de idioma, por exemplo) foi tomada contra o truncamento silencioso dele.
> 3. **A causa do laço do 27B era o sampler.** Os agentes mandavam `temperature: 0.1`, que vence o
>    `--temp 0.7` do servidor (seção 9.1). Com a temperatura em 0.7, quatro plugins foram
>    revistos e **três saíram**: o `guarda-leitura-sem-achado.ts`, que induzia a cópia (6.5), o
>    `guarda-sem-producao.ts` (6.7) e o `cbm-augment.ts` (3.3). O pacote `@tarquinen/opencode-dcp`
>    também saiu (7.2). Ficam **9 plugins locais, 3 de npm e 1 de TUI próprio**, e **três** guardas de
>    laço. Medição em `../laco-27b-causa-20260929.md`.
> 4. **O resumo do 9B voltou ao português** (noite de 2026-10-01). A exigência do
>    `resumo-com-conteudo.ts` estava em inglês e era o último texto do prompt de compactação,
>    então vencia a regra de idioma: 17 de 107 resumos saíram em inglês. Foi traduzida (6.3), e o
>    `checar-compactacao.py` ganhou a classe 6 para vigiar isso. No mesmo dia: `--presence-penalty`
>    1.0 e 0.5 reprovados por laço (9.1), gramática GBNF para o resumo testada e estacionada em
>    `plugin-desligado/` (3.4), e o dcp virou o suspeito das cópias de resumo (7.2).
> 5. **A subida do compactador passou a proteger o 27B concorrente** (03/10). O plugin continua
>    apenas garantindo a `:8010`; o launcher consulta `/slots` e escolhe `4/4` quando o 27B
>    está processando, `10/20` quando está ocioso e `4/4` se a sonda falhar. Desde 23/11, com o
>    `prioridade-27b.service` ativo, é sempre `10/20` (o vigia já pausa o 9B; +23% de geração).
> 6. **Compactação deixou de parar o processo** (05/10; política revisada em 10/10 — ver o item
>    9). Nessa versão, o `guarda-recontexto.ts` passou a reconhecer escrita e aumento de itens
>    `completed` como progresso, redirecionava laços pelo system prompt e avisava, mas nunca
>    alterava `output.enabled`. Cópia literal do resumo continuou apenas gerando erro visível.
> 7. **O 9B deixou de ver o que só acumula** (07/10). O `resumo-delta.ts` (seção 6.12) manda o
>    resumo anterior sem o corpo de `## Detalhes Importantes`, `### Concluído` e
>    `## Arquivos Relevantes`; o 9B escreve ali só o novo, e o plugin junta ao anterior antes de
>    gravar, então o 27B continua lendo o resumo inteiro. A primeira versão, do mesmo dia, só
>    *pedia* as seções que mudaram, e o 9B ignorou em 5 de 5 compactações reais. A
>    `guarda-copia-resumo.ts` e o `checar-compactacao.py` medem a herança sobre o delta. Ficam
>    **10 plugins locais**.
> 8. **Os guardas de laço tinham um teto de período** (08/10). A concentração do `guarda-ciclo.ts`
>    só pegava ciclo de até 3 chamadas e o `guarda-laco-tool.ts` só travava até 4; uma volta de
>    seis `bash` do 27B girou até o abort manual. O `guarda-ciclo.ts` ganhou a volta repetida, de
>    2 a 8 chamadas (seções 6.11 e 11).
> 9. **O redirecionamento sozinho não tira a sessão do laço** (10/10). A política do item 6 tirou
>    o degrau terminal do `guarda-recontexto.ts`: ele injetava a ordem de escrever **uma vez** e
>    depois nunca mais agia. Medido na `ses_ede682211ffe…` (agente `dotnet`,
>    `llamacpp/qwen3.8-27b`): redirecionada na 6ª compactação, seguiu até a **17ª** — 11
>    compactações e ~5h30 de GPU depois do empurrão, 745 leituras, zero escrita, encerrada por
>    cancelamento manual. Recuperação do redirecionamento sozinho: **0 de 2** sessões desde 05/10. O
>    corte de `output.enabled` voltou, agora **um ciclo depois** do redirecionamento (seção 6.6).

---

## Sumário

1. [Por que existem plugins nesta configuração](#1-por-que-existem-plugins-nesta-configuração)
2. [Como o OpenCode carrega plugin: dois diretórios e duas listas](#2-como-o-opencode-carrega-plugin-dois-diretórios-e-duas-listas)
3. [Inventário do que está ativo](#3-inventário-do-que-está-ativo)
4. [Instalação e ambiente de build](#4-instalação-e-ambiente-de-build)
5. [A única superfície de aviso permitida (`lib/aviso.ts`)](#5-a-única-superfície-de-aviso-permitida-libavisots)
6. [Os plugins locais, um a um](#6-os-plugins-locais-um-a-um)
7. [Os plugins de npm](#7-os-plugins-de-npm)
8. [O plugin de TUI](#8-o-plugin-de-tui)
9. [Ajustes exigidos pelo Qwen3.8 27B (`:8009`)](#9-ajustes-exigidos-pelo-qwen38-27b-8009)
10. [Ajustes exigidos pelo Qwen3.5 9B de compactação (`:8010`)](#10-ajustes-exigidos-pelo-qwen35-9b-de-compactação-8010)
11. [Como os guardas não se atrapalham: um eixo por plugin](#11-como-os-guardas-não-se-atrapalham-um-eixo-por-plugin)
12. [Operação, verificação e diagnóstico](#12-operação-verificação-e-diagnóstico)
13. [Armadilhas conhecidas](#13-armadilhas-conhecidas)
14. [Sites oficiais](#14-sites-oficiais)

---

## 1. Por que existem plugins nesta configuração

Quase todo plugin local desta máquina existe por um motivo só: **o modelo local não obedece a
instrução de prompt com a confiabilidade que a operação exige**, e o que o prompt não segura,
a ferramenta tem de recusar. Os cabeçalhos dos arquivos registram o incidente que originou
cada um — sessão, data, agente e modelo.

A divisão é clara:

| Classe | O que faz | Exemplos |
|---|---|---|
| **Infraestrutura** | sobe servidor, injeta regra, formata saída | `llama-launcher.ts`, `idioma-pt-br.ts`, `resumo-com-conteudo.ts`, `resumo-delta.ts` |
| **Guarda de laço** | detecta repetição e recusa ou avisa | `guarda-laco-tool.ts`, `guarda-recontexto.ts`, `guarda-ciclo.ts` |
| **Guarda de compactação** | vigia a qualidade do resumo do 9B | `guarda-copia-resumo.ts` |
| **Disciplina de painel** | força o modelo a manter a lista de tarefas viva | `lista-estagnada.ts` |
| **Autenticação e cota** | credencial e consumo de assinatura | `opencode-claude-auth`, `opencode-openai-codex-auth`, `@slkiser/opencode-quota` |

Nenhum guarda de laço tem conhecimento de sampler, e isso tem um custo que foi pago: por um mês,
os guardas trataram sintomas de uma temperatura quase greedy (0.1) que ninguém via. Antes de
escrever guarda nova para um laço do 27B, confira o sampler **que chega ao servidor**
(`curl -s localhost:8009/slots`), não o do arquivo. Os guardas que sobraram continuam
necessários, e isso foi medido (seção 9.1): um ciclo que já se formou no contexto sobrevive à
temperatura certa.

---

## 2. Como o OpenCode carrega plugin: dois diretórios e duas listas

Este é o ponto que mais confunde, e vale entendê-lo antes de instalar qualquer coisa. Há
**dois mecanismos de carga simultâneos**, e eles não se substituem.

### 2.1 Carga automática dos diretórios `plugin/` e `plugins/`

O OpenCode 2 carrega definições no nível de `~/.config/opencode/plugin/` e pacotes locais em
`~/.config/opencode/plugins/`, mesmo sem entrada explícita no `opencode.jsonc`. É por isso que
os guardas/launchers de `plugin/` aparecem em `plugin.list` sem repetição na
chave `plugins`.

Três consequências práticas:

- **Um módulo de apoio dentro de `plugin/` seria carregado como plugin.** É exatamente por
  isso que `lib/aviso.ts` mora fora, em `~/.config/opencode/lib/`, e é importado por caminho
  relativo (`../lib/aviso.ts`).
- **Desligar um plugin local é TIRAR o arquivo de `plugin/` ou `plugins/`**, não comentar a
  linha. Desde 2026-11-21 não há pasta de desligados: apague o arquivo, e o git guarda a versão.
- **Os arquivos `.bak-*` são inertes** porque o carregador só olha `.ts`. Eles são fotografias
  de versões antigas, guardadas de propósito, e o `tsconfig.json` os exclui do type-check.

### 2.2 Lista explícita em `opencode.jsonc`

```jsonc
"plugins": [
  "@slkiser/opencode-quota@6.3.0"
]
```

A lista explícita fica para **plugin de npm**. Plugins locais descobertos pelo runtime não são
duplicados ali. A documentação v2 usa `plugins`, no plural; a chave legada `plugin`, que o
instalador do `opencode-quota` 5.0.2 gravava, saiu em 2026-11-21. O carregamento se prova com
`opencode plugin list` (coluna `SOURCE`).

Até 2026-10-14 a entrada era `@latest`, tratada como exceção ao pin. Ela foi pinada porque o
pacote carrega patches locais (seções 7.1.1 e 7.1.2) que um bump apaga em silêncio. A checagem
de pin do `conferir-config.sh` só olhava `plugins` quando essa chave existia, e por isso o
`@latest` passava; desde então ela lê as duas chaves. O `npx … init` do pacote pode regravar a
entrada: depois de rodá-lo, confira o `opencode.jsonc`, que o commit seguinte reprova se a
versão não estiver fixa.

> **A ordem desta lista NÃO é a ordem dos hooks.** Arquivo declarado e arquivo achado na pasta
> são deduplicados (cada plugin carrega uma vez), e a ordem em que os hooks disparam é a da
> lista resultante, que o `opencode debug info` imprime em `plugins:`. Em 2026-10-07 ela punha
> os de npm primeiro e, entre os locais, `idioma-pt-br` → `resumo-com-conteudo` →
> `resumo-delta`, o que faz da instrução de delta o último texto do pedido de compactação.
> Depois de mexer na lista, confira ali, não aqui.

> **`plugins/`, com "s", TAMBÉM carrega sozinha.** Medido em 2026-09-17 com sondas no-op e
> `opencode debug config`, e registrado no bloco (4e) do `bin/conferir-config.sh`:
>
> | Caminho | Carrega? |
> |---|---|
> | `plugin/x.ts`, `plugin/x.js` | sim |
> | `plugins/x.ts`, `plugins/x.js` | **sim** |
> | `plugins/sub/x.ts` | não — subpasta fica de fora |
>
> Não medido: `.mjs`, `.cjs`, `.tsx` no nível de cima. Sonde antes de confiar.
>
> É por isso que plugin em subpasta **precisa** estar declarado, e `plugins/cbm-augment.ts`
> rodava **sem** estar (estava no nível de cima) até ser desligado em 2026-10-01 (seção 3.3).

> **Plugin de npm entra PINADO, sem exceção.** A regra foi paga: um plugin em `@latest` quebrou
> por atualização automática e a saída foi removê-lo, junto com todos os agentes dele. O
> `bin/conferir-config.sh` reprova entrada sem versão em `plugins`, `plugin` e `cli.json`, e o
> bump é deliberado. A exceção que existia, `@slkiser/opencode-quota@latest`, acabou em
> 2026-10-14.

### 2.3 Configuração do TUI em `cli.json`

```jsonc
{
  "$schema": "https://opencode.ai/v2/cli.json",
  "plugins": ["./plugins/pr-da-branch"],
  "keybinds": { "session.toggle.thinking": "<leader>d" }
}
```

Na v2, um único pacote pode declarar superfícies de servidor, TUI e RPC. O
`local.pr-da-branch`, cujo `server.ts`
é apenas o ponto de entrada mínimo exigido pela v2, entra explicitamente por
`./plugins/pr-da-branch` em `cli.json.plugins` e implementa o painel em `tui.tsx`.

O `tui.json` da v1 continua no repositório, mas a v2 só o lê para **migrá-lo** ao `cli.json`, e
apenas quando o `cli.json` não existe (string `migrated cli config` no binário 2.0.28). Enquanto
o `cli.json` existir, ele é inerte. Em 2026-10-14 saiu dele a entrada
`@slkiser/opencode-quota@4.8.2`: numa migração, ela carregaria a cota pela segunda vez, já que o
`opencode.jsonc` traz o pacote inteiro (servidor e TUI).

---

## 3. Inventário do que está ativo

### 3.0 Inventário v2 conferido em 2026-11-21

| ID | Origem | Superfícies | Papel |
|---|---|---|---|
| `local.guarda-ciclo` | `plugin/guarda-ciclo.ts` | server | detecta ciclos de ferramentas |
| `local.guarda-laco-tool` | `plugin/guarda-laco-tool.ts` | server | recusa repetição de chamada |
| `local.guarda-recontexto` | `plugin/guarda-recontexto.ts` | server | vigia progresso entre compactações |
| `local.guarda-erro-persistente` | `plugin/guarda-erro-persistente.ts` | server | corta o auto-continue quando o mesmo erro volta ciclo após ciclo (seção 6.13, desde 2026-10-28) |
| `local.idioma-pt-br` | `plugin/idioma-pt-br.ts` | server | regra de português no fim do system de todo turno (seção 6.2, de volta em 2026-11-26) |
| `local.llama-launcher` | `plugin/llama-launcher.ts` | server | sobe modelos e roteia compactação 27B → 9B |
| `local.lista-estagnada` | `plugin/lista-estagnada.ts` | server | lembra o modelo de reescrever a lista parada; em Code Mode, no resultado do `execute` (seção 6.9, desde 2026-10-20) |
| `local.pr-da-branch` | `plugins/pr-da-branch/` | server mínimo, TUI | mostra o PR da branch atual na sidebar |
| `claude-agent` (nativo) | provider do OpenCode 2.2.3+ | server | Claude pelo `claude` local e o login do perfil; substituiu o `heymaaz.claude-auth-v2` em 2026-11-21 |
| `@slkiser/opencode-quota.server` | `@slkiser/opencode-quota@6.3.0` | server, TUI | cota Claude (via `claude-agent`) e OpenAI por perfil, resets e tokens da sessão (seção 7.1) |

Nativos do OpenCode que substituíram plugins locais: `todowrite` e o painel **Todo** da sidebar
(`experimental.todo`, desde 2026-11-21) e o provider `claude-agent` (seção 7.5).

As subseções 3.1–3.4 abaixo são a fotografia histórica da v1. Arquivos removidos dali não
devem ser restaurados para “completar” o inventário.

### 3.1 Locais, em `plugin/` (todos carregados automaticamente)

Linhas conferidas com `wc -l` em 2026-10-04; `resumo-delta.ts` e `guarda-copia-resumo.ts` em
2026-10-07, e o `resumo-delta.ts` de novo em 2026-10-08.

| Arquivo | Linhas | Hooks | Declarado no `opencode.jsonc` |
|---|---|---|---|
| `llama-launcher.ts` | 528 | `chat.params` | não (auto) |
| `idioma-pt-br.ts` | 75 | `experimental.chat.system.transform`, `experimental.session.compacting` | sim |
| `resumo-com-conteudo.ts` | 79 | `experimental.session.compacting` | sim |
| `resumo-delta.ts` | 216 | `config`, `experimental.session.compacting`, `experimental.chat.messages.transform`, `event` (`message.updated`, `session.compacted`), `experimental.text.complete` | sim |
| `guarda-laco-tool.ts` | 454 | `event`, `tool.execute.before`, `tool.execute.after` | não (auto) |
| `guarda-recontexto.ts` | 526 | `chat.message`, `tool.execute.after`, `event` (`session.compacted`), `experimental.chat.system.transform`, `experimental.compaction.autocontinue`, `experimental.session.compacting` | sim |
| `guarda-ciclo.ts` | 296 | `tool.execute.before`, `tool.execute.after`, `chat.message`, `event` (`session.compacted`) | sim |
| `guarda-copia-resumo.ts` | 176 | `experimental.compaction.autocontinue` (fim da compactação) | sim |
| `lista-estagnada.ts` | 326 | `tool.execute.after`, `event` (`todo.updated`, `session.idle`, `message.updated`) | sim |
| `avisos-claude-auth.ts` | 327 | `event` | não (auto) |

### 3.2 De npm — fotografia histórica da v1

| Pacote | Versão pinada | Papel |
|---|---|---|
| `opencode-claude-auth` | 2.2.0 | credencial Anthropic e renovação de token |
| `@slkiser/opencode-quota` | 4.8.2 | consumo de cota de assinatura (servidor + TUI) |
| `opencode-openai-codex-auth` | 4.4.0 | credencial OpenAI/Codex (lançamento `oc-codex-work`, GPT-6.2 Sol `medium`) |

### 3.3 Fora dos dois diretórios padrão

| Caminho | Entra por | Papel |
|---|---|---|
| `./plugins/pr-da-branch` | `cli.json` | PR da branch atual na sidebar |
| `lib/aviso.ts` | `import` relativo | módulo de apoio, **não é plugin** |

#### `plugins/cbm-augment.ts` — gerado, e por isso especial

> **DESLIGADO EM 2026-10-01** e removido do repositório em 2026-11-21. Ele colava, no 1º resultado de
> ferramenta de toda sessão, a ordem de usar `check_index_coverage`, `search_graph`,
> `trace_path`, `get_code_snippet`, `query_graph` e `get_architecture`. Nenhum agente do
> opencode tem essas tools com esses nomes: o 27B só tem `cbm_list_projects` e
> `cbm_search_code`. Como o instalador o regrava (abaixo), o `conferir-config.sh` reprova o
> commit quando `plugins/cbm-augment.ts` reaparece. O texto abaixo descreve como ele era.

85 linhas, **inteiramente** dentro do bloco `// codebase-memory-mcp:start` … `:end`. Hook
`tool.execute.after` que faz `spawn` de `~/.local/bin/codebase-memory-mcp hook-augment` e injeta
contexto: consulta ao grafo depois de `grep`/`glob`, nota de cobertura de índice depois de
`read`, roteamento de tier na primeira ferramenta da sessão e reinjeção depois da compactação.
Nada depende dele — o OpenCode já alcança todas as tools do `cbm` por MCP; ele só acrescenta as
superfícies que outros clientes obtêm por configuração de hook.

**Quem escreve o arquivo é o instalador, não esta máquina.** `codebase-memory-mcp install` (e o
`update`, que o chama) detecta os clientes e regrava. Consequência medida: um commit anterior
subiu o deadline do `hook-augment` de 3.000 para 8.000 ms, e um commit anterior — regeneração pelo
0.11.0 — **desfez o ajuste**; hoje não há deadline nenhum no arquivo. Edição dentro do bloco não
sobrevive a update. Ver a seção 13, armadilha 15.

**E o instalador não para no plugin.** Ele também escreve os três agentes
`agents/codebase-memory{,-scout,-auditor}.md`, as cópias deles em
`skills/codebase-memory/agents/`, e — medido em 2026-09-27 — regrava o `opencode.jsonc`
re-serializado, apagando os 952 comentários do arquivo. Armadilhas 16 e 17 da seção 13.

### 3.4 O que está no disco e NÃO roda

- **Nenhum plugin.** Em 2026-11-21 saíram do repositório a pasta `plugin-desligado/` (8 arquivos:
  `cbm-augment`, `gramatica-resumo` + `resumo-compactacao.gbnf`, `guarda-leitura-sem-achado`,
  `guarda-sem-producao`, `normaliza-tool-input`, `resumo-com-achados`, `tamanho-resumo`) e
  `archive/plugins-v1/` (4 plugins v1), com o `lib/resumo-delta.ts` que só eles usavam. Para ler
  qualquer um: `git log --diff-filter=D --name-only -- plugin-desligado archive lib` acha o commit,
  e `git show <commit>^:<caminho>` mostra o arquivo.
- Todo `*.bak-*` é inerte, e a exclusão segue declarada no `tsconfig.json` de propósito: a
  fotografia de versão antiga é uma prática usada aqui, e o type-check não deve reprovar por
  causa dela.

> **O caso `tamanho-resumo.ts` é a razão de o bloco (4e) existir.** Ele foi reprovado e
> "desligado" em 2026-09-11 — a própria bateria dele mediu saída 2,4x maior —, apenas tirando a
> entrada da lista do `opencode.jsonc`. Continuou rodando em **toda compactação até 17/09**, sem
> ninguém saber, e contaminou a comparação bancada × produção da investigação da catraca. Só
> mover o arquivo desliga.

---

## 4. Instalação e ambiente de build

### 4.1 Plugin de npm

```bash
# consulte o pacote instalado e mantenha a versão explícita em opencode.jsonc
opencode plugin list
```

O cache v2 fica sob `~/.cache/opencode/npm/`. A configuração mantém
`@slkiser/opencode-quota@6.3.0` pinado; `bin/conferir-config.sh` reprova pacote sem versão
explícita.

### 4.2 Plugin local

Basta escrever uma definição em `plugin/` ou um pacote em `plugins/<nome>/`. O esqueleto
mínimo da v2 é:

```ts
import { Plugin } from "@opencode/plugin"

export default Plugin.define({
  id: "local.exemplo",
  async setup(ctx) {
    const handle = await ctx.tool.transform((editor) => {
      // registre ou transforme ferramentas aqui
    })
    return () => handle.dispose()
  },
})
```

Quem transpila é o Bun, no momento do `import()`. Não há passo de build.

### 4.3 `package.json` e `tsconfig.json`

```jsonc
// package.json: só tipos para o `tsc --noEmit`; o runtime v2 gerencia as dependências efetivas
{
  "dependencies": { "@opencode/plugin": "2.0.26" },
  "devDependencies": {
    "@opencode-ai/plugin": "1.18.34",   // só o tipo `PluginInput` de `lib/plugin-v2.ts`
    "@opencode/theme": "2.0.26", "@opentui/core": "0.5.17", "@opentui/solid": "0.5.17",
    "@types/node": "22.15.3", "solid-js": "1.9.12", "typescript": "5.9.2"
  }
}
```

```jsonc
// tsconfig.json — nada aqui emite
{
  "compilerOptions": {
    "target": "es2022",
    "module": "esnext",
    "moduleResolution": "bundler",
    "allowImportingTsExtensions": true,   // os plugins importam `../lib/aviso.ts` COM extensão
    "jsx": "preserve",
    "jsxImportSource": "@opentui/solid",
    "noEmit": true,
    "strict": true,
    "skipLibCheck": true,
    "types": ["node"]
  },
  "include": ["plugin/**/*.ts", "plugins/**/*.ts", "plugins/**/*.tsx", "tui-plugins/**/*.tsx", "lib/**/*.ts"],
  "exclude": ["node_modules", "**/*.bak-*"]
}
```

`moduleResolution: "bundler"` + `allowImportingTsExtensions` reproduzem a forma como o Bun
resolve o import na hora da carga. Verificar com:

```bash
cd ~/.config/opencode && bunx tsc --noEmit
```

> **Os tipos acompanham o runtime v2.** A prova de compatibilidade é conjunta: `bunx tsc
> --noEmit`, `opencode api plugin.list` e uma execução real da ferramenta/RPC. Type-check
> isolado não prova que o carregador ativou as superfícies declaradas.

---

## 5. A única superfície de aviso permitida (`lib/aviso.ts`)

**Nenhum plugin pode usar `console.*`.** Isto está medido (2026-08-28) e é a regra mais dura da
camada de plugins, porque a violação suja o TUI de forma permanente:

1. O Bun **colore `console.error` de vermelho** sempre que ANSI está ligado. Até
   `modelo pronto em :8009` saía em vermelho, como se fosse erro.
2. Desde a 1.18 o TUI é o OpenTUI — TypeScript, **no mesmo processo Bun** do servidor e dos
   plugins — e desenha por diff contra um *shadow buffer*. Um write cru no fd 2 não passa por
   esse buffer: cai onde o cursor estiver (na prática, dentro da caixa do prompt) e o renderer
   segue achando que aquelas células têm o conteúdo antigo, então nunca as repinta. Reproduzido
   em tmux 110x30: a linha continuava lá depois de 35 s parado e depois de digitar no prompt.
   Só um resize limpava.

Trocar para `console.log` **não resolve**: tira a cor e mantém o entulho, porque a causa é o
write cru, não o nível. Daí as duas saídas do módulo:

```ts
import { criarLog, criarToast } from "../lib/aviso.ts"

const log = criarLog("nome-do-plugin")       // ~/.local/share/opencode-plugins/<nome>.log
const toast = criarToast(client)             // tui.toast.show
toast("mensagem", "success", 4_000)          // variantes: info | success | warning | error
```

Variante fora de `info | success | warning | error` é recusada no schema e o aviso some sem
deixar rastro.

**A dose é regra, não gosto:** tudo vai para o log; para o toast vai só o que o operador
precisa ver *enquanto acontece* — mudança de estado que o deixa esperando, ou falha. Os plugins
desenham todos na mesma superfície, então a dose de um consome a atenção dos outros.

Logs em `~/.local/share/opencode-plugins/`:

```
claude-auth.log          guarda-laco.log           lista-estagnada.log
compactacao.log          guarda-leitura.log        veredito-compactacao.log
guarda-ciclo.log         guarda-recontexto.log     versao-plugins.log
guarda-copia-resumo.log  guarda-sem-producao.log   renova-credencial.log
libera-ram.log           sonda-toast.log           versao-claude-auth.log
```

`guarda-leitura.log` e `guarda-sem-producao.log` são de plugins desligados e não crescem mais.
`sonda-toast.log` e `versao-claude-auth.log` são de 2026-09-03 e nada no repositório escreve
neles hoje.

---

## 6. Os plugins locais, um a um

### 6.1 `llama-launcher.ts` — sobe o servidor sob demanda

O provider `llamacpp` aponta para `http://localhost:8009/v1`, mas nada escuta nessa porta
enquanto o endpoint `ud4xl` estiver parado. Antes deste plugin era manual:
`curl -X POST localhost:8011/start/ud4xl` antes de abrir a sessão.

```ts
const PROVIDER = "llamacpp"
const MODELO = "qwen3.8-27b"
const AGENTE = "dotnet"
const AGENTES_DO_MODELO = new Set([AGENTE, "python", "typescript"])
const UNIDADE = "llama-launcher.service"
const LAUNCHER = "http://127.0.0.1:8011"
const SERVIDOR = "http://127.0.0.1:8009"

const PROVIDER_COMP = "compactor"
const MODELO_COMP = "qwen35-9b-q4km"
const SERVIDOR_COMP = "http://127.0.0.1:8010"

const ESPERA_CARGA_MS   = 300_000   // 5 min para o 27B carregar
const ESPERA_LAUNCHER_MS = 20_000
const INTERVALO_MS       = 2_000
```

O hook é `chat.params`, e a **ordem dos dois ramos importa**:

```ts
"chat.params": async (input) => {
  // O ramo do compactor vem ANTES da guarda do 27B: são providers diferentes, e o
  // `return` de baixo descartaria a compactação sem subir servidor nenhum.
  if (input.model.providerID === PROVIDER_COMP && input.model.id === MODELO_COMP) {
    compEmCurso ??= garantirCompactor(input.agent === "compaction").finally(() => { compEmCurso = undefined })
    await compEmCurso
    return
  }
  if (input.model.providerID !== PROVIDER || input.model.id !== MODELO) return
  ...
}
```

`emCurso ??=` deduplica: vários turnos concorrentes esperam a **mesma** promessa de subida, em
vez de dispararem N `systemctl start`. O plugin também avisa quando o agente escolhido não é um
dos `AGENTES_DO_MODELO`, mas **não bloqueia** — escolher `llamacpp/qwen3.8-27b` no `/model` de
dentro do `build` é legítimo.

O plugin não escolhe as threads do 9B. Essa decisão acontece em `compactor_threads()` no
`llama-launcher.sh`: `/slots` ocupado produz `-t 4 --threads-batch 4`; ocioso produz
`-t 10 --threads-batch 20`; sonda indisponível falha para `4/4`. Com o `prioridade-27b.service`
ativo (desde 2026-11-23), o ocupado também produz `10/20`, porque o vigia pausa o 9B enquanto o
27B calcula. Ela é tomada na subida e,
desde 2026-10-07, **de novo a cada compactação**: com `agent: "compaction"`, o
`garantirCompactor` chama `POST /reavaliar/compactor` mesmo com a `:8010` de pé, e o launcher
reinicia a instância só para **subir** de perfil e só com ela ociosa. O motivo foi uma instância
nascida `4/4` por um título de sessão, que deixou duas compactações a 2,2 e 1,6 tok/s com o 27B
parado (guia do llama.cpp, 5.1). Launcher sem a rota (404) cai no `/start/compactor`. O teste
em `tests/llama-launcher.test.sh` prende a escolha, a precedência de `COMPACTOR_THREADS` e os
casos da reavaliação; o do lado do plugin está em `tests/guardas.test.ts`.

**Quando o launcher responde mas a `:8010` não sobe**, o `garantirCompactor` espera 120 s pelo
`/health` da `:8010` e deixa a requisição seguir. Ela falha no provider com
`Cannot connect to API: Unable to connect. Is the computer able to access the url?`. É o erro
legível que o comentário do plugin promete, e ele aponta para o launcher, não para o plugin. Em
2026-10-08 esse erro se repetiu de ~2 em ~2 min de 11:11 a 11:50, e a causa era o driver NVIDIA
trocado sem reboot. O `nvidia-smi` devolvia texto de erro, o `compactor_args` abortava, e o
launcher respondia `"status":"started"` sem ter subido nada (armadilha 11 do guia do llama.cpp).
O plugin não tem como distinguir esse caso, e a prova fica no `llama-server-compactor.log`.

**A promessa do erro legível tem uma exceção, e nela o turno TRAVA (2026-10-24).** O
`Cannot connect to API` depende de a `:8010` **recusar** a conexão. Um `llama-server` cujo
teardown travou não recusa: ele fecha o socket de LISTEN como primeiro ato da saída e deixa
aberto o socket já aceito do cliente. Como o `fetch` do provider não tem timeout de requisição,
o turno fica **preso** — sem erro e sem resposta, 11 min no caso medido, até o operador
intervir. O conserto é do lado do launcher (`stop_model` escala para `SIGKILL` quando o LISTEN
já caiu, e `reconciliar_pidfile` deixa de tratar PID vivo sem LISTEN como servidor saudável),
exatamente para que o estado volte a ser o `connection refused` que este parágrafo supõe. O
incidente completo está na seção 6 e na armadilha 15 do
[guia do llama.cpp](guia-opencode-llamacpp-ollama-local.md).

**"Subiu mas não ficou pronto" também pode enganar (2026-12-22).** O plugin trata o HTTP 200 do
`/start/ud4xl` como servidor a caminho e espera 300 s pelo `/health` da `:8009`. `already_running`
também é 200, e naquele dia era falso: o pidfile vinha de antes do reboot e o PID pertencia a outro
programa. O `plugin.log` mostra a diferença: `start/ud4xl (tentativa 1) → {"status":"already_running"…}`
logo depois de `servidor :8009 fora do ar`. O conserto está no `is_running` do launcher (seção 6.1 e
armadilha 16 do [guia do llama.cpp](guia-opencode-llamacpp-ollama-local.md)).

### 6.2 `idioma-pt-br.ts` — português nos dois pontos que o `AGENTS.md` não segura

> **Estado atual (2026-11-26): reposto na v2, com um hook só.** O plugin v1 ficou fora de carga de
> 2026-10-13 (migração para o OpenCode 2) a 2026-11-26, e o arquivo saiu do repositório em
> 2026-11-21. Nesse intervalo o `llama-launcher.sh` seguia dizendo que o idioma era defendido por
> ele. A versão v2 (`plugin/idioma-pt-br.ts`, via `lib/plugin-v2.ts`) só faz
> `output.system.push(REGRA_IDIOMA)` no `experimental.chat.system.transform`, que a ponte liga ao
> hook `context` da sessão. A regra cobre a resposta final **e** o texto curto entre chamadas de
> ferramenta, porque foi ali que a deriva apareceu: 25 de 258 textos do 27B em 23–26/11, todos com
> `finish=tool-calls`, nenhum em resposta final. Ela também diz que histórico, resumo ou aviso do
> sistema em inglês é deriva. Os avisos "The Code Mode tool catalog has changed" (396 em 72
> sessões, ~2,6k caracteres cada) são o caso mais comum.
>
> As outras duas peças do v1 não voltaram. A cópia no início do system existia contra o
> truncamento do Ollama, que foi aposentado. O hook `experimental.session.compacting` seria
> apagado pela poda do sistema da compactação local (10.1.1), então o pedido de idioma do resumo
> local agora fica no próprio `llama-launcher.ts` (`INSTRUCAO_IDIOMA_LOCAL`). A compactação dedicada
> de sessão paga já pede português no `promptDeCompactacao`. Regressão em
> `tests/pr-da-branch.test.ts`. O plugin entra na lista de carga intencional de
> `bin/plugins-fora-da-lista.py`.
>
> **Idioma e desempenho, medido com o tokenizer do 27B (`/tokenize`):** a mesma quantidade de
> caracteres de prosa custa 0,284 token/caractere em português contra 0,243 em inglês (+17%). Na
> prática, a narração que derivou para o inglês saiu **mais longa** (mediana de 132 tokens contra
> 54 em português), então deixar o modelo narrar em inglês não economiza nada mensurável. Quem
> controla o tempo é o tamanho da narração, não o idioma.
>
> O texto abaixo é a fotografia do v1.

Criado em 2026-08-06, depois de rastrear uma sessão que começou em português e virou 100%
inglês na **terceira compactação**, sem nunca mais voltar.

Por que plugin e não configuração — as duas alternativas óbvias falham:

1. `SYSTEM` de Modelfile é **inerte**: o OpenCode sempre manda system próprio.
2. `agent.prompt` **substitui** o prompt do provider, não soma. No binário:
   `[...agent.prompt ? [agent.prompt] : go.provider(model), ...system, ...]`. Pôr uma regra
   curta ali apagaria as instruções de uso de ferramenta inteiras.

Os hooks do plugin **acrescentam** ao array `system`, e é isso que torna a operação segura.

**Duas cópias da regra, de propósito** (2026-08-08): a do fim manda no caso normal, por
recência; a do início existe para sobreviver ao truncamento do Ollama, medido nesta máquina:

```
msg="truncating input prompt" limit=16386 prompt=42413 keep=4 new=16386
```

Ao atingir `num_ctx`, o Ollama mantém `num_keep` tokens do início e a cauda, e descarta o
miolo. Com o default `keep=4`, o system prompt inteiro morre — inclusive a regra de idioma.

### 6.3 `resumo-com-conteudo.ts` — exigência de conteúdo no resumo

> **Histórico.** Plugin v1, fora de carga desde a migração para o OpenCode 2 (2026-10-13); o arquivo saiu do repositório em 2026-11-21.

Hook `experimental.session.compacting`. Acrescenta ~120 tokens ao prompt de compactação
(contra um prefill medido de 22.072 — é ruído) pedindo que a seção *Relevant Files* registre
**símbolos, assinaturas, números de linha e valores de configuração efetivamente lidos**, não
apenas o caminho do arquivo.

**A armadilha desta API, e ela é séria:**

```
to = Ve.prompt ?? [Aa({previousSummary: D, context:[ze]}), ...Ve.context]
```

Definir `output.prompt` **substitui o template inteiro** e, com ele, o `previousSummary`. O
próprio template avisa: *"The `<prior-summary>` is discarded after this: anything you do not
carry into the new summary is lost."* Um plugin que sobrescreve `prompt` faria cada compactação
esquecer tudo antes da janela atual — pior que o problema que se quer resolver.
`output.context` entra **depois** do template e preserva o resumo anterior e as regras de merge.

```ts
"experimental.session.compacting": async (_input, output) => {
  output.context.push(EXIGENCIA)   // NUNCA output.prompt
}
```

**A exceção é o `resumo-delta.ts` (2026-10-07, seção 6.12)**, que define `output.prompt` nas
sessões do compactor. A objeção acima não vale para ele, porque ele lê o resumo anterior e o põe
no pedido. Duas consequências valem para quem mexer aqui. Com `prompt` definido, o binário ignora
`output.context`, então o texto deste plugin só chega ao 9B porque o `resumo-delta.ts` roda
depois e o copia para o pedido (armadilha 23). E o histórico da conversa passa a vir **depois**
das instruções, não antes.

**A exigência é escrita em português, e isso é requisito, não estilo** (2026-10-01). Este plugin
carrega depois do `idioma-pt-br.ts`, então o texto dele é o **último** do prompt de compactação.
Em inglês e citando *Relevant Files*, ele vencia a instrução de idioma por recência: 17 de 107
resumos do 9B saíram com `## Objective` desde 23/09, quase sempre o primeiro da sessão, e a
sessão herda o idioma do resumo. Replay do request real, n=4 por braço: em inglês 4/4 resumos em
inglês, traduzida 4/4 em português, seção de arquivos do mesmo tamanho
(`../replay-idioma-compactor-20261001.*`). A classe 6 do `checar-compactacao.py` acusa a volta.

### 6.4 `guarda-laco-tool.ts` — chamada idêntica com saída idêntica

Origem (2026-08-27, agente `dotnet`, `llamacpp/qwen3.8-27b`): o modelo emitiu **45 vezes
seguidas** o mesmo `bash` — um `grep` auto-contraditório cuja saída era sempre `"---\n"` com
exit 1 —, a ~27 s por iteração. Nada no sistema contava: o `step-finish` fecha com
`reason: "tool-calls"` e o OpenCode reentra no laço para sempre. Quem parou foi o operador, com
dois Esc, 20 minutos depois.

```ts
const AVISA = 2          // acrescenta aviso ao RESULTADO da ferramenta
const TRAVA = 4          // recusa a execução da PRÓXIMA
const MAX_JANELA = 16
const VETOS_ATE_PARAR = 3
```

O critério é **"chamada idêntica E saída idêntica"**, nunca só a chamada. Repetir comando é
legítimo o tempo todo — `dotnet build` depois de cada edição é o caso óbvio —, e nesses casos a
saída muda. Chamada idêntica com saída idêntica é a única forma que não carrega informação
nenhuma.

O `doom_loop` nativo do OpenCode **não cobre isto**: o escopo dele são os últimos 3 parts da
mesma mensagem, com o mesmo nome de ferramenta, e ele não disparou nas 45 repetições.

**O mesmo plugin cuida da saída truncada** (2026-09-22): acima de `tool_output.max_bytes`
(6.000 nesta máquina) o OpenCode entrega só a cauda. O guarda grava a saída completa em
`~/.local/share/opencode/tool-output/<id>` e acrescenta ao resultado a instrução de ler o
arquivo com `read` em faixas ou filtrar com `grep`, em vez de repetir o comando — repetir
devolve o mesmo corte.

### 6.5 `guarda-leitura-sem-achado.ts` — escreva o achado antes de abrir o próximo arquivo

> **DESLIGADO EM 2026-09-30** e removido do repositório em 2026-11-21. A
> recusa não podia ser cumprida na 1ª tentativa: no `@ai-sdk/openai-compatible` do opencode
> 1.18.34, o `tool-call` sai no meio do stream e o `text-end`, que quita a leitura, só no fim.
> Num passo "achado + read", a guarda recusava mesmo com o achado escrito, o 27B reescrevia o
> texto idêntico, e o histórico passava a ensinar a cópia literal. Medição em
> `../laco-27b-causa-20260929.md`, seção "Causa do laço de cópia". O texto abaixo descreve como ele era.

O plugin mais recente (2026-09-25) e o mais diretamente ligado ao ciclo 27B/9B.

A compactação corta **todo resultado de ferramenta em 2.000 chars** (medido na 1.18.32 e
inalterado na 1.18.33, a versão de 2026-09-30) e passa o texto
do assistente **inteiro**. Leitura sem linha de achado chega ao compactador como cabeçalho, o
resumo sai "(status desconhecido)", o ciclo seguinte relê, e o 9B acaba devolvendo o resumo
anterior. A regra "Depois de ler, ESCREVA o achado" entrou no `AGENTS.md` no mesmo dia e **não
segurou**: na retomada de uma sessão medida, o 27B abriu 6 documentos num passo só, 0 de 4
passos pós-leitura tiveram texto, e o pedido estourou a janela
(`70948 tokens exceeds the available context size (65536 tokens)`).

```ts
const MODELOS = new Set(["qwen3.8-27b"])
const MIN_TEXTO = 40           // chars de texto do assistente que "quitam" a leitura
const PEQUENA = 2_000          // leitura até este tamanho cabe no corte da compactação
const VETOS_ATE_LIBERAR = 3    // depois disto a próxima passa, para não virar laço
const LEITURA_BASH = /^\s*(sed\s+-n|cat|head|tail|awk|nl)\s/
const ESCRITA_BASH = /<<|(?:^|[^0-9])>/
```

Um `read` é recusado quando o `read` anterior da sessão ainda está **pendente**: começou, não
foi pequeno, e nenhum texto de 40+ chars foi concluído depois dele. Isso pega os dois formatos
medidos — leitura em paralelo (o `before` da segunda chega antes do `after` da primeira, então
o tamanho é desconhecido e conta como grande) e leitura em sequência sem texto no meio.

### 6.6 `guarda-recontexto.ts` — compactou N vezes sem produzir progresso

```ts
const AVISA = 2
const INSISTE = 3
const REDIRECIONA = 5                 // compactações sem progresso que bastam sozinhas
const REDIRECIONA_COM_REPETICAO = 3   // ... ou este número, se a sessão também estiver relendo
const REPETICAO = 0.3           // fração de chamadas de leitura com tool+input repetidos
const LEITURA = new Set(["read", "bash", "shell", "grep", "glob"])
const ESCRITA = new Set(["write", "edit", "patch"])
const SO_CONTINUE = /^\s*(continu[ea]r?|prossiga|siga|segue|go on|keep going)\s*[.!]*\s*$/i
```

O eixo aqui é a **compactação**, não a chamada. O `guarda-laco-tool.ts` não pega este caso, e
ele mesmo diz por quê: naquele guarda as chamadas têm de ser idênticas, e aqui o modelo relê o
mesmo arquivo com offsets diferentes, ou alterna entre cinco arquivos — cada saída carrega
informação de verdade. O que se repete é o **ciclo**.

Zero progresso depois de duas compactações é a assinatura do laço de recontextualização: a
sessão compacta antes de entregar, o resumo volta sem o ciclo, e o modelo relê o que perdeu.
O `guarda-recontexto.log` registra 26 sessões distintas nesse padrão.

“Progresso” tem dois sinais objetivos no `tool.execute.after`:

- uma chamada concluída de `write`, `edit` ou `patch`;
- aumento do número de itens `completed` entre duas chamadas de `todowrite`.

A primeira lista observada estabelece a linha de base. Reenviar a mesma lista, reordená-la ou
trocar texto sem concluir outro item não conta. Isso preserva o diagnóstico de sessões paradas e
remove o falso positivo de tarefas de análise ou revisão que avançam legitimamente sem editar
arquivo.

Este plugin **não recusa ferramenta**: a compactação é interna ao runtime e não passa por
`tool.execute.before`. O que ele pode desligar é o **auto-continue**
(`experimental.compaction.autocontinue`, com `output.enabled = false`), e é nisso que está o
segundo degrau:

1. **Redireciona** (desde 2026-09-26). Na 1ª detecção, o auto-continue segue, mas com o texto
   `REDIRECIONAMENTO` no system prompt de cada turno até o próximo progresso. Esse texto manda
   parar de ler e escrever o que já foi apurado, marcando o resto como pendente.
2. **Corta o auto-continue** (reposto em 2026-10-10). Se o ciclo seguinte fechar **também** sem
   progresso, a ordem de escrever já estava no prompt e não funcionou: `output.enabled = false`,
   e a sessão para de se auto-alimentar. Resumo byte a byte idêntico é diagnosticado pelo
   `guarda-copia-resumo.ts`, esse sim sem interromper a continuação.

**Por que o degrau terminal voltou, e por que um ciclo depois.** Entre 05/10 e 10/10 o guarda só
redirecionava. Resultado medido na `ses_ede682211ffe…` (agente `dotnet`,
`llamacpp/qwen3.8-27b`): redirecionada na 6ª compactação às 05:53Z, seguiu até a 17ª às 11:18Z —
11 compactações e ~5h30 de GPU depois do único empurrão, 745 leituras, 60 repetidas, **zero
escrita**, e o laço só terminou por cancelamento manual às 12:33Z. O resumo não era o culpado: o
`guarda-copia-resumo` mediu herança de 37% a 79% em todos os ciclos, sempre resumo novo.
Nas duas sessões que receberam o redirecionamento desde 05/10 (commit anterior: 5 → 8 compactações;
esta: 6 → 17), **nenhuma** voltou a escrever por conta própria — recuperação 0/2. A folga de um
ciclo (e não mais) vem da simulação de 25/09 sobre as 557 sessões do `opencode.db`: os cortes
prematuros ficam em 4 com `PARAR` 5, 6 ou 7, e o que cai é só a cobertura (28 → 22 → 18).
Esperar mais não compra segurança; e esperar um ciclo preserva o empurrão que motivou a política
de 05/10, em que uma sessão parada só precisava de direção.

**O corte não encerra a sessão.** Ele pula a mensagem sintética de continuação; o histórico e o
resumo ficam no disco. Mensagem do operador com direção zera a sequência. Um `Continue` puro
(`SO_CONTINUE`) não zera **enquanto o piloto automático está ligado**, porque não traz contexto
novo — mas **depois do corte ele rearma** (campo `cortada`), já que ali quem digitou foi gente, e
negar o rearme cortaria a sessão retomada na primeira compactação seguinte, com a sequência
inteira anterior à chegada do operador. O conserto de uma tarefa que realmente não cabe na
janela continua sendo **fatiar o pedido**.

**`shell` na `LEITURA` (2026-10-28).** O `shell` é o mesmo `bash` da v1, renomeado na migração
de 2026-10-12; não se trata de ferramenta nova. Sem ele, a taxa de repetição do v2 contava só
`read`, `grep` e `glob`, e não seguia a medição de 2026-09-25, que incluía o `bash`. No replay
sobre as sessões v2 com duas ou mais compactações, incluir o `shell` muda pouco: de 14 para 13
redirecionadas e de 11 para 10 cortes.

**Lacunas conhecidas, não corrigidas.** (1) Toda chamada de `write`, `edit` ou `patch` conta como
progresso, mesmo quando termina em erro: a ponte v2 chama o `tool.execute.after` com `output`
indefinido, e este plugin não confere esse valor. (2) `apply_patch`, que é como o GPT escreve, não
está em `ESCRITA`. (3) Editar a cada ciclo sem mudar o resultado zera a contagem, e é esse o eixo
do `guarda-erro-persistente.ts` (seção 6.13).

### 6.7 `guarda-sem-producao.ts` — leu muito, não escreveu nada

> **DESLIGADO EM 2026-10-01** e removido do repositório em 2026-11-21. Só avisava, e o incidente de
> origem era falso positivo no eixo dele (o próprio cabeçalho registra). Foram 23 avisos no
> total, o último em 26/09, e o eixo dele é coberto pelo `guarda-ciclo.ts` e pelo
> `guarda-recontexto.ts`. O texto abaixo descreve como ele era.

```ts
const LIMIAR = 150
const FATOR = 2
const ESCRITA = new Set(["edit", "write", "patch"])
const LEITURA = new Set(["read", "grep", "glob", "list", "bash", "webfetch"])
```

Origem (2026-09-04, agente `typescript`): 2h de relógio, 244 passos, 499 chamadas de
ferramenta, nenhuma resposta produzida — com o `guarda-laco-tool.ts` **ligado e funcionando**
(15 avisos e 5 travas na mesma sessão).

O cabeçalho do arquivo traz uma autocorreção que vale ler antes de calibrar o limiar: a
primeira versão justificava o plugin com "zero `edit`/`write`", e estava errada — o enunciado
daquela sessão era uma **pergunta de verificação**, e não escrever era o comportamento correto.
O laço era real, mas quem o prova é o resto (244 passos, releituras, cinco recusas do outro
guarda, nenhuma resposta final). Ele nunca trava, e a mensagem manda ignorar quando o pedido
era pergunta.

### 6.8 `guarda-copia-resumo.ts` — o 9B devolvendo o resumo anterior

> **Histórico.** Plugin v1, fora de carga desde a migração para o OpenCode 2 (2026-10-13); o arquivo saiu do repositório em 2026-11-21.

```ts
const CATRACA = 0.9   // herança que já merece aviso, antes de saturar
```

Mede a fração de linhas do resumo novo que já estavam no anterior (linhas normalizadas por
`trim`, vazias descartadas). 0,9 não é cópia literal, mas diz que o modelo está a um ciclo de
copiar. Fonte do dado: `client.session.messages`, filtrado por `info.summary === true`.

É **aviso, não correção**: o plugin nunca escreve em `output.enabled`. Herança de 100% por linhas
pode ser reordenação ou espaçamento; `novo === anterior` distingue a cópia literal. A chave de
deduplicação inclui a categoria (`catraca` ou `copia`), para o aviso de herança não suprimir o
erro posterior sobre o mesmo digest. Nenhum caso interrompe o auto-continue.

Quem pode mudar o resultado é o pedido de compactação, e mexer nele sem a bateria de medição
(`bin/bench-compactacao/bateria-prior-summary.py`, que mede as três posições possíveis do
`<prior-summary>` no prompt) seria palpite. Desde 2026-09-20 o `checar-compactacao.py` recalcula
a mesma métrica pelo banco: este plugin é a superfície em **tempo real**, o checador é o registro
autoritativo e não depende de o evento ter sido emitido.

**Resumo mesclado pelo `resumo-delta.ts` (2026-10-07, seção 6.12).** O texto gravado é o delta do
9B mais o que ele não escreveu (as seções omitidas e os itens guardados das que acumulam),
copiados do anterior, e a herança dele é alta por construção. Para esses o plugin mede a herança
do **delta** (`herancaDelta`, sem as linhas de título e com a unidade junto da linha, para que
mover um item de *Em andamento* para *Concluído* conte como novo) e marca `delta` na linha do
log. O limiar muda junto: as seções que o 9B ainda reescreve inteiras (`Objetivo`,
`Em andamento`, `Próximo Passo`) passam de 90% legitimamente quando mudam pouco; no delta só
avisa a herança de 100%, o delta que não trouxe nenhuma linha nova. A cópia literal segue
valendo no texto gravado, porque delta sem mudança devolve o anterior byte a byte.

**`CÓPIA 100%` pode ser um resumo órfão no histórico (2026-10-08).** O erro das 15:42Z na
`ses_ee46e2a0…` ("a compactação devolveu o resumo ANTERIOR inteiro, byte a byte (10872 chars)")
não era o 9B ignorando a conversa: o resumo anterior tinha sido gravado com o pai errado, e o
binário o mandou inteiro **dentro do histórico**, como mensagem comum. O 9B copiou o que viu.
Diante desse erro, confira primeiro se houve antes uma compactação com `error` — a seção 6.12 e a
armadilha 25 dizem como.

### 6.9 `lista-estagnada.ts` — o painel de tarefas parado

> **Port para a v2 — 2026-10-20.** A migração de 2026-10-13 tinha arquivado o plugin em
> `archive/plugins-v1/`; ele voltou para `plugin/`. Na v2 todo `todowrite` roda aninhado num
> `execute` do Code Mode (554 chamadas aninhadas e nenhuma em primeiro nível até 2026-10-20), e o resultado de uma chamada
> interna volta para o script, não para o modelo. Por isso as chamadas entre `execute.before` e
> `execute.after` só contam, e o lembrete é anexado ao resultado do `execute`; sem Code Mode o
> comportamento da v1 continua. A cobrança em `session.idle` (desligada desde 2026-10-01) e o
> hook `event` saíram, porque dependiam de `todo.updated`, que a v2 não tem. A lista vem do
> `args` do `todowrite`. `TETO`, `INJECOES_COMPLETAS` e o texto injetado não mudaram.
>
> **Medição.** `medir-lista-aberta.py [desde] [até]` conta as sessões cujo último `todowrite`
> deixou item `pending`/`in_progress`. Linha de base sem a guarda (`2026-10-14 2026-10-20`):
> **21/44 (48%)**. Na v1, com a guarda só por injeção (`2026-09-22 2026-10-12`): **66/165
> (40%)**, com 926 de 1.926 injeções seguidas de reescrita. Meça a partir de 2026-10-21.

Medido: uma sessão com `--agent typescript` no `llamacpp/qwen3.8-27b` chamou `todowrite`
**uma vez** e nunca mais — o painel do operador ficou em branco a sessão inteira.

```ts
const INJECOES_COMPLETAS = 3   // depois disto o lembrete vira versão curta
const LIMITE_ITENS = 12
const LIMITE_TEXTO = 120
const TETO = 7                 // ferramentas sem reescrita antes de avisar
const MAX_COBRANCAS_IDLE = 0   // cobranças no fim do turno; DESLIGADO em 2026-10-01 (era 1)
```

O plugin acompanha por `tool.execute.after`, guarda o estado **em memória por sessão** (não vai
para disco: o estado só interessa enquanto a sessão vive) e injeta no resultado da ferramenta a
lista inteira renderizada, **nomeando o item corrente**:

```
  - [completed] ...
  - [in_progress] Ler cada plugin ativo
```

Nomear o item em curso entrou em 2026-09-22: sem ele o texto pedia "reescreva a lista" e
deixava o modelo decidir o que mudou; com ele, o pedido vira pergunta fechada ("este
terminou?"). A injeção decresce para não virar ruído — numa sequência de 165 ferramentas são 11
avisos, ~540 tokens no total, contra 20–30 min de painel desatualizado.

Reverter para o comportamento antigo: `const INJECOES_COMPLETAS = Infinity`.

**O último item, o que fica aberto quando o turno acaba — 2026-09-27.** A injeção descrita acima
só existe dentro de uma chamada de ferramenta: ela precisa de um `output.output` onde pendurar o
lembrete, e do `TETO` de 7 chamadas de silêncio. Quando o modelo termina o trabalho e devolve o
turno, nenhuma das duas condições acontece, e o item corrente fica `in_progress` no painel para
sempre. Medido numa sessão de um repo de trabalho: o item "Rodar
`scripts/parar-dev.sh`" ficou aberto depois de o script ter rodado e os processos terem
morrido, com **2** ferramentas de silêncio — o gatilho de 7 nunca teve chance.

O gancho para esse caso é o evento **`session.idle`**
(`@opencode-ai/sdk/dist/gen/types.gen.d.ts:413`), emitido quando a sessão para de trabalhar. Com
item `pending`/`in_progress`, o plugin manda **um** `client.session.prompt` pedindo o reenvio da
lista inteira com os status reais, sem refazer trabalho e com resposta em uma linha. O estado
passou a vir também de **`todo.updated`** (`types.gen.d.ts:449`), que traz os `todos` já
aplicados pelo servidor — fonte melhor que o `args` do `todowrite`, e a única que pega mudança
de lista vinda de fora da ferramenta.

O custo é declarado, porque aqui não é injeção de texto: cada cobrança é **um turno de modelo**,
~20 s no posto local. Daí o teto de 1 por estagnação, zerado só quando a lista é reescrita — se
o modelo responder sem chamar `todowrite`, o `session.idle` dispara de novo, encontra a cobrança
gasta e fica calado.

> **A cobrança está DESLIGADA desde 2026-10-01** (`MAX_COBRANCAS_IDLE = 0`), a pedido do
> operador: era o único ponto em que um plugin desta máquina religava a sessão sozinho, e já
> tinha produzido um laço (abaixo). A injeção da lista nos resultados de ferramenta continua.
> Religar é voltar a constante a 1; o teste que prendia o rearme está no histórico do git.

**O anti-laço da cobrança tinha dois furos (corrigidos em 2026-09-30).** Na
`ses_f0b499208…`, o `guarda-laco-tool` abortou a sessão no 3º veto, e 0,5 s depois esta cobrança
religou o modelo. Ele reenviou a mesma lista, o reenvio zerou o contador, e o ciclo abort →
cobrança → lista idêntica se repetiu a cada ~3 min. Hoje:

- turno abortado (Esc do operador ou guarda) **gasta** a cobrança, pelo `message.updated` com
  `MessageAbortedError`;
- só lista que **muda** (status ou texto) rearma a cobrança. Reenvio idêntico não é progresso.

O teste `plugin que chama session.prompt trata MessageAbortedError` (`tests/guardas.test.ts`)
reprova qualquer plugin de `plugin/` ou `plugins/` que religue a sessão sem tratar o abort.

### 6.10 — omitida

Seção omitida na versão pública deste repositório (plugins de autenticação por assinatura).

### 6.11 `guarda-ciclo.ts` — leitura concentrada em poucos alvos (2026-09-29) ou volta repetida (2026-10-08)

```ts
const JANELA = 8              // quantas leituras recentes entram na conta
const ALVOS_DO_CICLO = 3      // quantos alvos formam o núcleo de um ciclo
const CONCENTRACAO = 6        // quantas das `JANELA` chamadas o núcleo tem de cobrir
const MIN_REPETICOES = 3      // algum alvo tem de aparecer este tanto de vezes
const JANELA_MS = 15 * 60_000 // tudo tem de caber neste intervalo
const PERIODO_MIN = 2         // a volta repetida mais curta que o segundo critério olha
const PERIODO_MAX = 8         // e a mais longa (o replay achou até 6)
const MAX_SESSOES = 32
const LEITURA = new Set(["read", "grep", "glob", "list", "bash", "shell", "webfetch"])
const ESCRITA = new Set(["write", "edit", "patch", "apply_patch"])
```

> **De 2026-10-12 a 2026-10-28 este guarda não viu o `shell`.** A v2 renomeou `bash` para
> `shell`, e o 27B faz a maior parte das leituras por ele. Com o replay da volta e da concentração
> adaptado às tabelas do v2 (`session_message`): sem `shell`, 4.624 leituras observadas e **0**
> travas; com `shell`, 18.585 leituras e 5 travas em 4 sessões do 27B. Uma delas é a
> `ses_e90d35146ffe…`, a do PR já mergeado, que motivou o conserto da volta mista de 2026-10-24.
> O teste daquele conserto usava `bash` e por isso passava. O `docs/replay-volta-repetida-20261008.py`
> lê só as tabelas `message`/`part` da v1 e não enxerga sessões v2.

Origem: uma sessão com três voltas idênticas em quinze minutos, cada volta terminando em "Falta
ver X antes de escrever" com os três X apontando circularmente um para o outro. Quarenta
chamadas de ferramenta, zero `write`, zero `edit`; morta pelo operador.

**O vão entre os três guardas anteriores, que é a razão deste quarto existir:**

| Guarda | Eixo | Limiar | O que a sessão tinha |
|---|---|---|---|
| `guarda-laco-tool.ts` | mesma chave, mesma saída | `TRAVA = 4` | 3 chaves alternadas, cada uma repetindo devagar — chegou a 3× e não travou |
| `guarda-recontexto.ts` | compactações sem progresso | `AVISA = 2` | **uma** compactação; nem avisou |
| `guarda-sem-producao.ts` | volume de leitura | `LIMIAR = 150` | 40 leituras |

Curto demais para o eixo de compactação, diluído demais para o de repetição idêntica, pequeno
demais para o de volume. O sinal que sobrava — e que nenhum dos três olha — é a **baixa
diversidade**: oito leituras seguidas tocando três alvos. Pior: a compactação zerou 16
registros do `guarda-laco-tool` (de propósito, e o motivo dele está certo) numa sessão que
compactava a cada poucos minutos por estar com `tok_in` 64.403 contra limite 61.440.

**O critério é de CONCENTRAÇÃO, não de diversidade absoluta**, e a diferença foi medida. A
primeira versão exigia "no máximo 3 alvos distintos na janela" e **não** pegava o laço que a
motivou: o modelo tinha intercalado uma leitura de outro arquivo no meio das voltas
(`A,B,C,A,B,D,C,C,A,B,C,A,B,C`), e esse único passo de ruído levava a diversidade a 4,
desarmando o guarda por oito passos. Laço real quase nunca é limpo. Contar **quanto do tráfego
se concentra no núcleo** absorve o ruído; contar alvos distintos não.

Paginação não cai aqui (offset diferente é chave diferente, e 8 páginas dão 8 alvos), e
exploração legítima também não (alvo novo dilui a concentração). Escrita **limpa a sequência**
— o ciclo editar → compilar → testar tem produção no meio e nunca chega perto.

**A compactação NÃO zera a concentração, e isso é deliberado ao contrário do `guarda-laco-tool.ts`.**
Lá o zeramento conserta um falso positivo real: logo depois de um corte de contexto, reler é
recuperação, não repetição. Só que é exatamente esse zeramento que desarma o guarda na sessão
que mais precisa dele, porque a sessão em laço é a que compacta sem parar. Um ciclo que
**atravessa** a compactação é o sinal, não o ruído. O que protege o caso legítimo é o
`JANELA_MS`: depois de compactar, o modelo relê cada alvo **uma** vez, e isso não chega a
`MIN_REPETICOES`.

`apply_patch` está no conjunto `ESCRITA` por medição: é como o GPT escreve (323 chamadas em 14
dias) e, sem ele, o replay do `opencode.db` dava 3 travas falsas em sessões daquele modelo.

**O segundo critério, a volta repetida (2026-10-08).** Na `ses_ee2e4c1a3ffe…`, logo
depois de uma compactação, o 27B entrou numa volta de **seis** `bash` e deu três voltas iguais
em onze minutos, com a mesma saída em todas, até o operador abortar. Nenhum guarda podia travar
aquilo, e não por acaso: os dois têm um teto de período embutido.

| Guarda | Por que não trava volta longa | Maior período que trava |
|---|---|---|
| `guarda-ciclo` (concentração) | seis alvos espalham a janela de 8 e nenhum chega a `MIN_REPETICOES = 3` | 3 |
| `guarda-laco-tool` | a janela de 16 guarda no máximo duas repetições de um período 6; o aviso estaciona em "3ª vez" e nunca chega a `TRAVA = 4` | 4 |

O critério novo recusa a próxima leitura quando as últimas 2p leituras são a **mesma volta de p
chamadas duas vezes seguidas, com a mesma saída** (mascarada como no `guarda-laco-tool`, e sem as
notas que ele e o `lista-estagnada` anexam), para p de 2 a 8, com ao menos duas chamadas distintas
na volta e tudo dentro de `JANELA_MS`. Período 1 fica com o `guarda-laco-tool`, que tem o abort por
vetos seguidos; de 2 a 4 os dois se sobrepõem, este recusa primeiro e o abort de lá vem um pouco
depois. A saída entra porque releitura que traz informação nova não é laço.

**Esta volta zera na compactação e no pedido novo do operador**, ao contrário da concentração: duas
voltas bastam, a primeira volta depois de um corte pode ser recuperação, e a que vem depois de um
pedido novo é outra tarefa. "Continue" e o auto-continue não zeram. Consequência que fica nomeada:
o laço **sincronizado** com a compactação, com um corte a cada volta
(`ses_fbf9d6c4cffe…`, p=6, 26/08), zera antes de juntar 2p leituras e não trava aqui.
Esse eixo é do `guarda-recontexto.ts`.

Medido com `docs/replay-volta-repetida-20261008.py` sobre o `opencode.db` inteiro (685 sessões,
39.708 leituras): **17 sessões e 28 travas, todas laço de verdade e todas do 27B, com período de 2
a 6**, iguais com e sem o zeramento na compactação. Com o plugin inteiro simulado
(`--com-concentracao`), 47 sessões e 212 travas, 191 da concentração e 21 da volta; em 6 sessões só
a volta trava, entre elas a de origem, em que a trava teria vindo às 17:23:35, contra o abort
manual às 17:24:29. O replay é contrafactual depois da 1ª trava de cada sessão: o modelo teria
reagido à recusa.

**O que a volta não faz**: escalar. Como a concentração, ela recusa e zera, sem teto de vetos nem
abort; um modelo que ignore a recusa leva uma a cada 2p chamadas. As três travas anteriores do
`guarda-ciclo` (30/09, 01/10, 05/10) foram a única da sessão, o que sugere que o 27B muda de rumo.

Log: `~/.local/share/opencode-plugins/guarda-ciclo.log`.

> **Este é o plugin que motivou o `avisa-plugin-quebrado.timer`.** Ele passou dez horas sem
> carregar em 2026-09-29, depois de uma atualização do OpenCode e sem commit nenhum no meio; o
> único rastro era uma linha no `opencode.log`, e a checagem do `conferir-config.sh` só roda no
> commit. Ver a seção 12.

### 6.12 `resumo-delta.ts` — o 9B não vê o que só acumula (2026-10-07)

> **Histórico.** Plugin v1, fora de carga desde a migração para o OpenCode 2 (2026-10-13); o arquivo saiu do repositório em 2026-11-21.

Hooks `config`, `experimental.session.compacting`, `experimental.chat.messages.transform`,
`event` (`message.updated`, `session.compacted`) e `experimental.text.complete`. O pedido e o
merge moram em
`lib/resumo-delta.ts`, fora de `plugin/` pelo mesmo motivo do `lib/aviso.ts` (armadilha 2):
arquivo de `plugin/` só pode exportar uma função.

**O custo que ele ataca é a geração.** Com o prefill na GPU, gerar é ~97% do tempo de uma
compactação: na #5 da `ses_ee8f0d464ffe…` foram 28,6 s de prefill e 1.134 s gerando 2.528 tokens,
com 96,6% das linhas copiadas do resumo anterior.

**A primeira versão, da manhã de 07/10, não funcionou.** Ela acrescentava por `output.context` o
pedido de escrever só as seções que mudaram. O 9B reescreveu as 7 unidades em 5 de 5 compactações
reais (`delta=` igual a `resumo=` no log). No replay do request real da #5, com o backend de
produção, n=2 por braço e 600 tokens, 5 das 6 saídas começaram por `## Objetivo` recopiado, com
88–94% de herança: as duas do pedido como estava; as duas sem o "Keep every section" do system do
agente `compaction` (que o template do binário repete) e sem o "resumo inteiro" do idioma; e uma
das duas com um `output.prompt` próprio, sem o template — a outra obedeceu. O 9B usa o
`<prior-summary>` como rascunho. Quando a instrução funciona, funciona às vezes; o que decide é o
que ele **vê**.

**O que ele fazia no fluxo v1.** Nas sessões em que `agent.compaction.model` era `compactor/…`, definia
`output.prompt` (`promptDeAtualizacao`). O pedido traz o resumo anterior com o corpo das três
unidades que só acumulam trocado por uma linha `(N itens anteriores guardados pelo sistema; não
os repita)`, as regras em português e, no fim, os `output.context` dos plugins que rodaram antes,
que o binário ignoraria com `prompt` definido. Depois dele o binário põe o histórico da conversa.

| unidade | o 9B vê | o 9B escreve | o merge |
|---|---|---|---|
| `## Detalhes Importantes` | só a marca | itens novos, com rótulo em negrito | acrescenta; item com o mesmo rótulo substitui o guardado |
| `### Concluído` | só a marca | só trabalho terminado no histórico; nota de investigação fica em `Em andamento` | acrescenta; item idêntico não repete, e item vazio (`(nenhum)`, ou frase inteira entre parênteses que começa por negação) não entra |
| `## Arquivos Relevantes` | só a marca | arquivos lidos ou alterados no histórico | acrescenta; entrada do mesmo caminho substitui a guardada |
| `## Objetivo`, `### Em andamento`, `### Bloqueado`, `## Próximo Passo` | inteiras | a seção inteira, mantendo o que o histórico não menciona | substitui |

Os tetos (15, 30 e 20 itens de topo) ficam acima do p90 medido em 374 resumos do compactor;
passando deles, saem os mais antigos, e o log registra `podados=`. Uma `##` reescrita inteira
mantém a subseção que acumula. As demais regras do merge continuam as da primeira versão: seção
omitida ou marcada "sem alterações" fica como estava; título casa por chave normalizada, com os
sinônimos EN/PT medidos em 366 resumos e nos dois níveis; título dentro de cerca é conteúdo;
saída sem título é anexada; nada mudou devolve o anterior byte a byte.

**Por que o merge é obrigatório.** O resumo substitui o histórico — o `filterCompacted` para na
última compactação. Um delta gravado como veio deixaria o 27B sem o anterior e, agora, sem os
corpos guardados.

**Quando o pedido de delta não se aplica:** compactação dedicada no Haiku/Luna; primeira
compactação da sessão, sem `<prior-summary>`; e anterior com `## Objective`, porque só a
reescrita inteira o devolve ao português.

**O resumo órfão (2026-10-08).** Compactação que falha fica pendente, e o próximo prompt a refaz
com `parentID` igual ao **último usuário** (`process({parentID: X.id})` no `SessionPrompt.run`),
não à mensagem que tem a parte `compaction`. O resumo sai certo, mas ligado ao pai errado, e as
três regras que reconhecem resumo pelo pai o ignoram: o `filterCompacted` não corta o histórico
nele, o `ey` do binário não o usa como `<prior-summary>` e o `resumoAnterior` daqui também não
usava. Ele fica no histórico como uma resposta comum. Na `ses_ee46e2a0…`, a compactação das
11:11 morreu em `Cannot connect to API` (a `:8010` fora, guia do llama.cpp, armadilha 11); o
"Continue" das 11:43 a refez, e saiu um resumo órfão de 10.872 caracteres. Às 12:14 o plugin
mandou como anterior o resumo das 10:16 (7.140), o binário pôs o órfão inteiro no histórico
(`[Assistant]: ## Objetivo…`), e o 9B o devolveu byte a byte. O merge com o anterior errado
refez os mesmos bytes, e as 14 mensagens de 12:01 a 12:09 saíram do contexto sem resumo.
Desde então:

- o `resumoAnterior` aceita também `mode: "compaction"`, e o órfão passa a ser o anterior;
- o `experimental.chat.messages.transform`, que o binário chama sobre o histórico do pedido logo
  depois do `session.compacting`, tira dele o órfão e tudo o que vem antes, que o órfão já
  resume. O corte é na própria lista (`splice`), porque é ela que o binário serializa. Só age com
  pedido aberto e só sobre a mensagem cujo texto é o próprio anterior; fora disso a lista passa
  intacta. Cada corte deixa uma linha `resumo órfão message=…` no log.

O que ele **não** conserta: entre o órfão e a compactação seguinte, o 27B continua vendo o
histórico longo, com o resumo no meio (é o `filterCompacted` do binário); e, sem pedido próprio
(Haiku, anterior em inglês), o órfão segue no histórico do pedido do binário.

**O que foi lido no binário 1.18.35 para isto ser seguro.** `to = Ve.prompt ?? [Aa(…),
...Ve.context]`, e com `prompt` o texto do usuário é `[prompt, "The following is the conversation
history:", histórico]`. A compactação roda no mesmo `SessionProcessor` do turno normal, e no
`text-end` ele aplica o `experimental.text.complete` **antes** do `updatePart`: o texto devolvido
pelo hook é o que vai para o banco. A mensagem do resumo (`summary: true`, `mode: "compaction"`)
é gravada antes da geração, e o `message.updated` dela diz ao plugin qual `messageID` mesclar. Se
esse evento não chegar, o plugin confirma `summary` e `mode` pela API antes de mesclar; se a
compactação terminar com o pedido ainda aberto, o `session.compacted` vira toast de **erro**.

**Efeito nos medidores.** No resumo gravado a herança fica alta por construção. A
`guarda-copia-resumo.ts` (6.8) mede sobre o delta. O `checar-compactacao.py` lê o
`resumo-delta.log` para saber quais resumos foram mesclados, e para eles pula o piso de 400
tokens e a similaridade, e só conta catraca com 100%. O SHA repetido continua valendo.

Log: `~/.local/share/opencode-plugins/resumo-delta.log`, uma linha por merge, com
`herança_delta`, `unidades=`, `novas=`, `perdas=` (unidade de 5+ linhas que ficou com menos de
30% das linhas antigas), `podados=`, `pedido=acumula` (só nas linhas do pedido atual; uma sessão
aberta antes dele continua mesclando com o pedido antigo, sem a marca), os tamanhos e
`SEM Próximo Passo` quando a seção obrigatória faltou. **`delta=` bem menor que `resumo=` é o
sinal de que funciona; os dois iguais é a primeira versão de volta.**

**Revisão agendada (removida em 2026-11-13, com o script e as units; fica no histórico do
git).** O `revisao-resumo-acumula.timer` rodava a cada 30 min o
`bin/revisao-resumo-acumula.py`, que fica calado até o log ter 3 linhas com `pedido=acumula`.
Aí ele relata, para cada uma, os tokens gerados contra a mediana do compactor nos 7 dias
anteriores, `delta=`/`resumo=`, `perdas=`, `podados=`, o tamanho do resumo gravado (olhar se
passar de ~15 mil caracteres) e os itens novos de `### Concluído` que parecem nota de
investigação. Grava em `revisao-resumo-acumula.log`, avisa por `notify-send` e desliga o
próprio timer.

> **Validação em 2026-10-07.** 52 casos em `tests/guardas.test.ts`. Replay do request real da #5
> com o pedido novo, geração completa, n=2, no `:8010` de produção (4/4 threads, 27B ocupado):
> 1.457 e 1.252 tokens contra 2.528 da produção (−42% e −50%), herança do delta 13,9% e 13,8%,
> os 8 itens do Concluído e os 9 arquivos do anterior preservados, nenhuma marca vazada. A
> bancada achou dois defeitos, corrigidos no mesmo dia: arquivo em negrito (`**src/X.cs**`) não
> casava com o mesmo arquivo entre crases e ficava duplicado; e uma das saídas tirou `rota-a`, que a
> conversa não mencionava, do `Objetivo`, do `Em andamento` e do `Próximo Passo` — daí a regra
> "mantenha todo item… mesmo que o histórico não fale dele". **Com as duas correções** (mesmo
> replay, n=2): 1.408 e 1.886 tokens (−44% e −25%), `rota-a` e `rota-b` presentes no
> `Próximo Passo` das duas saídas, nenhum arquivo duplicado, nenhuma `perda`, nenhuma marca
> vazada. A herança do delta sobe para 37% e 46%, porque as seções reescritas inteiras agora
> carregam o que a conversa não mencionou. Defeito que ficou, de qualidade e não de perda: numa
> das saídas o 9B promoveu a `### Concluído` dez subitens de investigação do `Em andamento`
> ("Ausência de implementação no C# para `rota-a`"), mantendo as tarefas-mãe abertas. **Com a regra
> "em ### Concluído entra só trabalho TERMINADO"** (mesmo replay, n=3): 1.519, 1.499 e 1.499
> tokens, nenhuma nota de investigação promovida, `rota-a` e `rota-b` no `Objetivo` e no
> `Próximo Passo` das três, nenhuma `perda`. Uma das saídas escreveu o "nada novo" como frase
> longa entre parênteses, que o filtro de item vazio não pegava e entrava no Concluído gravado;
> o filtro passou a aceitar item inteiro entre parênteses que começa por negação. n=3 é pouco
> para a regra: a confirmação é a revisão agendada.

> **Validação do resumo órfão em 2026-10-08.** 54 casos em `tests/guardas.test.ts` (dois novos,
> que falhavam antes da correção). Replay do estado real da `ses_ee46e2a0…` no instante do pedido
> das 12:14, reconstruído do `opencode.db`, com `HOME` temporário: o anterior passou a ser o
> órfão (10.872 caracteres) e o histórico do pedido caiu para as 14 mensagens de 12:01 a 12:09,
> exatamente as que tinham se perdido. Sem geração: o que o 9B escreve com esse pedido não foi
> medido.

### 6.13 `guarda-erro-persistente.ts` — edita, roda, mesmo erro (2026-10-28)

```ts
const CICLOS = 4            // ciclos de compactação com o mesmo erro até redirecionar
const MAX_SESSOES = 32
const SHELL = new Set(["shell", "bash"])
const CODIGO = /[,;{(\[]$|===|!==|=>/   // linha de código-fonte com `error:` não é erro de execução
```

**Origem.** Na `ses_e87a2ffb7ffe…` (agente `dotnet`, `llamacpp/qwen3.8-27b`), o pedido
humano das 01:41 de 2026-10-27 foi o último. A sessão seguiu por cerca de 22 h e 18 compactações
com o auto-continue ligado. Desde as 10:44, o mesmo `error: alfa_credential_scope_changed` voltava
na execução do gerador de vetores. A causa estava na tarefa: um caso de teste alterava o estado
compartilhado antes do caso seguinte. O modelo, porém, editou o script a cada ciclo seguindo uma
hipótese errada, e o `## Next Move` do resumo ficou em "investigar o erro" por 9 compactações
seguidas. Nenhum guarda agiu: o `guarda-recontexto` zera a contagem em qualquer `edit`, os outros
dois não viam o `shell` (armadilha 29) e, mesmo vendo, as chamadas variavam a cada volta.

**O critério é recorrência, e não repetição consecutiva.** O erro não aparecia em ciclos
seguidos: surgia em 8 dos 18, intercalado com erros intermediários das próprias edições (módulo não
encontrado, `Failed query`, `TypeError`). Comparar o último erro de um ciclo com o do anterior só
pegaria o laço nos três ciclos finais. O plugin extrai uma **assinatura de erro** de cada saída de
`shell` ou `bash`, com dígitos e hex mascarados, como no `guarda-laco-tool`. Valem a primeira linha
que começa com `error:`, `Error:`, `ERROR:` ou `<Nome>Error:`/`<Nome>Exception:`, e o trecho
`: error CS0103:` dos compiladores. Linhas com cara de código-fonte ficam de fora, como
`error: 'x',` lida por `sed`. A cada compactação, o plugin soma em quantos ciclos, desde o último
pedido humano, cada assinatura apareceu.

**Degraus, iguais aos da seção 6.6:**

1. **Redireciona** quando uma assinatura vista no ciclo chega a `CICLOS`. Daí em diante, todo turno
   recebe no system prompt a ordem de parar de editar às cegas, ler o stack trace inteiro,
   verificar o que o próprio código faz antes da chamada que falha e escrever uma hipótese nova,
   ou então perguntar ao operador. A ordem não vai para o prompt do compactador.
2. **Corta o auto-continue** (`output.enabled = false`) se a mesma assinatura voltar em
   qualquer ciclo depois do redirecionamento.

Um pedido do operador com conteúdo zera a contagem. Um `Continue` seco não zera enquanto o
piloto automático está ligado, mas rearma o guarda depois do corte; é a mesma regra da seção 6.6.

**Por que `CICLOS = 4`.** Replay sobre as 140 sessões do `opencode.db` com duas ou mais
compactações (v1 migradas e v2):

| K | Redirecionadas | Cortadas | Corte seguido de sessão que se resolveu sozinha |
|---|---|---|---|
| 3 | 4 | 1 | 0 |
| **4** | **2** | **1** | **0** |
| 5 | 1 | 1 | 0 |

Com K=4, o único corte é o da sessão de origem, às 19:14 de 27/10, umas 5 h antes de o operador
perceber o laço. Depois do corte simulado, o erro voltou na sessão real. A outra sessão
redirecionada (`ses_eeeb8eb8dffe…`, um teste xUnit) não repetiu o erro depois do redirecionamento.
Sem o filtro de código-fonte, linhas como `error: 'below_minimum',`, vindas de `sed` em arquivos
TS, geravam outros três cortes com assinaturas que não eram erro de execução.

**O que ele não faz.** Não recusa ferramenta, porque a decisão acontece entre ciclos. Também não
compara erros dentro do mesmo ciclo: a mesma falha 20 vezes seguidas é eixo do
`guarda-laco-tool`. Sessão que não roda nada pelo `shell` fica fora do alcance dele.

Testes: 5 casos em `tests/guardas.test.ts` (prefixo `erro persistente:`). Log:
`~/.local/share/opencode-plugins/guarda-erro-persistente.log`.

---

## 7. Os plugins de npm

### 7.1 `@slkiser/opencode-quota@6.3.0` — estado v2 atual

Pinado em `@6.3.0` desde 2026-11-21, no OpenCode 2.3.2. Oferece painel lateral, linha de status,
janela `/quota` (abas Limits, Usage e Plugin), diagnóstico `/quota_status` e relatórios
`/quota_usage`. O pacote é comunitário e não é afiliado à OpenAI, Anthropic ou OpenCode.

Bump e verificação:

```bash
# troque o pin em opencode.jsonc (`plugins`), abra uma sessão para o OpenCode instalar, e então:
python3 ~/.config/opencode/bin/patch-quota-perfil.py
opencode service restart

# prova versão, carregamento, credenciais e consultas aos providers
opencode plugin list        # SOURCE deve ser @slkiser/opencode-quota@6.3.0
npx --yes @slkiser/opencode-quota@6.3.0 status
```

O `status` do `npx` roda uma cópia própria, em `~/.npm/_npx/`, **sem os patches**: para a
Anthropic ele mostra o login ativo do `opencode.db`, não o do perfil. Serve para provar
credenciais e conectividade; a conta de uma sessão se confere com `/quota` ou `/quota_status`
dentro da TUI.

Configuração viva em `~/.config/opencode/opencode-quota/settings.jsonc`, convertida pela 6.x
a partir do antigo `quota-toast.jsonc`:

```jsonc
{
  "version": 6,
  "sidebar": { "show": true, "sessionTokens": true },
  "collapsed": { "show": false },
  "statusLine": { "show": true, "withSidebar": true, "home": true },
  "toast": { "show": false, "sessionTokens": true },
  "words": { "percent": "used", "onlyCurrentModel": true, "sessionTokens": "tree" },
  "providers": { "off": [], "checking": { "minIntervalMs": 300000 } }
}
```

O significado operacional é:

- `words.percent: "used"` mostra a porcentagem consumida, com o tempo até o reset;
- `words.sessionTokens: "tree"` inclui subagentes no total de tokens;
- `words.onlyCurrentModel: true` restringe a superfície da sessão ao provider do modelo atual;
- `sidebar.show: true` mantém a seção **Quota** na sidebar; o wrapper grava
  `plugin.slkiser.opencode-quota.sidebar.json` com `{"open":false}`, então ela começa recolhida;
- `collapsed.show: false` (desde 2026-11-23) deixa a seção recolhida só com o título, sem as
  linhas de consumo de cada provider; expandida, mostra tudo como antes;
- `statusLine.withSidebar: true` mantém a linha de status no rodapé mesmo com a sidebar aberta;
  a 6.x usa só o espaço livre do rodapé: em 150 e 90 colunas, durante uma resposta, o
  `esc interrupt` e a cota dividem a linha sem cortar nenhum dos dois;
- `formatStyle`, `maxWidth`, `tuiCommandDisplay` e `maintainerAnnouncements` não existem na 6.x;
  o `/quota_status` lista o que a conversão descartou;
- em sessão `llamacpp` ou `compactor` não existe cota de assinatura para consultar; os tokens
  da sessão ainda podem aparecer, mas a ausência de porcentagem não é erro;
- `show` executado fora de uma sessão pode responder `No provider data available`: ele lê o
  cache da sessão atual. Use `status` para a sonda de credenciais/providers e `/quota` dentro
  da TUI para a visualização normal.

Na validação de 2026-10-14, `status` encontrou OpenAI e Anthropic no `opencode.db`, consultou
ambos sem falha e devolveu as duas janelas com `resetTimeIso`. Para OpenAI, a medição de cota
depende do método de login (próximo bloco). Para Anthropic, desde os patches de 2026-10-14, a
sessão aberta pelo wrapper (`CLAUDE_CONFIG_DIR` definido) usa **só** o `.credentials.json` do
perfil; o login do `opencode.db` vale apenas fora do wrapper (seção 7.1.2).

**Cota OpenAI: só com `chatgpt-browser` (medido em 2026-11-08, OpenCode 2.2.6, plugin 5.0.2).**
A credencial fica na tabela `credential` do `opencode.db`, não no `auth.json`. O resultado em
`chatgpt.com/backend-api/wham/usage`, por método de login:

| `methodID` | Resposta | Observação |
|---|---|---|
| `chatgpt-token-sharing` | 401 `rejected_by_access_enforcement` / `no_matching_rule` | token válido, mas com `aud` da API e sem `chatgpt_account_id` nem `chatgpt_plan_type` |
| `chatgpt-browser` | 200, plano `plus` | é o método que a cota exige |

A correção tem dois passos, e o segundo é o que costuma faltar:

```bash
opencode auth login openai --method chatgpt-browser
opencode auth logout openai <credential-id>   # a credencial antiga, pelo ID
```

O `dist/providers/openai.js` consulta **todas** as credenciais OAuth da integração, inclusive as
inativas, e cada uma que falha vira uma linha `[<rótulo>]: OpenAI API error 401`, mesmo com a
ativa funcionando. Remova pelo ID, porque o `logout` também aceita rótulo, e `OpenAI` é fácil de
confundir com `OpenAI 2`. Comando para listar na seção 12; armadilha 30.

O rótulo gerado no login já traz o provider, e o plugin o prefixa de novo: sem o patch (K) do
`bin/patch-quota-perfil.py`, a linha da cota mostra `[OpenAI OpenAI 2] (Plus)` em vez de
`[OpenAI 2] (Plus)`.

Comandos dentro da TUI:

```text
/quota          # painel de consumo e resets
/quota_status   # diagnóstico de providers, credenciais e cache
```

#### 7.1.1 Posição da linha de cota na v5 — patch REMOVIDO em 2026-11-08

> **Histórico.** Na 6.3.0 nenhum patch de TUI é aplicado; veja a seção 7.1.

**O sintoma.** Depois da migração para o TUI v2.2.6, a barra `esc interrupt` (spinner,
progresso, localização) sumia de baixo do prompt sempre que a cota tinha dados.

**A causa.** Entre 2026-10-14 e 2026-11-08 a cópia pinada tinha um patch local em
`dist/tui.js` e `dist/tui-v2.jsx` que trocava `append: "prompt.footer"` por
`before: "prompt.footer"` e embrulhava a cota numa caixa `height: 1`, `width: "100%"`, com
o conteúdo absoluto em `top=1`. A intenção era uma linha própria sob o status. Mas, no
binário v2.2.6, `prompt.footer` é um box `flexDirection: "row"` (`width: 100%`,
`justifyContent: "space-between"`, `gap: 2`), e o status (`prompt.footer.status`) é um
filho dele com `flexGrow 1`, `flexShrink 1`, `minWidth 0` e textos `truncate`. Um `before:`
não abre linha nova: põe a contribuição como **irmã** do status nessa mesma linha. Com
`width: "100%"`, a irmã ocupava a largura inteira e espremia o status até zero.

**O estado atual.** O patch da caixa absoluta foi desfeito. Com a âncora do upstream
(`append: "prompt.footer"`), a cota e o `esc` ficavam lado a lado, em duas colunas, e
nenhum slot do TUI v2.2.6 fica abaixo do rodapé (o único com linha própria,
`session.composer.top`, fica ACIMA do prompt). A solução, também de 2026-11-08:

- a cota entra como **último** filho do rodapé (`after: "prompt.footer"`), com
  `width: "100%"` e `flexShrink: 0`;
- `quebrarRodapeDoPrompt` alcança o box do rodapé pelo `parent` do elemento e liga
  `flexWrap: "wrap"` e `rowGap: 0` nele. Com isso, a cota quebra para a linha de baixo do
  `esc interrupt`. Ao desmontar, o patch volta o box a `no-wrap` e `rowGap: 2`.

Continua aplicado também o patch da sidebar recolhida (`createSignal(false)`). Os originais
do upstream estão ao lado, como `*.bak-antes-linha-propria-20261107`. O bloco (5f) do
`conferir-config.sh` exige `after: "prompt.footer"` e o `flexWrap`, e **reprova** `before:`
ou a caixa absoluta em `top=1`.

**Depois de um bump**, refaça o patch nos dois arquivos (`dist/tui.js` e `dist/tui-v2.jsx`).
O patch depende de detalhes internos do binário (o rodapé ser o `parent` direto da cota e
aceitar `flexWrap`). Se ele quebrar, a saída suportada é `tuiCompactStatus.sessionPrompt:
false` em `opencode-quota/quota-toast.jsonc`, deixando a cota só na sidebar. Se o upstream
ganhar uma opção de posição, prefira-a.

#### 7.1.2 Cota por perfil na v5: patches (A), (B), (H) e (I)

> **Histórico (5.0.2).** Na 6.3.0 o mesmo efeito vem do conjunto V6 — (A6) caminho do Claude Code pelo `CLAUDE_CONFIG_DIR`, (H6) login do perfil em `readAnthropicLogins`, (K) alias sem o nome do provider —, descrito na docstring de `bin/patch-quota-perfil.py`.

**O sintoma, em 2026-10-14.** Uma sessão `oc-claude-work` exibia a cota da conta pessoal, com
o rótulo dela: `[Claude Claude Pro: <e-mail da conta pessoal>] 5h …`. A 5.0.2 lê os logins
Anthropic da tabela `credential` do `opencode.db` (`readCredentialRows` em
`dist/providers/anthropic.js`). Essa tabela é **uma só para os dois perfis**, e o login ativo
era o importado de `~/.claude-personal` pelo `opencode auth login anthropic --method
claude-code` (seção 7.4). O cache em disco também era compartilhado: a identidade dele
(`resolveAnthropicAuthIdentity`) saía do mesmo login global.

**O que estava certo.** As chamadas ao modelo. O hook `http.request` do
`opencode-claude-auth-v2` resolve a conta por `getAccountBySource("file")`, e essa conta vem
do `$CLAUDE_CONFIG_DIR/.credentials.json` do processo. O token gravado no banco só serve de
reserva. Uma sessão work sempre foi cobrada na conta work; o erro estava só na barra.

**Por que a guarda não viu.** O `bin/patch-quota-perfil.py` só procurava cópias em
`~/.cache/opencode/packages/`, o layout da v1, onde estavam as 4.8.2 patchadas, e o
`--conferir` respondia OK. A v2 instala em `~/.cache/opencode/npm/<spec>/<instalação>/`. Além
disso, a chamada ao `--conferir` tinha saído do `conferir-config.sh` na migração.

**O conserto.** O script varre os dois layouts e escolhe o conjunto de patches pela versão
de cada cópia: as 4.x recebem (A)–(G) (seção 7.1.3), e as 5.x recebem:

| | Arquivo em `dist/` | O que muda, só com `CLAUDE_CONFIG_DIR` definido |
|---|---|---|
| A | `lib/anthropic.js` | `getClaudeCredentialsPath()` aponta para `$CLAUDE_CONFIG_DIR/.credentials.json` |
| B | `lib/anthropic.js` | `readAnthropicOAuthAccessToken` usa só a credencial do perfil e nunca cai no login do banco |
| H/J | `providers/anthropic.js` | as linhas do `opencode.db` dão lugar a um login montado do perfil; o alias guarda `<Plano>: <e-mail>` porque o formatador já acrescenta `Claude`, resultando em `Claude <Plano>: <e-mail>` sem duplicação no painel e na sidebar |
| I | `lib/anthropic.js` | a identidade do cache em disco vem do token do perfil; cada conta grava o seu arquivo em `~/.cache/opencode/quota-provider-state/` |

Sem a variável, o código original fica intacto. Com token do perfil vencido, o (H) não monta
o login e o (B) consulta com esse mesmo token: o resultado é um erro de autenticação, nunca a
cota de outra conta. Como a identidade (I) deriva do token, cada rotação (cerca de 8 h) troca
o arquivo de cache, ao custo de uma consulta a mais.

**Testes de comportamento.** O (I) exige identidades distintas para dois perfis falsos. Os
patches (H/J) semeiam, por `bindCredentialSource`, um login global falso de outra conta e
trocam o `fetch`: exigem que a cota saia como `[Claude Pro: conta@perfil]`, sem repetição do
provider, e que **toda** consulta use o token do perfil. Contra o `dist/` original os testes
falham; com apenas o (H), o nome sai como `[Claude Claude Pro: conta@perfil]`, que reproduz a
duplicação corrigida pelo (J). Nenhum deles usa rede nem o `opencode.db` real.

```bash
python3 ~/.config/opencode/bin/patch-quota-perfil.py            # aplica/confere (idempotente)
python3 ~/.config/opencode/bin/patch-quota-perfil.py --conferir  # só confere, sai != 0 se faltar
```

Para provar a conta numa sessão, use `/quota` dentro da TUI ou chame o provider patchado com o
perfil desejado. O `npx … status` não serve, porque roda sem patch (seção 7.1). O patch só vale
em sessão aberta **depois** dele: o plugin é carregado no start. O conserto certo continua
sendo upstream: honrar `CLAUDE_CONFIG_DIR` na escolha do login.

### 7.1.3 `@slkiser/opencode-quota@4.8.2` — histórico v1

Configuração histórica que o arquivo documentava no runtime v1:

```jsonc
{
  "enabledProviders": "auto",
  "onlyCurrentModel": true,
  "percentDisplayMode": "used",
  "formatStyle": "allWindows",
  "showSessionTokens": true,
  "sessionTokenScope": "tree",
  "tuiSidebarPanel": { "enabled": false },
  "tuiCompactStatus": {
    "enabled": true, "sessionPrompt": true, "homeBottom": true,
    "maxWidth": 110, "suppressWhenNativeProviderQuota": false
  },
  "tuiPromptBar": { "enabled": false },
  "enableToast": false,
  "minIntervalMs": 300000
}
```

Pontos que importam nesta máquina:

- **Em sessão local o plugin não desenha nada, e isso é intencional.** Ele só reconhece
  provider com shape no catálogo (`providerID === "anthropic"`); em `llamacpp` e
  `compactor` — os dois únicos providers locais desde 2026-09-30 — não há candidato, a lista
  fica vazia e a superfície não aparece. Com
  `onlyCurrentModel: true` isso é **silencioso** — sem ele apareceria "Skipped (current
  model: …)".
- `percentDisplayMode: "used"` + `formatStyle: "allWindows"`: a pergunta é "quanto já gastei e
  quando volta", e é o par 5h/semanal que decide se dá para continuar hoje.
- `sessionTokenScope: "tree"` inclui subagente. Com orquestração, a maior parte do consumo
  **não** está na sessão principal.
- `minIntervalMs` **não é só intervalo de consulta**: é o TTL do snapshot em memória e em
  disco. Ele oscilou 300000 → 900000 → 300000 → 60000 → 300000 entre 2026-09-16 e 2026-09-25.
  O valor atual é 300000, restaurado depois que a barra **sumiu** com 60 s: o
  `api/oauth/usage` devolveu `429 rate_limit_error`, porque o Claude Code do mesmo perfil
  consulta o mesmo endpoint com a mesma credencial. O piso útil é 60 s de qualquer forma — a
  TUI só recarrega a cada 60 s (`REFRESH_INTERVAL_MS`, fixo no código) e em `message.updated`.
- `tuiPromptBar` foi desligada em 2026-09-26: ela desenha **uma** janela só (prefere a de 5h),
  e a semanal nunca aparecia. Com a barra desligada, o slot `session_prompt` volta para a
  linha compacta, que desenha as duas janelas mais os tokens.
- **As janelas mostram o tempo que falta, não os tamanhos `5h` e `7d`** — abaixo de 48 h com
  minutos (`4h37m`), acima disso em dias cheios. Isso é patch, não configuração. Ver abaixo.

#### 7.1.1 O pacote é patchado, e o patch tem de ser reaplicado

Sete comportamentos desta máquina **não existem no pacote publicado**. Nenhum deles tem chave
de configuração: são edições no `dist/` da cópia instalada, aplicadas por
`~/.config/opencode/bin/patch-quota-perfil.py`.

| | Arquivo em `dist/` | O que muda |
|---|---|---|
| A | `lib/anthropic.js` | `getClaudeCredentialsPath()` honra `CLAUDE_CONFIG_DIR`, que o wrapper fixa por perfil. Sem a variável, cai no `~/.claude` de antes |
| B | `lib/anthropic.js` | com a variável presente, a credencial **da sessão** vence o `auth.json` global, que é compartilhado e reescrito a cada 5 min pelo `opencode-claude-auth` |
| C | `lib/quota-state.js` | `CLAUDE_CONFIG_DIR` entra na chave do cache em disco. Sem isto duas sessões no mesmo modelo, uma por perfil, liam o mesmo arquivo |
| D | `lib/quota-state.js` | `429` do `api/oauth/usage` devolve o último número bom (até 30 min) em vez de apagar o snapshot e deixar a barra vazia durante todo o cooldown |
| E | `lib/tui-compact-format.js` | o rótulo da janela semanal deixa de ser o literal `7d` e passa a ser o tempo até o reset |
| F | `lib/tui-compact-format.js` | estende a mesma contagem regressiva para todas as janelas com `resetTimeIso`, inclusive a de 5h da OpenAI Plus |
| G | `lib/tui-compact-format.js` | abaixo de 48h inclui minutos (`4h37m`), evitando que o teto em horas pareça congelado por quase uma hora |

Os quatro primeiros são de 2026-09-16 e 2026-09-25; o racional medido de cada um está na
docstring do script e no cabeçalho do `quota-toast.jsonc`.

**Os (E), (F) e (G), em detalhe.** `formatWindowLabel` traduzia `"Weekly"` para a constante `"7d"`, que é o
*tamanho* da janela e nunca andava. O instante do reset já chegava ali — o provider emite
`resetTimeIso` por janela (`dist/providers/anthropic.js` e `dist/providers/openai.js`) e o campo
sobrevive ao sanitize (`lib/display-sanitize.js`) —, mas a função recebia apenas a string do
rótulo. O patch passa o `entry` inteiro e calcula: dias **cheios** a partir de 48 h; horas e
minutos abaixo disso; e `0m` no reset. O (F) corrige a generalização que faltou no (E): qualquer
janela com reset válido usa a mesma conta. O (G) acrescenta os minutos, pois arredondar para cima
mantinha `5h` na tela durante quase toda a primeira hora. Sem reset válido, a curta mantém seu
rótulo original (`5h`) e a semanal mantém o fallback `7d`.

```
antes    OpenAI Plus 5h 100%, 4d 56%
depois   OpenAI Plus 4h37m 100%, 4d 56%
```

`floor` e não `ceil` é deliberado para dias: faltando 4 d 5 h a linha diz `4d`, nunca arredonda
para cima. Abaixo de 48 h a precisão sobe para minutos; faltando 1 d e 40 min aparece `24h40m`.

**O modo de falha é silencioso, e é o ponto todo do script.** Um reinstall ou bump do pacote
reescreve o `dist/` e **apaga os sete patches sem avisar**; a barra volta a medir a conta
errada e os rótulos voltam a ser fixos, sem nenhum erro na tela. Três defesas:

1. O script é **idempotente** e aplica nas **três** cópias que existem no cache
   (`opencode-quota`, `@4.8.2` e `@latest`): qual delas o TUI carrega depende de como o plugin
   foi declarado e do que sobrou no cache; o `tui.json` legado pinava `@4.8.2` (até 2026-10-14). Patch em uma só
   cópia seria patch que funciona às vezes.
2. Cada patch tem **teste de comportamento**, rodado no `bun` contra a cópia instalada. Marcador
   presente prova que o texto está no arquivo, não que a propriedade vale: se uma versão nova
   passar a montar a chave do cache ou a linha compacta em outro lugar, o marcador continua lá
   sem efeito. O teste do (C) exige chaves distintas por conta; o do (D) exige que o `429`
   preserve o último bom; o do (E) valida a semanal; e o do (G) monta a linha por
   `buildCompactQuotaStatusLine` e exige que tanto `5h` quanto `Weekly` contem até seus resets,
   com minutos na janela curta, preservando `5h` e `7d` apenas quando o provider não informa
   `resetTimeIso`.
3. O `bin/conferir-config.sh` roda `--conferir` e **reprova o commit** no dia em que qualquer
   marcador sumir ou qualquer teste falhar.

```bash
python3 ~/.config/opencode/bin/patch-quota-perfil.py            # aplica/confere (idempotente)
python3 ~/.config/opencode/bin/patch-quota-perfil.py --conferir  # só confere, sai != 0 se faltar
```

Âncora mudada é relatada como `ancora_mudou`, e aí o patch **precisa ser refeito à mão** sobre o
código novo — o script não tenta adivinhar. O conserto certo é upstream: preferir a credencial
da sessão, honrar `CLAUDE_CONFIG_DIR`, e expor chave de configuração para o rótulo da janela.

Patch novo só vale na sessão aberta **depois** dele: a TUI carrega o módulo no start.

### 7.2 `@tarquinen/opencode-dcp@3.1.15`

> **REMOVIDO EM 2026-10-01**, junto com o `dcp.jsonc`, porque nunca podou nada aqui. Das 111
> sessões com estado gravado em `~/.local/share/opencode/storage/plugin/dcp/`, nenhuma tem
> tool podada, mensagem podada ou nudge. No request de 2026-09-30, duas chamadas idênticas
> com saída idêntica chegaram inteiras ao modelo, com a deduplicação ligada. A cópia baixada
> continua em `~/.cache/opencode/packages/@tarquinen/opencode-dcp@3.1.15/`, inerte: sem entrada
> no `opencode.jsonc`, plugin de npm não carrega. O texto abaixo descreve o que ele prometia.
>
> **Virou o suspeito das cópias de resumo** (noite de 2026-10-01). O request da cópia de 30/09
> (sha idêntico com 52 turnos no meio) não copiou em nenhum de 4 replays sem ele; no banco, 4
> cópias em 38 compactações com o dcp ativo contra 0 em 12 depois. n pequeno: a revisão de
> 2026-10-08 (`revisao-idioma-copia.timer`) confirma ou derruba. Ver o bloco do compactor no
> `llama-launcher.sh`.

*Dynamic Context Pruning*: poda saídas obsoletas de ferramenta do contexto da conversa para
reduzir tokens. É a contraparte externa do `compaction.prune` nativo — que, com os limites
desta máquina, é praticamente inerte, porque só age acima de ~60 mil tokens de saída acumulada.

Nota do próprio pacote: o desenvolvimento desacelerou, e o trabalho novo de gerenciamento de
contexto migrou para o `sleev`. A versão fica pinada; bump é deliberado.

### 7.3 e 7.4 — omitidas

Seção omitida na versão pública deste repositório (plugins de autenticação por assinatura).

### 7.5 Provider nativo `claude-agent` — estado atual (2026-11-21)

Não é plugin: é um provider do OpenCode 2.2.3+, e substituiu o `opencode-claude-auth-v2`. Ele roda
o `claude` instalado (Claude Code) pelo Agent SDK e usa o login dele; o OpenCode nunca vê o token.

- **Conexão, uma vez por máquina:** `opencode auth login claude-agent --method claude-login`. O
  método só registra a escolha; o login é o do `claude auth login` de cada perfil.
- **Conta:** o processo `claude` herda o `CLAUDE_CONFIG_DIR` que o wrapper `bin/opencode` fixa por
  perfil. Conferido em 2026-11-21: `--work` grava a sessão do Claude Code em `~/.claude-work` e
  `--personal` em `~/.claude-personal`, sem tocar o diretório da outra conta.
- **Modelos:** os aliases `claude-agent/opus`, `claude-agent/sonnet` e `claude-agent/haiku`, que hoje
  resolvem para `claude-opus-5-6`, `claude-sonnet-5-6` e `claude-haiku-5-5`. O Claude Code não
  oferece os IDs 5.6 explícitos, então um update do `claude` pode trocar o modelo do alias.
- **Config:** `claude-agent` em `enabled_providers` (o `anthropic` saiu) e o bloco
  `provider.claude-agent.models` com os rótulos `Claude … 5.6 ({env:OPENCODE_PERFIL_CLAUDE})` (Haiku: 5.5).
- **Ferramentas:** são as do OpenCode, com permissões e guardas, mas rodam uma de cada vez neste
  provider (limitação do SDK).
- **Compactação:** o `llama-launcher.ts` mapeia `claude-agent/opus` → `claude-agent/haiku` no hook
  `compaction` (conferido com uma compactação real).
- **Cota:** a 6.x lê o Claude Code pelo caminho do (A6), então a barra segue a conta do perfil.
- **Servidor compartilhado:** sessão sem alias e `opencode run` sem `--standalone` usam o
  `serve --service`, que tem o ambiente e a config de quando subiu. Depois de mudar provider ou
  modelo, `opencode service restart` pelo wrapper.
- **Modelo antigo lembrado pela TUI (2026-11-23):** a TUI reabre no último modelo gravado em
  `~/.local/state/opencode/model.json` (`recent`). Esse arquivo ainda guardava
  `anthropic/claude-opus-5`, de antes da migração, e o pedido falhava com
  `anthropic/claude-opus-5-5 is not available in this session's location`. A mensagem fala de
  região, mas a causa era o `anthropic` fora de `enabled_providers`; o `opencode run` mostra o erro
  real, `Model unavailable`. Correção: `/models` → `claude-agent/opus`, ou trocar o `recent` do
  arquivo para `{"providerID":"claude-agent","modelID":"opus"}` com a TUI fechada (ao sair, ela
  regrava o arquivo).

Diagnóstico:

```bash
CLAUDE_CONFIG_DIR=~/.claude-work claude auth status       # loggedIn: true
CLAUDE_CONFIG_DIR=~/.claude-personal claude auth status
opencode auth list                                          # deve listar "Claude Agent"
opencode --work run --standalone -m claude-agent/haiku "Responda só: ok"
cat ~/.local/state/opencode/model.json                      # recent sem "anthropic"
```

## 8. O plugin de TUI

### 8.0 Superfícies de TUI atuais (2026-11-21)

- `local.pr-da-branch` (`plugins/pr-da-branch/`, declarado em `cli.json`): PR da branch na sidebar.
- `@slkiser/opencode-quota@6.3.0`: seção **Quota** na sidebar e linha de status no rodapé
  (seção 7.1); o wrapper recolhe a seção a cada sessão, e recolhida ela mostra só o título
  (`collapsed.show: false` no `opencode-quota/settings.jsonc`, desde 2026-11-23).
- Nativo: seção **Todo** (`opencode.sidebar.todo`), ligada por `experimental.todo`.

As seções 8.1 e 8.2 descrevem plugins já removidos.

### 8.1 Estado v2: painel Todo abaixo do MCP

> **Histórico — removido em 2026-11-21.** O painel agora é o nativo (`opencode.sidebar.todo`); veja a atualização no topo.

O componente ativo está em `plugins/todo-compat/tui.tsx` e usa o slot
`append: "sidebar.content"`. A posição é deliberada: o conteúdo é anexado depois das seções
existentes da sidebar, portanto abaixo do bloco de MCP. O painel só é renderizado quando a
lista da sessão contém pelo menos um item; sem tarefas, nem o título **Todo** ocupa espaço.
O título usa a mesma apresentação de **MCP** e **Quota**: cor base e elemento `<b>`, em vez
do texto simples e `muted` usado antes.

As seções **MCP** e **Quota** começam recolhidas. MCP persiste seu estado em
`~/.local/state/opencode/latest/tui/plugin.opencode.sidebar.mcp.view.json`; o wrapper
`bin/opencode` grava `{"open":false}` antes de cada inicialização para que uma expansão da
sessão anterior não mude o estado inicial da próxima. Quota usa estado local do componente e
inicializa com `createSignal(false)`.

O lado servidor mantém a lista completa em `ctx.storage`, na chave `session/<sessionID>`. A
ferramenta `todowrite` substitui a lista inteira e emite o evento RPC `updated`. O TUI mantém
esse evento como caminho rápido, mas não depende mais dele sozinho: também refaz a consulta
em `session.tool.success`, emitido depois que a ferramenta conclui e projetado pelo host na
conexão corrente. Status aceitos: `pending`, `in_progress`, `completed` e `cancelled`; prioridades:
`high`, `medium` e `low`; limite de 100 itens. Se uma versão futura expuser `todowrite` e
`session.todo` nativos, os dois lados do plugin saem sem duplicar ferramenta ou painel.
A execução precisa reenviar a lista inteira a cada mudança; o plugin não infere conclusão a
partir do texto da resposta nem da saída de outra ferramenta.

A investigação de 2026-10-14 fez três chamadas reais a `todowrite`:
`in_progress/pending`, `completed/in_progress` e `completed/completed`. O armazenamento e uma
chamada posterior a `local.todo-compat.list` confirmaram os dois itens como `completed`, mas a
sidebar não acompanhou as transições. A causa tinha duas partes: o evento RPC é efêmero — não
reproduz eventos perdidos depois de uma desconexão — e `render: ({ sessionID }) => ...`
congelava a sessão inicial, embora a API do slot publique `sessionID` como propriedade reativa.
O código passou a usar `render: (props) => ...` com um `Accessor<string>` e a reconciliar tanto
o RPC quanto `session.tool.success`, sempre filtrados pela sessão atualmente exibida.

**Investigação de 2026-10-20 — o painel reflete o storage.** O sintoma "a lista não atualiza
durante a execução nem no fim" foi reproduzido numa TUI instrumentada: cada `todowrite` chegou
ao painel no mesmo milissegundo, pelos dois caminhos, inclusive o estado final. O que fica
parado é o conteúdo gravado: 21 de 44 sessões (2026-10-14..19) terminam com o último envio
ainda em aberto, porque o modelo para de chamar `todowrite`. A resposta é a guarda da seção 6.9,
não a TUI. Defeito latente, sem efeito hoje: o `rpc.events.on` usa um SSE próprio que, ao cair
ou estourar a fila de 4.096 eventos, não reconecta; o `session.tool.success` cobre.

Os testes em `tests/todo-compat.test.ts` cobrem registro da ferramenta, persistência por sessão,
emissão do evento, recusa em substituir um `todowrite` nativo, preservação da sessão reativa e
filtragem de eventos por `sessionID`. Na validação da correção, a suíte completa terminou com
73 testes e 0 falhas; `bunx tsc --noEmit` e `git diff --check` também passaram.

O plugin não reconstrói listas antigas nem herda itens de outra sessão: cada lista pertence ao
seu `sessionID`. Sessões criadas na v2 antes da correção nunca persistiram Todo algum e exibem
o painel somente após a primeira chamada a `todowrite` com pelo menos um item.

`./plugins/pr-da-branch/tui.tsx` mostra na sidebar o PR da branch atual, lido com
`gh pr view <branch> --json number,title,state,isDraft,url`. O `cli.json` usa
`session.sidebar: "auto"`: a v2.2.6 aceita só `auto` e `hide`, e o `"show"` adotado na TUI
2.0.27 fazia a sidebar aparecer só quando aberta à mão. Com `auto`, ela aparece quando o terminal
tem mais de 120 colunas livres; em terminal mais estreito, `<leader>b` a abre na sessão. O
`server.ts` do pacote é deliberadamente vazio: sem esse entrypoint, o host de servidor registra
`Plugin entrypoint not found` antes que a superfície TUI possa ser usada.

```tsx
/** @jsxImportSource @opentui/solid */
import { Plugin } from "@opencode/plugin/tui"
import { createSignal, onCleanup, onMount, Show } from "solid-js"

const INTERVALO_MS = 60_000
const TIMEOUT_GH_MS = 20_000

return ctx.ui.slot({
  append: "sidebar.content",
  render: ({ sessionID }) => <PrSection ctx={ctx} sessionID={sessionID} />,
})
```

Cada instância resolve `ctx.data.session.get(sessionID)?.location` e mantém sinal, contador de
sequência, listener e timer próprios. Assim, abas, sessões e worktrees não compartilham o PR
nem consultam acidentalmente a localização padrão da TUI. Atualiza ao montar, quando a branch
muda (`vcs.branch.updated`) e a cada 60 s; o polling chama `location.vcs.sync()` antes de ler a
branch, para não repetir indefinidamente um valor antigo do cache. Eventos de outra localização
são ignorados, e respostas atrasadas são descartadas.

`gh` é chamada de rede, por isso o intervalo não é menor. A mensagem esperada `no pull
requests found` continua significando painel oculto. Falta do `gh`, timeout, falha de rede ou
JSON inválido agora são outro caso: `buscarPr` devolve `FALHA`, não `null`, e registra o motivo em
`~/.local/share/opencode-plugins/pr-da-branch.log`, via `lib/aviso.ts`. Com `FALHA` na mesma
branch, o PR exibido fica até o próximo ciclo; logo após uma troca de branch, o painel é limpo,
porque o PR na tela é de outra branch.

A mudança é de 2026-11-08. A rota até o `api.github.com` oscilava (TCP de 1–2 s, TLS de até
4,6 s, uma consulta do `gh` de 13,7 s), e o timeout antigo de 5 s, com toda falha virando `null`,
fazia o painel sumir mesmo com PR aberto. As regressões em `tests/pr-da-branch.test.ts` cobrem a
escolha da localização da sessão, a sincronização do VCS, o descarte de resposta atrasada e os
dois casos de `FALHA`.

Desde 2026-10-14 o `bin/conferir-config.sh` guarda essa decisão: a regra exige
`criarLog("pr-da-branch")` no `tui.tsx` e reprova qualquer ocorrência de `console.` no
arquivo, para que o diagnóstico não volte a ser escrito por cima da TUI. Duas armadilhas de
manutenção, ambas verificadas na leitura do script: a regra **não emite `ok` próprio** — foi
inserida logo acima do `ok` do bloco de posição da quota e conta no mesmo contador, de modo
que uma falha dela apaga a linha de `ok` da quota, que nada tem a ver com o painel de PR; e o
padrão proibido é o literal `console.`, então um comentário contendo essa string reprova o
commit igual a uma chamada real.

### 8.2 Proteção contra `tool_use.input` escalar

> **Histórico — desligado e removido em 2026-11-21**; veja a atualização no topo.

O plugin `local.normaliza-tool-input`, em `plugin/normaliza-tool-input.ts`, corrige uma corrida
observada no OpenCode 2.0.28. Enquanto a entrada de uma ferramenta ainda recebe deltas, o banco
pode conter temporariamente `state.input` como string vazia. Se outro request for montado nesse
intervalo, a Anthropic responde `tool_use.input: Input should be an object` e interrompe o turno.

O hook `session.context` normaliza apenas o payload que seguirá para o provider: preserva objetos,
converte uma string que já contenha JSON objeto completo e usa `{}` para valor vazio, parcial,
array ou outro escalar. O histórico não é reescrito. A regressão está coberta por
`tests/normaliza-tool-input.test.ts`.

---

## 9. Ajustes exigidos pelo Qwen3.8 27B (`:8009`)

O 27B tem janela de 65.536 e `limit.input` 61.440, roda a ~5 tok/s de geração e paga ~2,9 s de
restauração de estado KV por ida ao servidor. Cada uma dessas três coisas gerou ajuste na
camada de plugins.

### 9.1 Sampler nos dois lados, e por que os guardas continuam necessários

No servidor (`ud4xl_args()` do `llama-launcher.sh`):

```bash
--alias   qwen3.8-27b \
--model ~/.ollama/imports/Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf \
--ctx-size 65536 --cache-ram 16384 --cache-type-k q4_0 --cache-type-v q4_0 \
--temp 0.8 --top-k 0 --top-p 1.0 --min-p 0.0 --presence-penalty 0 \
--repeat-penalty 1.0 --repeat-last-n 256 \
--port 8009
```

**Desde 2026-11-21 o servidor roda o adapter `opencode-adapted` com o sampler do card**, sem as
penalidades descritas abaixo. Desde 2026-11-22 o adapter vai **fundido** no GGUF, não por `--lora`:
o `--lora` em runtime tirava ~140 MiB de VRAM e jogava o compactor para CPU (guia do llama.cpp
seção 10.4.1; bateria de 30 execuções: 15/15 resolvidas contra 11/15 do base, mediana 47% do tempo). Elas foram re-medidas com o adapter antes de sair: o laço de `read`
repetido voltou em 4/12 gerações contra 5/12 do modelo base com elas
(`../replay-laco-lora-20261121*`, guia do llama.cpp seção 10.4). O texto a seguir registra o
modelo base, e continua valendo como roteiro se o laço reaparecer. No OpenCode 2.3.2 a temperatura
do agente não é enviada: vale a do servidor (`/slots` conferido em 2026-11-21).

No `opencode.jsonc`, os seis agentes do 27B (`build`, `dotnet`, `python`, `typescript`,
`general` e `explore`) usam `temperature: 0.7` e `top_p: 0.8`. A temperatura **vence** a do
servidor porque o OpenCode a envia na requisição; as penalidades ele não envia, então valem as do
servidor. Até 2026-09-30 os agentes mandavam **0.1**, e era essa a causa do laço de cópia
literal do 27B: replay do request real, no ponto exato da 1ª cópia, deu 8/8 cópias a 0.1 contra
0/8 a 0.7 (`../laco-27b-causa-20260929.md`).

`--repeat-last-n 256` não é número redondo: o turno que originou o laço de 2026-08-27 tinha ~91
tokens (73 da tool call + ~18 do resultado vazio), e a janela default de 64 não o alcançava.
Com 256 o turno anterior inteiro cai dentro da janela.

**As penalidades foram re-medidas com a temperatura certa (2026-10-01) e ficam.** Com temp 0.7
nos dois braços, tirá-las (presence 0.0, repeat 1.0) fez a próxima chamada voltar ao alvo do
ciclo em 10 de 12 gerações nos três pontos de origem dos guardas, contra 4 de 12 com elas. O
`grep` de 27/08 voltou 4 de 4 sem penalidade e 0 de 4 com. E a suspeita de que o
`--presence-penalty 1.5` estraga caminho não se confirmou: 0 caminhos inválidos nos dois braços,
em 6 pontos de reuso de caminho absoluto. Detalhe em `../laco-27b-causa-20260929.md`.

**Baixar só a presence também reprova** (tarde de 2026-10-01). A suspeita era que a presence 1.5
causasse a troca de português para inglês no meio de uma frase. Nos mesmos três pontos, temp 0.7,
repeat 1.05/256 mantidos: presence 1.5 voltou ao ciclo 1/12, 1.0 voltou 9/12 e 0.5 voltou 7/12
(`../replay-presence-20261001-*`). A deriva de idioma é rara (1 resposta em ~1.600) e o replay
mostrou que ela também nasce do contexto de sessão longa, então 1.5 fica, e o idioma é defendido
por instrução, não pelo sampler.
Essa instrução ficou fora de carga de 2026-10-13 a 2026-11-26 (seção 6.2). O sampler do card,
adotado em 2026-11-21, já não tem presence penalty.

**Temperatura certa não dispensa os guardas, e isso foi medido em 2026-10-01.** O replay nos três
incidentes de origem dos guardas, n=6 por célula, contou quantas vezes a próxima chamada voltava
ao mesmo alvo:

| Incidente | temp 0.1 | temp 0.7 |
|---|---|---|
| 27/08, `grep` repetido 45×: origem do `guarda-laco-tool` | 6/6 | 1/6 |
| 30/09, ciclo de 3 scripts, travado pelos dois guardas | 6/6 | **5/6** |
| 29/09, ciclo de 3 alvos: origem do `guarda-ciclo` | 6/6 | 2/6 |

A 0.7 o modelo sai da maioria dos pontos fixos, mas um ciclo que **já se formou** no contexto
sobrevive. É por isso que `guarda-laco-tool.ts` e `guarda-ciclo.ts` ficam.

### 9.2 O nome do modelo está escrito nos plugins

Trocar a tag do 27B exige editar, no mínimo:

| Lugar | Chave |
|---|---|
| `llama-launcher.sh`, `ud4xl_args()` | `--alias qwen3.8-27b` |
| `opencode.jsonc` | `provider.llamacpp.models.qwen3.8-27b` |
| `plugin/llama-launcher.ts` | `const MODELO = "qwen3.8-27b"` |

### 9.3 Saída de ferramenta: corte em 6.000 bytes com caminho de recuperação

```jsonc
"tool_output": { "max_bytes": 6000 }
```

Sozinho, esse corte entrega ao modelo **só a cauda** da saída, e o modelo tende a repetir o
comando achando que pegou pouco. O `guarda-laco-tool.ts` fecha o buraco: grava a saída completa
em `~/.local/share/opencode/tool-output/<id>`, anexa o caminho ao resultado e diz explicitamente
que repetir o comando devolve o mesmo corte.

Efeito prático na operação: a resposta a uma saída truncada é `read` com offset/limit ou `grep`
no arquivo salvo — nunca reexecutar.

### 9.4 Disciplina de leitura e de painel

Dois plugins foram criados porque a instrução no `AGENTS.md` foi medida e **não** bastou para
este modelo:

- `guarda-leitura-sem-achado.ts` **recusava** o segundo `read` grande sem achado escrito, por
  causa do corte de 2.000 chars da compactação. Foi desligado em 2026-09-30 porque induzia o
  laço de cópia (seção 6.5).
- `lista-estagnada.ts` injeta a lista de tarefas renderizada no resultado das ferramentas. O
  modelo escrevia o plano uma vez e nunca mais voltava. De 2026-09-27 a 2026-10-01 ele também
  cobrava a lista em `session.idle`; essa cobrança foi desligada (seção 6.9), e o último item
  pode voltar a ficar aberto no painel quando o turno termina.

### 9.5 Agrupamento de chamadas

Cada ida ao servidor custa ~2,7 s fixos, cheguem 5 tokens novos ou 500 (medido em 75 turnos).
Nenhum plugin força agrupamento — isso é regra de `AGENTS.md` —, mas os guardas **contam** as
chamadas, e o limiar `TETO = 7` do `lista-estagnada` foi calibrado supondo turnos agrupados. Uma sessão que faz nove
chamadas encadeadas por turno aciona os avisos mais cedo do que a calibração previa.

---

## 10. Ajustes exigidos pelo Qwen3.5 9B de compactação (`:8010`)

> **Contrato da v2 (atualizado em 2026-10-15):** não existe mais `agent.compaction.model`.
> O hook `compaction` preenche `result` com uma geração dedicada para os modelos pagos:
> Haiku 5.5 para Opus 5.6 e Luna `low` para Terra. Qwen3.8 continua nos hooks de redirecionamento
> ao provider `compactor` em `:8010`, executando o Qwen3.5 9B local. Os blocos de provider e
> agente abaixo descrevem o mecanismo anterior da v1.

O 9B resume a sessão quando ela passa de 40.960 tokens
(`limit.input − buffer` = 61.440 − 20.480; `buffer` é o nome canônico e vence o alias legado
`reserved 6144`). Ele **não** usa ferramenta.

**Entre 2026-09-30 e 2026-10-15 ele teve uma segunda tarefa: o `small_model`**, ou seja, o nome
de sessão e de projeto. Hoje o `small_model` é o Haiku 5.5, e a `:8010` só sobe quando uma
sessão Qwen3.8 realmente compacta.

### 10.1 O provider e o servidor

```jsonc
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
```

```bash
# compactor_args() do llama-launcher.sh
--alias qwen35-9b-q4km \
--temp 0.2 --top-p 0.8 \
--repeat-penalty 1.05 --repeat-last-n 256
```

`headerTimeout: false` era deliberado no caminho v1: perder a compactação na fila podia
deixar o resumo **vazio**. Na v2, trocar apenas a URL não comprova a herança dessa opção do
provider `compactor`; o ajuste de 23/10 não alterou o timeout do transporte.

`--temp 0.2` com `--presence-penalty 0.0` saiu de um fatorial 2×2 em 2026-09-11 (n=3 por
célula, payload p50 real): a temperatura baixa aprofunda a seção de arquivos do resumo
(621 → 1.118 chars), que é a que evita releitura, e nenhuma amostra copiou o resumo anterior.
Racional completo no `compactor_args()` do `llama-launcher.sh`. **Na v1**, a temperatura
vinha do servidor: o pedido não incluía o campo (conferido no binário 1.18.34). **Na v2
atual**, o plugin fixa `temperature: 0.2` no corpo HTTP, como descrito abaixo. Em 2026-10-01 a compactação que tinha devolvido o resumo
anterior byte a byte foi reenviada 4 vezes a 0.2 e 4 a 0.7: a cópia não se reproduziu em nenhuma,
e nada aponta o 0.2 como causa (`../laco-27b-causa-20260929.md`).

### 10.1.1 Contrato efetivo da compactação local na v2 (2026-10-23)

A identidade do evento continua `llamacpp/qwen3.8-27b`. O `model.request` garante a `:8010`
e redireciona a URL; o `http.request` modifica o corpo final, já com o template nativo:

| Parâmetro HTTP | Valor aplicado |
|---|---|
| `model` | `qwen35-9b-q4km` |
| `max_tokens` | `8192`; remove `max_completion_tokens` para evitar conflito |
| `temperature`, `top_p`, `top_k` | `0.2`, `0.8`, `20` |
| `presence_penalty`, `repeat_penalty`, `repeat_last_n` | `0`, `1.05`, `256` |
| `chat_template_kwargs.enable_thinking` | `false` |

Os hooks só aplicam essa política a compactações locais; turnos normais e compactações pagas
não recebem esses ajustes. O hook `compaction` desabilita ferramentas, limpa o envelope do
template e pede concisão sem sacrificar decisões, pendências, erros, arquivos, alterações
realizadas ou próximo passo. O teto de 8.192 permite terminar resumos extensos; não é uma
meta de tamanho nem foi reduzido para economizar tempo por truncamento.

`cortarParaCaber()` usa **40.960 tokens como alvo suave**. Encurta as maiores partes textuais
de mensagens `tool`, mantendo início e fim e pelo menos 2.000 caracteres originais por parte
candidata, além do marcador de corte. Preserva identificadores, metadados e partes não textuais,
inclusive quando `content` é um array. Não corta mensagens do usuário, assistente ou sistema,
nem argumentos de chamadas. O trecho intermediário removido pode conter informação relevante:
os testes verificam preservação estrutural, não equivalência semântica do resumo.

A janela permanece 65.536, com **57.344 de entrada + 8.192 de saída**. Se não alcançar o alvo
suave, mas ainda couber nesse teto real, o pedido segue. Prompts cujo JSON tenha menos de
20.480 caracteres dispensam a contagem remota; nos demais, o plugin usa `/apply-template` e
`/tokenize`. Falha na contagem necessária interrompe o despacho com erro sanitizado. Entrada
irredutível acima de 57.344 também é recusada; não corta o usuário nem publica corte parcial.

A telemetria no `~/.local/share/llama-launcher/plugin.log` contém `antes`, `depois`, `cortes`,
`contagem` (`dispensada`, `ok` ou `falhou`), `contagem_ms`, `alvo`, `teto` e `parametros`.
Não grava o texto da conversa. `contagem_ms` mede a preparação/contagem, não fila, prefill ou
geração; esses tempos devem ser correlacionados com o log do servidor.

**Sistema podado (2026-11-24).** O core junta na mensagem de sistema a instrução que o hook
`compaction` põe na frente **e** o prompt inteiro do agente (Code Mode, `AGENTS.md` global e do
repositório, regras de commit: 61.340 caracteres no pedido capturado), apesar de o molde da v2
dizer que essas instruções chegam ao próximo agente separadamente. `podarSistemaCompactacao()`
deixa só `INSTRUCAO_COMPACTACAO` + `INSTRUCAO_CONCISA_LOCAL` quando o sistema começa com elas;
outro sistema passa intacto. Replay do pedido real: entrada 38.377 → 21.121 tokens, geração
4,78 → 6,23 t/s, resumo novo e em português nos dois braços.

**Idioma no sistema podado (2026-11-26).** A poda também jogava fora todas as regras de português
do agente, e o molde nativo em inglês chega por último. Resultado: 9 de 217 resumos do 27B saíram
com o corpo em inglês (os títulos seguem o molde nos dois casos), e a sessão herdava o inglês. Um
deles foi `ses_de7bad11…`, inteira em inglês a partir do resumo. `SISTEMA_COMPACTACAO_LOCAL` agora
termina com `INSTRUCAO_IDIOMA_LOCAL`: conteúdo em português, títulos do molde mantidos, caminhos,
símbolos, comandos e erros literais. O `prepararCompactacaoV2` usa a mesma constante, então a poda
preserva a frase (regressão em `tests/compactor-tuning.test.ts`). Ainda falta medir isso num replay.

**Corpo final em disco.** O mesmo hook grava o corpo enviado ao 9B em
`~/.local/share/llama-launcher/ultima-compactacao.json`, modo `0600`, só o mais recente — ele
contém a conversa. Falha ao gravar não interrompe a compactação. Serve ao
`bin/bench-compactacao/replay-dump.py` (variantes `exato`, `reforco`, `sem-sistema`, `ambos`).

**Donos da sessão.** `registrarDono()` grava o `sessionID` do último pedido local `primary` em
`dono-27b` e o da última compactação local em `dono-compactor`, no mesmo diretório. Títulos e
modelos pagos não gravam. O `bin/prioridade-27b.sh` não pausa o 9B quando os dois coincidem
(guia do llama.cpp, seção 6). Desde 2026-12-22 ele também confere se o PID do pidfile é de um
`llama-server` antes de pausar ou retomar.

O launcher espera até seis segundos deliberados pela cauda do turno do 27B antes de escolher
threads; servidor ocupado não é reiniciado. Ativação, medições anteriores e limites da
validação estão na [seção 5.5 do guia do runtime](guia-opencode-llamacpp-ollama-local.md#55-ajustes-aplicados-em-2026-10-23-e-como-verificar).
O launcher foi recarregado em 23/10, com `args_stale: false` e PIDs dos modelos preservados.
O plugin atualizado precisa ser carregado por uma nova instância do OpenCode; sessões já
abertas não foram reiniciadas. **80 testes Bun**, checagem de tipos e testes shell passaram;
o ganho real de velocidade e a qualidade dos resumos ainda não foram medidos após a mudança.

### 10.2 O alias do compactador

| Lugar | Valor |
|---|---|
| `llama-launcher.sh`, `compactor_args()` | `--alias qwen35-9b-q4km` |
| `opencode.jsonc` | `provider.compactor.models.qwen35-9b-q4km` |
| `plugin/llama-launcher.ts`, `MODELO_COMP` | `const MODELO_COMP = "qwen35-9b-q4km"` |

O `bin/conferir-config.sh` reprova divergência, e roda no pre-commit. A guarda dele confere os
fragmentos pelo **padrão do nome** (`_CFG_*`): o modelo existe, o template bate com o
`opencode.jsonc`, o slot de compactação tem janela declarada. Fragmento novo com nome fora
desse padrão fica sem guarda.

### 10.3 Três plugins atuam sobre a compactação, e cada um num ponto diferente

| Plugin | Momento | O que faz |
|---|---|---|
| `llama-launcher.ts` | hooks `compaction`, `model.request` e `http.request` | garante que `:8010` está no ar **antes** do pedido; remove do corpo HTTP final o envelope literal `<template>…</template>` que o 9B copiava para a saída; desliga ferramentas; aplica o orçamento de entrada, concisão e parâmetros HTTP da seção 10.1.1; redireciona somente a compactação à `:8010` e chama `/reavaliar/compactor`, que sobe as threads de uma instância nascida `4/4` (guia do llama.cpp, 5.1). Em sessão paga, gera o resumo num modelo menor: `claude-agent/opus` → `claude-agent/haiku`, GPT-6.1 Terra e GPT-6.2 Sol → GPT-6 Luna `low` |
| `guarda-recontexto.ts` | evento `session.compacted` e `experimental.compaction.autocontinue` | conta compactações sem progresso em arquivo ou no `todowrite`; redireciona e, se o ciclo seguinte também não escrever, corta o auto-continue (seção 6.6) |
| `guarda-erro-persistente.ts` | `experimental.compaction.autocontinue` | conta em quantos ciclos cada assinatura de erro do `shell` apareceu; redireciona no 4º e corta o auto-continue se o erro voltar (seção 6.13) |

Até a migração para a v2 eram sete: `idioma-pt-br`, `resumo-com-conteudo`, `resumo-delta` e
`guarda-copia-resumo` eram plugins v1 e saíram (seções 6.2, 6.3, 6.8 e 6.12). O `idioma-pt-br`
voltou em 2026-11-26 só para o turno normal. O idioma do resumo local agora é pedido pelo
`llama-launcher.ts` (10.1.1).

O ramo do compactor no `chat.params` **precisa** vir antes da guarda do 27B; invertido, o
`return` da guarda descarta a compactação sem subir servidor nenhum, e o turno trava em
`connection refused em :8010` sem dizer por quê.

No OpenCode v2.0.28, o prompt nativo manda usar o formato mostrado dentro de
`<template>…</template>` e, na mesma frase, pede para não devolver essas tags. O 9B priorizou a
cópia do exemplo: 7/7 compactações medidas depois da migração de 2026-10-13 começaram e
terminaram com o envelope. A primeira correção tentou remover as linhas no hook `compaction`,
mas o core acrescenta o prompt nativo depois dele. O hook `http.request` agora atua sobre o
corpo final e remove apenas essas duas linhas quando o texto também contém `## Objective`,
`## Work State` e `## Next Move`; assim não altera uma conversa que apenas cite `<template>`.
A regressão está em `tests/guardas.test.ts`.

### 10.4 O que a camada de plugins NÃO conserta no 9B

A catraca de cópia é **diagnóstico**, não correção. Um resumo com 0,9 de herança — ou até 1,0,
se não for idêntico byte a byte — continua sendo aceito e gravado quanto ao critério de cópia;
o que muda é que o operador fica sabendo. Os outros eixos do `guarda-recontexto.ts` ainda podem
cortar o auto-continue. Mexer na posição do `<prior-summary>` dentro do prompt é a correção
candidata, e ela depende da bateria de medição — não de palpite. O `resumo-delta.ts` (6.12)
também não é correção da catraca: ele encurta a geração e torna a cópia barata e inequívoca
(delta sem linha nova), mas não faz o 9B aproveitar a conversa que ignorou.

Igualmente: `tool_output.max_bytes` **não** reduz o payload da compactação. O OpenCode já corta
cada resultado de ferramenta em 2.000 caracteres ao montar o pedido de resumo, independentemente
dessa chave. É por isso que o texto que o assistente escreve (que vai **inteiro**) vale mais que
a saída de ferramenta — e por que o `guarda-leitura-sem-achado.ts` existiu (desligado em 2026-09-30, seção 6.5).

---

## 11. Como os guardas não se atrapalham: um eixo por plugin

A regra de desenho, registrada no próprio `guarda-laco-tool.ts`: **eixos diferentes no mesmo
contador estragam os dois**. Daí quatro plugins em vez de um com quatro degraus.

| Plugin | Eixo | Unidade contada | Bloqueia? | Compactação zera? |
|---|---|---|---|---|
| `guarda-laco-tool.ts` | repetição sintática | chamada idêntica **e** saída idêntica, janela de 16 | sim, em `TRAVA = 4` | **sim** |
| `guarda-ciclo.ts` | ciclo de leitura | 3 alvos cobrindo 6 das últimas 8 leituras, em 15 min; ou a mesma volta de 2 a 8 leituras duas vezes seguidas, com a mesma saída, em 15 min | sim | concentração **não**, de propósito; volta repetida **sim** (e no pedido novo do operador) |
| `guarda-recontexto.ts` | ciclo de recontextualização | compactações sem escrita nem avanço de itens `completed` | não recusa ferramenta; redireciona e, no ciclo seguinte sem escrita, corta o auto-continue | — (é o próprio eixo) |
| `guarda-erro-persistente.ts` | erro recorrente apesar das edições | ciclos de compactação, desde o último pedido humano, em que a mesma assinatura de erro do `shell` apareceu | não recusa ferramenta; redireciona no 4º ciclo e, se o erro voltar, corta o auto-continue | **não**; o ciclo é a unidade (zera no pedido humano) |

Note o padrão: **quanto mais largo o eixo, menos o plugin bloqueia.** Repetição idêntica é
inequívoca e vale recusa. "Leu muito e não escreveu" tem falso positivo legítimo (pergunta de
verificação), e o guarda que olhava só isso (`guarda-sem-producao.ts`) saiu em 2026-10-01.

A coluna da direita é a lição de 2026-09-29, e é o que o `guarda-ciclo.ts` acrescentou ao
desenho: **o zeramento na compactação também é um eixo**, e escolhê-lo errado desarma o guarda
exatamente na sessão que mais precisa dele. No `guarda-laco-tool` zerar está certo, porque
reler depois de um corte de contexto é recuperação; no `guarda-ciclo` zerar estaria errado,
porque o ciclo que atravessa a compactação é o sinal. A volta repetida de 2026-10-08 zera,
porque trava já na segunda volta, e uma das duas pode ser a recuperação. O ciclo que atravessa um
corte só é pego se a sessão não compactar de novo em menos de 2p leituras; o laço sincronizado com
a compactação fica com o `guarda-recontexto` (seção 6.11).

Nenhum deles vê o outro. Um laço real costuma acionar dois ou três ao mesmo tempo, e é essa
coincidência — não a contagem de um só — que diz ao operador que a sessão acabou.

---

## 12. Operação, verificação e diagnóstico

Comandos canônicos da v2:

```bash
# inventário estruturado; deve listar os plugins locais da seção 3.0
opencode api plugin.list --param location.directory="$PWD"

# plugin comunitário de cota: versão carregada, patches e sondas OpenAI/Anthropic
opencode plugin list
python3 bin/patch-quota-perfil.py --conferir
npx --yes @slkiser/opencode-quota@6.3.0 status   # sem patch: mostra o login do banco
# na TUI: /quota e /quota_status (conta do perfil)

# type-check, regressões e guarda completa
cd ~/.config/opencode
bunx tsc --noEmit
bun test tests/guardas.test.ts tests/pr-da-branch.test.ts
bin/conferir-config.sh

# sessão claude-agent/* falhando: o `claude` do perfil está logado? (seção 7.5)
CLAUDE_CONFIG_DIR=~/.claude-work claude auth status
CLAUDE_CONFIG_DIR=~/.claude-personal claude auth status
# "anthropic/... is not available in this session's location": modelo antigo no model.json (7.5)
grep -o '"providerID":"[^"]*"' ~/.local/state/opencode/model.json

# cota com "[<rótulo>]: OpenAI API error 401": deve sobrar uma linha, com chatgpt-browser
# (seção 7.1); o methodID vem do JSON de value (a coluna method_id fica vazia), e os tokens
# que estão nesse JSON não são impressos
python3 -I - <<'EOF'
import sqlite3, json, os
db = os.path.expanduser("~/.local/share/opencode/opencode.db")
c = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
for cid, label, active, v in c.execute("select id, label, active, value from credential where integration_id='openai'"):
    print(cid, repr(label), "active=", active, json.loads(v).get("methodID"))
EOF
```

A seção **Todo** é a nativa: mostra o último `todowrite` concluído da sessão e fica oculta sem
itens. Se não aparecer, confira `experimental.todo` em `opencode debug config`.

O bloco seguinte permanece como histórico operacional da v1. Na v2, `debug config` lista
fontes; a configuração normalizada usada pela guarda vem de `/api/config` e passa por
`bin/config-resolvida-v2.py`.

```bash
# o que está carregado de fato, com os nomes resolvidos
# NUNCA por pipe: a resolvida passou dos 65.536 bytes do buffer e `| less` corta em silêncio
opencode debug config > /tmp/opencode-config.json && less /tmp/opencode-config.json

# só o tamanho, que é o que reprova no pre-commit
opencode debug config > /tmp/c.json && wc -c < /tmp/c.json

# type-check da camada de plugins (o que o pre-commit roda)
cd ~/.config/opencode && bun install && npx tsc --noEmit

# guarda da configuração: alias em cinco pontas, limites coerentes e
# fragmentos `_CFG_*` do wrapper; os patches do quota que ela confere são legado v1
~/.config/opencode/bin/conferir-config.sh

# política de concorrência do launcher: ocioso=10/20, ocupado=4/4, falha=4/4,
# vigia ativo=10/20; e o
# `vram_free_mib`, que só devolve número
bash ~/.config/opencode/tests/llama-launcher.test.sh

# vigia: mesma sessão no 27B e no compactor não pausa; PID reciclado não recebe sinal
bash ~/.config/opencode/tests/prioridade-27b.test.sh

# compactação em `Cannot connect to API`: o launcher disse "started", mas a :8010 subiu?
curl -s localhost:8010/health; tail -5 ~/.local/share/llama-launcher/llama-server-compactor.log

# perfil efetivo escolhido na última subida do compactador
journalctl --user -u llama-launcher.service | grep 'compactor threads' | tail
tr '\0' ' ' < /proc/$(cat ~/.local/share/llama-launcher/llama-server-compactor.pid)/cmdline

# plugin que deixou de carregar (a MESMA regra do pre-commit, sem depender de commit)
python3 ~/.config/opencode/bin/falhas-de-carga.py ~/.config/opencode ~/.config/opencode \
  ~/.local/share/opencode/log/opencode.log

# qualidade das compactações (resumo vazio, cópia, similaridade), últimos 7 dias
python3 ~/.config/opencode/checar-compactacao.py 7

# os plugins na ordem em que os hooks disparam (a do array `plugin` não vale)
opencode debug info | sed -n '/^plugins:/,$p'

# reproduzir o request exato de um ponto de sessão, em braços (fork, proxy e reenvio)
python3 ~/.config/opencode/bin/replay-sessao.py capturar --sessao ses_X --antes-de msg_Y --saida /tmp/req.json
python3 ~/.config/opencode/bin/replay-sessao.py rodar --req /tmp/req.json --saida /tmp/res.jsonl \
  --braco 'a:{"temperature":0.1}' --braco 'b:{"temperature":0.7}' --n 6

# o sampler que CHEGA ao servidor (o do agente vence o do launcher)
curl -s localhost:8009/slots | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["params"]["temperature"])'

# o que cada guarda viu
tail -f ~/.local/share/opencode-plugins/guarda-laco.log
tail -f ~/.local/share/opencode-plugins/guarda-recontexto.log
tail -f ~/.local/share/opencode-plugins/guarda-ciclo.log
tail -f ~/.local/share/opencode-plugins/guarda-erro-persistente.log   # nasce no 1º redirecionamento

# volta repetida travada; "trava 2" ou mais na mesma sessão = o modelo ignorou a recusa
grep 'volta de' ~/.local/share/opencode-plugins/guarda-ciclo.log

```

**Log ausente NÃO é prova de plugin não carregado**, e a distinção é o que motivou o vigia
horário. `criarLog` (`lib/aviso.ts:59`) só cria o arquivo na **primeira escrita**: em
2026-09-30 não havia `guarda-ciclo.log` no diretório porque o guarda nunca precisou agir, e
isso é indistinguível, no `ls`, de um plugin que não subiu. (O arquivo só apareceu às 20:25 UTC
desse dia, com a primeira trava.) Quem responde de fato é a marca:

```bash
ls ~/.local/share/opencode-plugins/.plugin-quebrado   # ausente = nada pendente
```

O `avisa-plugin-quebrado.timer` (de hora em hora, desde 2026-09-30) roda a mesma regra do
pre-commit contra o `opencode.log` e, havendo falha de carga, cria essa marca — que o
`bin/opencode` imprime na subida de **toda** sessão até o problema ser resolvido. Desde
2026-10-01 ele também marca o caso inverso: arquivo de `plugin/` ou `plugins/` que **carrega sem
estar declarado** (`bin/plugins-fora-da-lista.py`, a mesma regra do bloco (4e) do pre-commit,
que agora mora nesse script). Ele existe
porque o `conferir-config.sh` só roda no commit: o `guarda-ciclo.ts` passou dez horas sem
carregar em 2026-09-29, depois de uma atualização do OpenCode e sem commit nenhum no meio.

**Para plugin novo, durante o desenvolvimento**: escreva uma linha no log dele no corpo da
factory (fora dos hooks) e abra uma sessão. Se o arquivo não aparecer, o plugin não foi
carregado — e o motivo quase sempre é diretório errado (subpasta, ou `.tsx` no carregador de
servidor) ou erro de sintaxe, que o Bun engole na carga.

**Como desligar um plugin local**: tire o arquivo de `plugin/` ou `plugins/` (apague; o git guarda
a versão). Comentar a linha do `opencode.jsonc` não basta, por causa da carga automática do
diretório.

---

## 13. Armadilhas conhecidas

1. **Comentar a entrada no `opencode.jsonc` não desliga plugin local.** O nível de cima de
   `plugin/` **e de `plugins/`** é carregado inteiro. Tire o arquivo de lá (apague; o git guarda).
2. **Módulo de apoio dentro de `plugin/` vira plugin.** Coloque em `lib/` e importe com a
   extensão (`../lib/aviso.ts`).
3. **`console.*` em plugin suja o TUI permanentemente.** Use `criarLog`/`criarToast`. Trocar
   `error` por `log` não resolve — a causa é o write cru, não o nível.
4. **`output.prompt` no hook de compactação destrói o `<prior-summary>`.** Use
   `output.context`. A única exceção é o `resumo-delta.ts`, que lê o resumo anterior e o põe no
   próprio pedido (seções 6.3 e 6.12, armadilha 23).
5. **`agent.prompt` substitui o prompt do provider, não soma.** Regra nova entra pelo array
   `system`, via hook.
6. **O SDK instalado pode estar atrás do binário.** Campo que existe em produção pode faltar no
   tipo (`limit.input` é o caso conhecido). Cast estreito e comentado, nunca afrouxar o
   `strict`.
7. **A v2 não possui `agent.compaction.model`.** O hook `compaction` preenche `result` para
   Opus 5.6 → Haiku 5.5 e Terra → Luna `low`; para Qwen3.8 ele deixa o núcleo continuar e os
   hooks `model.request`/`http.request` redirecionam somente a compactação ao 9B local.
8. **Plugin de TUI em `plugin/` é rejeitado**, e plugin de servidor em `tui-plugins/` não
   carrega. São carregadores diferentes, com listas diferentes.
9. **Nome de modelo errado em plugin falha em silêncio.** O `MODELO`/`MODELO_COMP` do
   `llama-launcher.ts` não reclama quando não casa: o plugin simplesmente nunca age.
10. **Plugin de npm sem versão é reprovado no pre-commit**, e com `@latest` quebra sozinho um
    dia. Pine.
11. **`opencode debug config` por PIPE devolve saída TRUNCADA.** A config resolvida chegou a
    68.382 bytes em 2026-09-29 e o buffer de pipe do Linux é de 65.536: `| less`, `| jq` e
    `| grep` cortam no meio, sem erro e sem aviso — o JSON simplesmente termina onde o buffer
    acabou. Redirecione para arquivo (`> /tmp/c.json`) e leia de lá. O bloco (7) do
    `bin/conferir-config.sh` reprova o commit a partir de 65.536 bytes e avisa a partir de
    62 KiB; `CONFERIR_ORCAMENTO=1` dispensa a checagem quando o crescimento é deliberado, e o
    bloco (7b) confere que nenhum consumidor nosso lê `debug config` por pipe — hoje o único
    leitor é o próprio script, por arquivo temporário.

    Medição de 2026-10-01, para referência: **49.358 bytes** de resolvida no pre-commit, folga
    de 16.178 até o buffer (o `opencode.jsonc` no disco tem 103.096, dos quais a maior parte é
    comentário). O número foi tirado duas vezes: de dentro de uma sessão do OpenCode, com
    `OPENCODE_CONFIG_CONTENT` no ambiente (armadilha 20), e de fora dela, sem a variável. Os
    dois deram o mesmo valor.
12. **Mover prompt para `{file:...}` ou declarar o agente em `agents/*.md` NÃO encolhe a
    resolvida.** O `debug config` devolve o conteúdo já substituído: um arquivo de 1.040 bytes
    referenciado por `{file:}` voltou como 1.039 bytes de prompt (medido em 2026-09-29). Mover
    texto comum para o `AGENTS.md` global também não ajuda, e piora: ele entra no prefixo de
    TODA sessão, inclusive as que não têm a tool citada. Para reduzir a resolvida só existe
    escrever menos — e adensar prosa rende pouco, porque o texto já é denso (três prompts
    reescritos sem perder um número renderam 663 bytes, contra os 3.509 necessários).
13. **O `@slkiser/opencode-quota` não mostra porcentagem de assinatura em sessão local**, e
    isso é esperado: não há cota para `llamacpp`/`compactor`. A contagem de tokens da sessão
    pode continuar visível; ausência das janelas de 5 horas/semanal não é falha.
14. **`minIntervalMs` abaixo de 60 s não adianta e provoca 429** no `api/oauth/usage`, porque o
    Claude Code do mesmo perfil consulta o mesmo endpoint com a mesma credencial.
15. **`plugins/cbm-augment.ts` volta depois de removido** (e ele está removido desde
    2026-10-01; quando ele reaparece, o `avisa-plugin-quebrado.timer` marca na hora seguinte e o
    `conferir-config.sh` reprova o commit). Quem o escreve é
    `codebase-memory-mcp install/update`, que regrava todos os clientes detectados. O
    `uninstall` é **global** e levaria junto a skill, os três agentes e os hooks `cbm-*` do
    Claude Code e do Codex CLI, que esta máquina quer. Para tomar posse do arquivo, remova os
    marcadores `// codebase-memory-mcp:start` / `:end` — é a saída que o próprio cabeçalho
    gerado documenta. Editar dentro do bloco não sobrevive (commits anteriores).
16. **O `update` do cbm reescreve o `opencode.jsonc` inteiro e apaga os comentários dele.**
    Medido em 2026-09-27, no update para o 0.11.0 das 21:15: o arquivo voltou re-serializado
    como JSON puro, de 1.449 linhas / 119.275 bytes para 502 / 44.866, com as **952 linhas de
    comentário apagadas**. O conteúdo semântico ficou intacto — as 16 chaves de topo e todos
    os valores conferidos um a um contra o `HEAD`, zero divergência —, então o que morreu foi
    só a documentação, que é o que não se reconstrói de memória. As duas camadas que o próprio
    config descreve (remover a entrada duplicada; o filtro `"codebase-memory-mcp*": false`) não
    protegem contra isso: elas cuidam do registro, não do arquivo. Quem protege é o **`git`**,
    e é a razão prática de este diretório ser um repo: `git checkout -- opencode.jsonc`
    devolveu as 952 linhas. **Rode `git status` depois de todo `install`/`update` do cbm** — um
    diff de ~960 deleções com as 16 chaves de topo presentes é a assinatura desse estrago, não
    uma mudança sua.
17. **Os três agentes do instalador liberavam `permission` com nome de tool que não existe.**
    `agents/codebase-memory{,-scout,-auditor}.md` (e as cópias em
    `skills/codebase-memory/agents/`) traziam 11 chaves no padrão
    `codebase-memory-mcp_search_graph: allow`, nome nativo que não casa tool nenhuma desta
    máquina, porque aqui o servidor é registrado como `cbm`. Reapontadas para `cbm_*` em
    2026-09-27, junto com os prompts, que citavam `search_graph`/`trace_path`/`get_code_snippet`
    sem prefixo.

    **Mas a chave de `permission` no markdown é inerte, e não por causa do nome.** É ORDEM: a
    permissão vale pela ÚLTIMA regra que casa, e o `"*": deny` do próprio arquivo fica depois
    dos `allow` dele. Já tinha sido tentado e medido — config resolvida certa, tool ausente em
    execução. Quem religa os três de verdade é o bloco de 2026-09-16 do `bin/opencode`, que
    injeta as mesmas permissões por `OPENCODE_CONFIG_CONTENT`, e esse entra *depois* do
    markdown. O efeito está medido no `opencode.db`: antes dele o scout chamado por `task` não
    recebia `cbm_list_projects`, improvisava com `glob` e respondia "1 projeto" — são 25.

    O que tinha valor real na renomeação, então, era a **prosa**: instrução ao modelo para usar
    um nome de tool que não existe custa um `invalid` e um turno. Desde 2026-09-27 quem a mantém
    é o próprio wrapper, num bloco no fim do `bin/opencode`: um `grep -l` nos seis arquivos, e
    `perl` só quando há o que consertar — o dia do update. É idempotente, e a normalização
    automática foi conferida produzindo **diff zero** contra a renomeação feita à mão.

    O que a renomeação **não** faz é ligar tool: `permission` autoriza, o filtro `tools` expõe, e
    lá `cbm*: false` deixa passar só `cbm_search_code` e `cbm_list_projects`. As outras nove
    seguem fora do payload desses agentes. Ligá-las exigiria bloco `tools` nos markdowns,
    reabrindo os ~6.119 tokens de schema que o recorte da seção `tools` fechou.
18. **A cota Anthropic sem patch mostra a conta do login ativo do `opencode.db`, não a do
    perfil.** A tabela `credential` é uma só para `oc-claude-work` e `oc-claude-personal`, e a
    5.0.2 publicada lê dali. Até 2026-10-14 o `patch-quota-perfil.py --conferir` dava OK sem
    olhar a cópia carregada: ele só varria o layout v1 (`~/.cache/opencode/packages/`), e a
    chamada a ele tinha saído do `conferir-config.sh` na migração. Hoje ele cobre também
    `~/.cache/opencode/npm/` e volta a reprovar o commit quando um patch some. Dois lembretes:
    o `npx … status` continua sem patch e mostra o login do banco; e uma sessão aberta antes
    do patch segue com o módulo antigo até ser reiniciada. Detalhe na seção 7.1.2.
19. **Plugin pode deixar de carregar sem que ninguém mude nada, e o único rastro é uma linha no
    `opencode.log`.** Foi o que aconteceu com o `guarda-ciclo.ts` em 2026-09-29: dez horas fora
    do ar depois de uma atualização do OpenCode, sem commit no meio — e a checagem do
    `conferir-config.sh` só roda no commit. Desde 2026-09-30 o `avisa-plugin-quebrado.timer`
    fecha esse vão de hora em hora, e a marca
    `~/.local/share/opencode-plugins/.plugin-quebrado` faz o `bin/opencode` avisar na subida de
    toda sessão. Corolário: **ausência de log não é diagnóstico** (`criarLog` só cria o arquivo
    ao escrever) — consulte a marca, não o `ls`.
20. **`OPENCODE_CONFIG_CONTENT` herdado do ambiente vence os ramos gerais do wrapper**, e todo
    `opencode` aberto de **dentro** de uma sessão do OpenCode cai nesse caso. Os ramos que não
    podem mesclar imprimem uma linha por injeção perdida: `o
    mslearn NÃO será ligado pelo alias`, `a compactação do Qwen3.8 NÃO será redirecionada ao
    9B local`, `a compactação do GPT NÃO será redirecionada à Luna`, `o context7 NÃO será
    desligado`, `o registro
    duplicado codebase-memory-mcp NÃO será desligado`, `os subagentes do cbm NÃO serão
    religados ao grafo`. Exceção deliberada: o bloco final (`bin/opencode:1091`) sempre
    reconcilia as vias `typescript` e `python`, forçando `context7.enabled=true` e
    `mslearn.enabled=false`; é esse estado que aparece no sidebar de uma sessão nova. Trocar o
    agente pelo Tab não reinicia MCPs. Consequência prática: medição feita de dentro de uma
    sessão mede a configuração **daquela** sessão, não a do lançamento que se quer documentar.
    Rode do terminal.
21. **A temperatura do agente vence a do servidor, em silêncio.** O `--temp` do `llama-launcher.sh`
    só vale para cliente que não manda `temperature`. O OpenCode manda a do agente, e os agentes
    do 27B mandavam 0.1 até 2026-09-30, quase greedy, sem nenhum sinal na tela. O que estava no
    ar se confere no servidor: `curl -s localhost:8009/slots` mostra o `params` do request em
    curso. Na compactação local da v2, o plugin fixa `temperature: 0.2` no corpo final;
    não depende mais da ausência do campo para herdar o default do servidor (seção 10.1.1).
22. **No provider `openai-compatible`, a tool call executa ANTES de o texto do mesmo passo
    terminar.** O `tool-call` sai no meio do stream, assim que os argumentos viram JSON válido, e
    o `text-end` (que dispara `experimental.text.complete`) só sai no fim. Guarda que exige "texto
    antes da ferramenta" e lê esse hook recusa um modelo que obedeceu, e ensina o modelo a repetir
    o próprio texto. Foi o defeito do `guarda-leitura-sem-achado.ts` (seção 6.5).
23. **A ordem dos hooks não é a do array `plugin`.** É a da lista deduplicada que o
    `opencode debug info` imprime. O `resumo-delta.ts` tem de rodar **depois** do `idioma-pt-br` e
    do `resumo-com-conteudo`: ele define `output.prompt`, o binário passa a ignorar
    `output.context`, e o texto dos dois só chega ao 9B porque ele o copia para o pedido. Um
    plugin de compactação que rode depois dele perde o texto em silêncio. Conferir ali depois de
    qualquer mudança na lista.
24. **O texto devolvido pelo `experimental.text.complete` é o que vai para o banco**, inclusive na
    mensagem de compactação. Num resumo, ele é o histórico do 27B e o próximo `<prior-summary>`:
    hook que encurta esse texto apaga contexto. Por isso o `resumo-delta.ts` nunca grava o delta
    sozinho — sem confirmar a mensagem, não mescla, e sem merge, alarma.
25. **Compactação que falhou é refeita com o pai errado, e o resumo sai órfão.** No 1.18.35, a
    parte `compaction` de um pedido cuja resposta terminou em `error` continua pendente, e o
    próximo prompt (um "Continue", por exemplo) refaz a compactação com `parentID` igual a esse
    prompt. O `filterCompacted`, o `ey` do binário e o `resumoAnterior` só reconhecem resumo cujo
    pai tem a parte `compaction`. O órfão não corta o histórico do 27B nem vira `<prior-summary>`,
    e entra inteiro no histórico do pedido seguinte. Foi o `CÓPIA 100%` de 2026-10-08 (seções
    6.8 e 6.12). Para achar, no `opencode.db`: uma resposta com `summary: true` e `error`, e
    depois dela outra com `summary: true` cujo `parentID` aponta para uma mensagem de usuário sem
    parte `compaction`. O `resumo-delta.ts` cobre o pedido do 9B; o resto é do binário. Pelo
    código do 1.18.35 (não testado), depois de uma compactação com erro um `/compact` cria pedido
    novo, com a parte `compaction`, e o resumo sai com o pai certo; um "Continue" refaz o
    pendente com o pai errado.
26. **`shell` não existe dentro de `execute` no OpenCode 2.0.** Há duas superfícies distintas:
    a chamada nativa de nível superior `shell`, que executa comandos, e o sandbox JavaScript
    de Code Mode, exposto pela ferramenta `execute`. Dentro do sandbox só existem os caminhos
    que o catálogo daquele turno lista em `tools.*`; o host registra `shell` com
    `codemode: false`. Portanto `tools.shell`, `tools.execute.run_shell` e qualquer outro nome
    inferido para comando são inválidos. O erro típico é:

    ```text
    Unknown tool 'execute.run_shell'. Did you mean tools.opencode.session_move?
    Use search to find available tools.
    ```

    O incidente foi medido no banco da v2: oito chamadas inválidas, todas na mesma sessão
    `dotnet`/Qwen3.8 27B. Entre elas, o mesmo modelo chamava a ferramenta nativa `shell` com
    sucesso, o que elimina falha do terminal, do plugin ou do executável. A causa foi a
    inferência errada do modelo, reforçada pelas tentativas anteriores preservadas no
    histórico. O conserto está no `AGENTS.md` global: comando usa `shell` diretamente;
    `execute` fica para MCPs e outras ferramentas presentes no catálogo.

    Não desligue `execute` para mascarar o sintoma: no OpenCode 2 os MCPs que participam de
    Code Mode são agregados nessa superfície. Removê-la também remove o caminho normal para
    `cbm`, `mslearn` e os demais MCPs em Code Mode. Para validar, abra uma sessão descartável
    na mesma via e peça um `printf`; o evento deve registrar `tool: "shell"`, nunca
    `tool: "execute"`. Em 2026-10-13, a sonda nova devolveu `SHELL_OK`, e o fork da sessão
    contaminada devolveu `FORK_SHELL_OK`, ambos por `shell` direto.

27. **A credencial Anthropic migrada da v1 não passa pelo plugin.** Na migração para a v2
    (2026-10-11 23:59), o `auth.json` virou a credencial `cred_12e0d57b60015pPHUcYXyCQgad` no
    `opencode.db`, com `methodID: "oauth"` e sem `metadata`. O `opencode-claude-auth-v2`
    ignora essa credencial (seção 7.4), e o provider nativo envia o token gravado nela, sem ler o
    perfil e sem renovar. Esse token tinha vencido em 2026-10-12 03:22, e o perfil
    `~/.claude-personal` já tinha trocado o par de tokens desde então. Ninguém percebeu antes
    porque, entre a migração e a noite de 2026-10-13, todas as sessões rodaram em `llamacpp`.
    As três primeiras sessões `anthropic/*`, às 22:08, 00:03 e 00:38 (horário local), no agente
    `dotnet`, terminaram em `Failed to drain Session` com:

    ```text
    AI.Error.Authentication: OAuth access token has been revoked.
    ```

    O sintoma no banco é `idle_outcome: "failed"` com zero token de entrada e de saída, porque o
    primeiro request já é recusado. Trocar o modelo, reiniciar o service ou renovar o perfil não
    resolve, porque nenhum desses passos muda a credencial ativa. A correção é reimportar com
    `opencode auth login anthropic --method claude-code`. Depois disso, o token da credencial
    ativa coincide com o do `.credentials.json` do perfil, e as rotações seguintes passam a ser
    acompanhadas pelo plugin.

28. **O `garantirCompactor` desiste em silêncio, e o turno paga quando o servidor está mudo em
    vez de ausente.** Passados os 120 s de espera pelo `/health` da `:8010`, o
    `garantirCompactor` **deixa a requisição seguir** — por desenho, documentado em 6.1: o erro
    do provider (`Cannot connect to API`) é mais legível que um erro inventado pelo plugin.
    Isso só funciona porque a porta fechada **recusa** a conexão. Em 2026-10-24 um
    `llama-server` com o teardown em deadlock quebrou a premissa: LISTEN fechado, socket ESTAB
    do cliente ainda aberto e `fetch` do provider sem timeout de requisição — o turno ficou
    **preso por 11 min**, sem erro e sem resposta, até intervenção manual. A correção foi feita
    no launcher, para que servidor mudo deixe de existir (armadilha 15 e seção 6.1 do
    [guia do llama.cpp](guia-opencode-llamacpp-ollama-local.md)). **O plugin continua sem
    timeout de requisição**, então essa classe de falha volta a prender o turno se reaparecer
    por outro caminho; diante de compactação sem erro e sem resposta, confira
    `ss -ltnp | grep 8010` antes de suspeitar do plugin.

29. **Na v2, `bash` virou `shell`, e guarda que filtra por nome de ferramenta deixa de ver as
    chamadas.** Desde a migração de 2026-10-12, a ferramenta de terminal se chama `shell`, e o
    banco registra a mensagem de sistema "The `bash` tool is now `shell`". Os conjuntos
    `LEITURA` do `guarda-ciclo` e do `guarda-recontexto` listavam só `bash`. Nada falhou nem
    produziu aviso: os dois guardas carregavam e passavam nos testes, cujos fixtures também
    usavam `bash`. Só deixaram de contar a maior parte das leituras do 27B. O `guarda-ciclo`
    ficou 16 dias sem travar nada (seção 6.11). Ao escrever ou revisar um guarda, confira os
    nomes reais no banco, e não os da documentação:
    `select data from session_message where type='assistant'` e contagem de `content[].name`.
    Os dois nomes ficam nos conjuntos (`bash` e `shell`), porque sessões migradas da v1 ainda
    trazem `bash`.

30. **Credencial OpenAI válida não garante cota, e credencial inativa ainda gera erro na barra.**
    Com `chatgpt-token-sharing`, o `wham/usage` responde 401 `rejected_by_access_enforcement`
    mesmo com token válido, porque ele tem `aud` da API e não traz `chatgpt_account_id` nem
    `chatgpt_plan_type`. Trocar para `chatgpt-browser` não basta: o plugin consulta também as
    inativas, e cada uma que falha continua a gerar `[<rótulo>]: OpenAI API error 401`. Remova a
    antiga com `opencode auth logout openai <credential-id>`. Se o logout der
    `UnexpectedStatus: 500`, veja o `log/opencode.log`: em 2026-11-08 a causa foi `database is
    locked`, com outra sessão escrevendo no banco, e bastou repetir o comando. Medição na seção
    7.1.

---

## 14. Sites oficiais

| Recurso | Endereço |
|---|---|
| OpenCode — documentação | https://opencode.ai/docs/ |
| OpenCode — API de plugin | https://opencode.ai/docs/plugins/ |
| Schema do `opencode.json` | https://opencode.ai/config.json |
| Schema do `cli.json` | https://opencode.ai/v2/cli.json |
| Schema legado do `tui.json` | https://opencode.ai/tui.json |
| `@opencode-ai/plugin` (npm) | https://www.npmjs.com/package/@opencode-ai/plugin |
| `@slkiser/opencode-quota` | https://www.npmjs.com/package/@slkiser/opencode-quota |
| `@slkiser/opencode-quota` — código e documentação | https://github.com/slkiser/opencode-quota |
| Bun — runtime que carrega os plugins | https://bun.sh/docs |
| OpenTUI / Solid | https://www.solidjs.com/docs/latest |

---

## Documentos irmãos

- `guia-opencode-llamacpp-ollama-local.md` — servidores, modelos, janelas e compactação.
- `../agents-md-decisoes.md` — o racional das regras de `AGENTS.md` que estes plugins fazem
  cumprir.
- `../catraca-compactacao-20260916.md` — a medição do corte de 2.000 chars que originou o
  `guarda-leitura-sem-achado.ts` (desligado em 2026-09-30).
- `../calibracao-modelos-locais.md` — o teto de confiança por versão de cada modelo local.
- `../laco-27b-causa-20260929.md` — a sessão de três voltas circulares que originou o
  `guarda-ciclo.ts` (seção 6.11), a causa do laço de cópia de 2026-09-30 (seção 6.5) e a volta
  de seis chamadas de 2026-10-08 que nenhum guarda travava.
- `../replay-volta-repetida-20261008.py` — o replay do `opencode.db` que mediu a volta repetida.

*Revisão de 2026-11-21: seções 2, 3, 4, 7.5, 8.0, 10.3 e 12 conferidas contra `opencode.jsonc`, `cli.json`,
`package.json`, `opencode plugin list`, `opencode auth list`, `bun test` (63 casos) e
`bin/conferir-config.sh` (código 0).*

*Conferido em 2026-10-03 contra: `wc -l` de `plugin/`, `plugins/`, `lib/`, `tui-plugins/` e
`plugin-desligado/`; `opencode --version` e o pin do `package.json`; as constantes e os hooks
de cada plugin ativo; as seções `plugin`, `mcp`, `tools`, `agent`, `small_model` e `provider` do
`opencode.jsonc`; `cli.json`; `tui.json`; `quota-toast.jsonc`; `package.json`; `tsconfig.json`;
`bin/conferir-config.sh` (código 0, rodado fora de sessão do OpenCode),
`tests/llama-launcher.test.sh` e os dois perfis reais em `/proc/<pid>/cmdline`; as mensagens de aviso do
`bin/opencode`; `ls ~/.cache/opencode/packages/`; `systemctl --user list-timers`; e
`ls ~/.local/share/opencode-plugins/`. As seções do `resumo-delta.ts` foram conferidas em
2026-10-07 contra: o `SessionProcessor` e o `SessionCompaction.process` do binário 1.18.35;
`opencode debug info`; `wc -l` dos arquivos novos; `tests/guardas.test.ts` (47 casos) e
`tests/test_checar_compactacao.py` (13); e `bin/conferir-config.sh` (código 0).*

*Complemento de 2026-10-13: a remoção guardada do envelope XML do prompt nativo da v2.0.28 foi
conferida por `tests/guardas.test.ts` (61 casos, 0 falhas), pelo type-check do TypeScript e por
`bin/conferir-config.sh` (código 0).*

*Complemento de 2026-10-14: o `@slkiser/opencode-quota` 5.0.2 foi conferido por
`opencode plugin list` e `opencode-quota status`; OpenAI e Anthropic responderam sem falhas,
com janelas de 5 horas e semanal e respectivos instantes de reset.*

*Complemento de 2026-10-14 (cota por perfil, commits anteriores): os patches (A),
(B), (H), (I) e (J) da v5 foram conferidos por `bin/patch-quota-perfil.py --conferir`. Os testes de
comportamento falham contra o `dist/` original e passam no patchado. Uma chamada real ao
provider com `CLAUDE_CONFIG_DIR=~/.claude-work` devolveu a conta work, com resets
diferentes dos da pessoal; o `npx … status`, no mesmo ambiente, devolveu os da pessoal.
`opencode plugin list` mostra `SOURCE @slkiser/opencode-quota@5.0.2`, e
`bin/conferir-config.sh` terminou com código 0, inclusive a checagem de pin, que antes do pin
reprovou o `@latest`. O (J) também foi aplicado às cópias `@5.0.2` e `@latest`; a regressão
confirma `[Claude Pro: conta@perfil]` na fonte compartilhada pela janela principal e pela
sidebar.*

*Complemento de 2026-10-24 (commit anterior): a recuperação do teardown travado está
implementada no `llama-launcher.sh`; o plugin continua sem timeout de requisição do provider.
A guarda `bin/conferir-config.sh`, o pre-commit e os testes de `tests/llama-launcher.test.sh`
terminaram com código 0. A suíte verifica que `still_running` impede um novo start e que
`killed` permite o reinício; são testes com mocks, sem nova reprodução do incidente ao vivo.*

As cópias de consulta deste guia são atualizadas por `bash bin/gerar-pdf-guias.sh` em
`~/Downloads/files/opencode/md/` e `~/Downloads/files/opencode/pdf/`. A cópia do arquivo
global `opencode.jsonc` e os limites desse retrato estão descritos em
[Cópias locais em Markdown, PDF e configuração](guia-opencode-llamacpp-ollama-local.md#cópias-locais-em-markdown-pdf-e-configuração).
