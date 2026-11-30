import { Plugin } from "@opencode/plugin"

// O pacote é declarado no `cli.json`, que também chega ao host de servidor. Esta superfície
// mínima mantém o pacote válido sem adicionar hooks, ferramentas ou efeitos no servidor.
export default Plugin.define({
  id: "local.pr-da-branch",
  setup() {},
})
