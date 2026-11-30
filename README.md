# opencode-config-public

Config, wrappers, plugins e **medições** do OpenCode desta máquina. O conteúdo é
`~/.config/opencode`; o repositório é a cópia versionada dele.

> **English summary.** Personal OpenCode setup for running local models (Qwen3.8 27B and a
> Qwen3.5 9B compaction model on llama.cpp, 8 GB GPU) next to hosted ones: a launcher that
> manages VRAM profiles, TypeScript plugins that catch agent loops and context waste, a
> wrapper that picks model and compaction slot per launch, and dated engineering notes with
> the measurements behind each setting. Docs and comments are in Brazilian Portuguese.
> The field report on the model setup (merged LoRA on an 8 GB GPU, measured on real tasks) is on
> [Hugging Face](https://huggingface.co/datasets/sergioorestes/qwen38-27b-opencode-lora-8gb-report).

> **Versão pública.** Publicada sem histórico e sem referência a outros repositórios.
> Ficaram de fora os dados brutos de sessões e o material dos plugins de autenticação por
> assinatura; alguns arquivos que os docs mencionam não existem aqui.
> Os servidores locais (llama.cpp, Ollama) não têm autenticação: mantenha-os em `127.0.0.1`.

## Por que existe

Os comentários deste repositório não são documentação de código — são **diário de
engenharia**. Cada número tem data, método e o incidente que o produziu: o truncamento
silencioso do Ollama a `num_ctx/2 + 2`, os perfis de VRAM do `llama-launcher`, o balde
de uma DLL nativa, a cadência do marcapasso, o custo do slot de
compactação. Nada disso está publicado em outro lugar, e refazer qualquer uma dessas
medições custa horas de máquina.

**Antes de mudar um valor, leia a nota do campo.** Ela já pode ter refutado a ideia —
foi o que aconteceu em 2026-08-29 com o `limit.input` do `qwen3.8-27b`, cujos "tokens
ociosos" eram a margem que absorve as saídas de ferramenta do turno.

**As notas do `opencode.jsonc` foram comprimidas.** Em 2026-09-02 ele foi de 3.021 para 376
linhas: 2.673 linhas de comentário saíram, e a versão anotada não faz parte desta publicação.
O porquê de cada campo está nos comentários que ficaram e nas notas datadas em `docs/`; o que
estiver em desacordo com o `opencode.jsonc` de hoje perdeu para o arquivo vivo.

## Guarda

`bin/conferir-config.sh` roda no pre-commit e confere o que falha em SILÊNCIO — config
que não resolve, slot de modelo inexistente, slot de compactação com janela menor que a
conversa, plugin que não compila e plugin que compila mas NÃO passa no type-check. O slot de compactação é conferido nas DUAS fontes em
que ele pode estar — o `opencode.jsonc` e o literal que o `bin/opencode` injeta —, porque
quando ele migrou de uma para a outra a checagem calou em vez de reprovar. Não confere
comportamento: as medições que sustentam as decisões daqui precisam de modelo no fio e não
cabem num hook.

`bin/guarda-publicacao.sh` é o hook `pre-push` deste clone
(`ln -sfn ../../bin/guarda-publicacao.sh .git/hooks/pre-push`): roda o gitleaks, uma denylist
local mantida FORA do repositório e a busca de SHAs do repositório de origem. O CI
`guarda-publico` repete o gitleaks e uma denylist curta guardada em secret.

`bin/avisa-versao-plugins.sh` olha o registro do npm uma vez por dia e escreve UMA linha por
versão nova de plugin PINADO — não atualiza nada. O pin (bloco 4c da guarda) protege contra
atualização automática e, pelo mesmo motivo, trava no defeito: é este aviso que diz quando vale
olhar.

**O `llama-proxy` foi aposentado em 2026-09-03, e vale o registro de por quê.** Ele era
`linked` e parado enquanto o `ollama-proxy` (porta 4000) seguia habilitado e ativo, e a
assimetria não era descuido de `enable`: o `llama_proxy.py` falava com o slot `qwen-coder` em
`:8010` (`LLAMA_BASE_URL`, `LAUNCHER_SLOT`), e esse endpoint **foi removido do
`llama-launcher.sh` em 2026-08-04** — o modelo por trás dele já estava quebrado desde 19/07,
quando o 14B saiu do Ollama e o blob foi coletado. O launcher hoje só publica `ud4xl` em
`:8009`; subir aquela unit dava 404 no launcher e nada em 8010. Ela tinha entrado no git em
02/09 junto com o proxy que funciona, e a receita de restauração a listava como se fosse par do
outro. Saíram unit, script e symlinks.

O caminho Anthropic → local continua existindo pelo `ollama-proxy`. Ele não é referenciado por
arquivo de config nenhum: é usado à mão, com `ANTHROPIC_BASE_URL=http://localhost:4000` na
frente do `claude`.

O type-check é o bloco mais novo (03/09) e existe porque `bun build` APAGA tipo sem conferir:
com `event:` trocado por `eventoErrado:` num plugin — gancho que o OpenCode nunca chama — o
build sai limpo e a guarda dizia "plugins compilam" com o plugin morto dentro. Por isso o
`package.json` e o `bun.lock` passaram a ser versionados e o `bun install` entrou na receita
acima: sem os tipos do SDK, aquele bloco não confere nada, e a guarda reprova em vez de calar.

`bin/repos-aderentes.sh` é a fonte única das duas listas de repositórios (quem RECEBE um
config compartilhado, e quem é CONFERIDO). As listas vêm de um arquivo local não versionado,
`repos-aderentes.local.sh`; o formato está no próprio script.

## Restaurar numa máquina nova

O repositório é a origem dos symlinks e units abaixo. Clonar não basta:

```sh
git clone git@github.com:sergioorestes/opencode-config-public.git ~/.config/opencode
cd ~/.config/opencode && bun install   # tipos do SDK; sem isso a guarda reprova o type-check

# wrappers (o PATH precisa ter ~/.local/bin ANTES do ~/.bun/bin — ver ~/.bashrc)
ln -sfn ~/.config/opencode/bin/opencode  ~/.local/bin/opencode
ln -sfn ~/.config/opencode/bin/code      ~/.local/bin/code

# launcher do llama.cpp (a unit aponta para o caminho do symlink)
sudo ln -sfn ~/.config/opencode/llama-launcher.sh /opt/llama.cpp/llama-launcher.sh

# units de usuário
ln -sfn ~/.config/opencode/systemd/guarda-wrappers.service ~/.config/systemd/user/
ln -sfn ~/.config/opencode/systemd/guarda-wrappers.timer   ~/.config/systemd/user/
ln -sfn ~/.config/opencode/systemd/llama-launcher.service  ~/.config/systemd/user/
ln -sfn ~/.config/opencode/systemd/reaper-compactor.service ~/.config/systemd/user/
ln -sfn ~/.config/opencode/systemd/reaper-compactor.timer   ~/.config/systemd/user/
for u in veredito-compactacao avisa-plugin-quebrado avisa-compactacao manutencao-opencode; do
  ln -sfn ~/.config/opencode/systemd/$u.service ~/.config/systemd/user/
  ln -sfn ~/.config/opencode/systemd/$u.timer   ~/.config/systemd/user/
done

# aviso de versão nova dos plugins pinados (o pin protege e, por isso, também trava)
ln -sfn ~/.config/opencode/systemd/avisa-versao-plugins.service ~/.config/systemd/user/
ln -sfn ~/.config/opencode/systemd/avisa-versao-plugins.timer   ~/.config/systemd/user/

systemctl --user daemon-reload
systemctl --user enable --now guarda-wrappers.timer
systemctl --user enable --now llama-launcher.service reaper-compactor.timer
systemctl --user enable --now veredito-compactacao.timer avisa-plugin-quebrado.timer \
  avisa-compactacao.timer manutencao-opencode.timer
systemctl --user enable --now avisa-versao-plugins.timer

./bin/conferir-config.sh            # tem de sair 0
./bin/conferir-config.sh --instalar-hooks
```

## O que NÃO está aqui

Credencial nenhuma — varrido com `gitleaks` antes da publicação. Credenciais de provider
ficam fora da árvore (`~/.local/share/opencode/auth.json` e os diretórios de perfil do
`claude` CLI), e nenhuma é versionada.
Os `apiKey` que aparecem no `opencode.jsonc` são os literais `"llamacpp"` e `"compactor"`,
exigidos pelo SDK e ignorados pelos servidores locais.

## Licença

MIT — ver [`LICENSE`](LICENSE). A skill e os agentes `codebase-memory` (`skills/codebase-memory/`,
`agents/codebase-memory*.md`) acompanham o [codebase-memory-mcp](https://github.com/DeusData/codebase-memory-mcp)
e seguem a licença daquele projeto.
O `qwen35-compactor.jinja` é derivado do chat template do Qwen3.5 9B
([Qwen/Qwen3.5-9B](https://huggingface.co/Qwen/Qwen3.5-9B), via o GGUF da unsloth), distribuído
sob a [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0); o arquivo derivado
segue essa licença, com as alterações descritas no `llama-launcher.sh`.
