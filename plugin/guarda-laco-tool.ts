import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"
import { criarLog, criarToast } from "../lib/aviso.ts"

// Quebra o laço em que o modelo repete a MESMA chamada de ferramenta com o MESMO resultado.
//
// O INCIDENTE QUE ORIGINOU ISTO (2026-08-27, sessão `ses_fbba322b1ffe…`,
// agente `dotnet`, `llamacpp/qwen3.8-27b`): o modelo emitiu 45 vezes seguidas o mesmo
// `bash` — um `grep` auto-contraditório cuja saída era sempre `"---\n"` com exit 1 —, a
// ~27 s por iteração. Nada no sistema contava: o `step-finish` fecha com
// `reason: "tool-calls"` e o OpenCode reentra no laço para sempre. Quem parou foi o
// operador, com dois Esc, 20 minutos depois.
//
// A CAUSA daquele caso foi corrigida nas duas pontas (`temperature 0 → 0.1` nos agentes do
// `qwen3.8-27b` e `--repeat-penalty 1.05 --repeat-last-n 256` no `llama-launcher.sh`), mas
// as duas são correções de PROBABILIDADE: elas tornam o ponto fixo de decodificação
// improvável, não impossível. Este plugin é a defesa que sobra de pé no dia em que alguém
// devolver a temperatura a 0, trocar de modelo ou apontar um agente para outro servidor —
// ele não sabe nada sobre sampler.
//
// NÃO É O MESMO BUG do laço de COMPACTAÇÃO (`docs/calibracao-modelos-locais.md`, seção de
// 2026-08-26, issues `anomalyco/opencode#15533` e `#27924`). Lá o que se repete é o RESUMO,
// dentro do mecanismo de compactação, e nenhuma tool call passa por aqui. Este guarda é
// para o laço de TOOL do turno normal. As duas issues seguem abertas upstream; esta é uma
// mitigação local, não a correção delas.
//
// O CRITÉRIO É "chamada idêntica E saída idêntica", nunca só a chamada. Repetir comando é
// legítimo o tempo todo — `dotnet build` depois de cada edição é o caso óbvio —, e nesses
// casos a SAÍDA muda (ou há outras ferramentas no meio, e a janela abaixo dilui a
// contagem). Chamada idêntica com saída idêntica é a única forma que não carrega informação
// nenhuma: o modelo pagou 27 s para reler algo que já estava no contexto dele.
//
// POR QUE O `doom_loop` NATIVO NÃO COBRE ISTO — conferido no binário 1.18.23 e nos dados.
// O OpenCode TEM um detector próprio: a permissão `doom_loop` (default `ask`, visível em
// `opencode debug agent <nome>`; no TUI ela abre "Continue after repeated failures"). Ele
// não disparou nas 45 repetições, e o motivo é o ESCOPO. O trecho que decide é:
//
//   E = parts(assistantMessage.id).slice(-3)
//   if (E.length !== 3 || !E.every(p => p.type==="tool" && p.tool===nome &&
//                                       JSON.stringify(p.state.input) === JSON.stringify(args))) return
//
// Ou seja: as três últimas parts DE UMA MESMA MENSAGEM do assistente têm de ser a mesma
// ferramenta com o mesmo input. É o caso do modelo que emite três chamadas idênticas NUM
// TURNO SÓ. No laço de 27/08 cada repetição foi uma MENSAGEM SEPARADA com UMA tool call —
// contado no `opencode.db`, todas as mensagens do fim do laço têm `tool_parts=1`. Com uma
// part por mensagem, `E.length !== 3` e a função volta na primeira linha, sempre.
//
// Este plugin é o eixo que falta: o nativo olha DENTRO da mensagem, este olha ATRAVÉS das
// mensagens da sessão. Os dois são complementares — não desligue o `doom_loop` por causa
// deste arquivo. Detalhe que importa em script: `ask` em `opencode run` é AUTO-REJEITADO
// (mesma armadilha do `external_directory` que o `calibracao-modelos-locais.md` registra).
//
// JANELA, e não "consecutivas": contar só repetição consecutiva perderia o laço A→B→A→B,
// que é o mesmo defeito com dois comandos. A janela de MAX_JANELA chamadas por sessão
// resolve os dois, e é o que impede o falso positivo do build: entre dois builds legítimos
// há `edit`/`read`, que ocupam a janela e mantêm a contagem baixa.

// ── O EIXO QUE ESTE GUARDA NÃO COBRE — MEDIDO EM 2026-09-04 ──────────────────
// Ele FUNCIONOU e mesmo assim o laço seguiu. Sessão `ses_f93695211ffe…`,
// agente `typescript`, `llamacpp/qwen3.8-27b`: 15 avisos e 5 travas entre 13:42Z e
// 14:50Z, com a frequência SUBINDO (1, 2, 2, 3, 7 avisos por faixa de 15 min). Cada
// recusa fez o que promete. A sessão chegou ao passo 193 assim mesmo:
//
//     2h de relógio, 244 passos, 499 chamadas de ferramenta, nenhuma resposta produzida.
//     24x read src/routes/series.ts | 16x serieSubscriber/index.ts | 41x bash `head`
//     8 compactações.
//
// CORREÇÃO DO MESMO DIA: esta nota dizia "429 chamadas, ZERO `edit`/`write`", e a ausência
// de escrita NÃO era sintoma. O enunciado da sessão era "Verifique se a Fase 3 do Feed Alfa
// está totalmente implementada" — pergunta de verificação, em que não escrever é o certo.
// O laço era real; quem o prova é o resto da lista acima, não a falta de edição. O detalhe
// está no `guarda-sem-producao.ts`, cuja justificativa foi a mais atingida pelo erro.
//
// POR QUE A RECUSA NÃO RESOLVE: o critério daqui é SINTÁTICO — chamada idêntica e saída
// idêntica. O laço de 27/08, que originou este arquivo, era um ponto fixo de decodificação
// e casa perfeitamente. O de 04/09 é SEMÂNTICO: o modelo relê os mesmos arquivos com
// comandos VARIADOS. Travada uma chamada, ele muda um caractere no `grep`, a saída passa a
// diferir, o digest muda e o contador zera. Este guarda quebra a repetição literal; não
// quebra o hábito de reler. E não há degrau acima de "recuso esta chamada": nada soma
// travas por sessão, e nada olha o sinal que DEFINE o laço de hoje, que é produção zero.
//
// O SINAL QUE FALTA é barato: `edit`/`write` por sessão contra volume de leitura. Às 14:00Z
// já eram ~100 chamadas sem uma escrita. A ressalva que impede copiar o desenho daqui: 
// sessão de PERGUNTA legitimamente não escreve (o `explore`, e o próprio `typescript` em
// revisão), então esse detector avisa, não trava — não tem critério objetivo como este.
// CONSTRUÍDO no mesmo dia: `guarda-sem-producao.ts`, plugin NOVO e não mais um degrau aqui
// — misturar os dois eixos no mesmo contador estraga os dois. Ele avisa em 150 leituras sem
// escrita (valor MEDIDO contra as 113 sessões do log, não escolhido no olho: 40 avisaria em
// 57% delas) e nunca trava. A sessão deste incidente teria sido avisada no passo ~64, ~23
// min, contra a 1h40 que o operador levou. A derivação do número está lá.
//
// ►► ONDE OLHAR, porque isto já custou um diagnóstico errado: a atuação deste plugin NÃO
//    aparece em `~/.local/share/opencode/log/opencode.log`. Ela vai para
//    `~/.local/share/opencode-plugins/guarda-laco.log`, o diretório neutro do `aviso.ts`
//    (o motivo está na nota do `criarLog` logo abaixo). Em 04/09 alguém procurou no log do
//    OpenCode, não achou nada e concluiu que o guarda estava inerte — ele tinha travado
//    cinco vezes. ◄◄

// Contagem em que cada degrau age. Medidos contra o incidente: a 3ª repetição chega em
// ~80 s (o suficiente para não disparar em soluço), e o teto ORIGINAL de 8 cortava os 20 min
// em ~3.
//
// O TETO DESCEU DE 8 PARA 2 EM 2026-09-01, a pedido do operador (passou por 3 no caminho), e
// SUBIU PARA 4 EM 2026-09-06, quando os dois degraus foram SEPARADOS. Com `AVISA == TRAVA == 2`
// não existia degrau entre "cuidado" e "recusado": a mesma contagem que avisa já recusava, e o
// modelo nunca ganhava um turno para se corrigir antes do bloqueio. Medido na sessão
// `ses_f8d6bd836ffe…` (agente `typescript`, `llamacpp/qwen3.8-27b`, 05→06/09), em
// que 19 voltas de veto seguido não produziram mudança de rumo nenhuma.
// Hoje: a 1ª roda; a 2ª, a 3ª e a 4ª rodam JÁ COM A ADVERTÊNCIA colada no resultado; a 5ª é
// recusada.
//
// OS DOIS DEGRAUS ANDAM JUNTOS, e isto não é simetria estética — é o que mantém o aviso VIVO.
// O `after` só avisa quando a chamada EXECUTA, e a recusa do `before` impede a execução de
// número `TRAVA + 1`; logo, `AVISA > TRAVA` é código morto: o contador nunca alcança o degrau
// do aviso porque a chamada que o alcançaria não roda. `AVISA == TRAVA` é legal mas é o caso
// degenerado de 01/09: recusa sem advertência anterior. Ao mexer num, confira o outro — a regra
// que o `conferir-config.sh` impõe é `AVISA <= TRAVA`, e a que a experiência impõe é
// `AVISA < TRAVA`.
//
// CUIDADO COM O OFF-BY-ONE, que só ficou visível com o teto baixo: a recusa mora no
// `tool.execute.before` e compara com o que JÁ FOI EXECUTADO, então `TRAVA` chamadas rodam e
// a de número `TRAVA + 1` é a recusada. As duas mensagens diziam "a ${TRAVA}ª é recusada" e
// isso era inofensivo em 8 (ninguém confere) mas vira contradição em teto baixo: o aviso é
// colado no resultado da chamada que acabou de rodar. Hoje elas dizem `TRAVA + 1`.
//
// O QUE ISTO ARRISCA, e onde está a alavanca: repetição LEGÍTIMA de 5 chamadas idênticas
// dentro da janela de 16 passa a ser recusada — margem de três repetições desde 06/09. Na
// prática o digest é da SAÍDA, e saída de build/teste carrega tempo decorrido — raramente
// byte-idêntica —, mas comando de estado (`git status` limpo, `grep` sem casamento) é idêntico
// por natureza. Se começar a atrapalhar, o parâmetro a mexer é `MAX_JANELA`, não o teto: janela
// menor esquece mais rápido.
const AVISA = 2   // acrescenta um aviso ao RESULTADO da ferramenta — o modelo lê e decide
const TRAVA = 4   // recusa a execução da PRÓXIMA — o modelo lê o erro e muda de rumo
const MAX_JANELA = 16

// TERCEIRO DEGRAU, criado em 2026-09-06: quantos vetos CONSECUTIVOS a sessão aguenta antes de
// ser abortada. Existe porque a recusa do `before` DEVOLVE O TURNO — o modelo recebe o erro,
// emite outra chamada e o laço continua com o guarda "funcionando". Na sessão citada acima
// foram 19 voltas assim, com o operador ausente. Um modelo que ignorou três recusas seguidas
// não vai mudar de rumo na quarta: a saída útil é PARAR e chamar o operador.
//
// O contador é de vetos CONSECUTIVOS: qualquer ferramenta que EXECUTE (ou seja, que chegue ao
// `tool.execute.after`) zera. Só encadeamento puro de recusas chega ao teto.
const VETOS_ATE_PARAR = 3

type Registro = { chave: string; saida: string; quando: number }

const historico = new Map<string, Registro[]>()

// Vetos CONSECUTIVOS por sessão (ver `VETOS_ATE_PARAR`). Vive fora do `historico` de propósito:
// a compactação zera os dois, mas uma execução bem-sucedida zera SÓ este.
const vetos = new Map<string, number>()

// Dose do toast de AVISO, uma vez por sessão (o porquê está no bloco do `mostrar`, lá embaixo).
// MORAVA NO CLOSURE do plugin até 2026-09-06 e subiu para cá por um motivo só: poda. O
// `historico` esquece a sessão mais antiga acima de 32, e estes dois cresciam sem teto — num
// processo longo (o do incidente ficou 9h41 de pé) o Map/Set acumula uma entrada por sessão
// para sempre. Agora os três são podados juntos, em `janela()`.
const avisadas = new Set<string>()

// NÃO USE `console.*` AQUI — o Bun pinta `console.error` de vermelho e o write cru no fd 2
// não passa pelo shadow buffer do OpenTUI, então a linha fica PRESA na tela até uma
// repintura total; `console.log` não salva, porque o entulho vem do write cru, não do
// nível. A medição está no `../lib/aviso.ts`, de onde vêm as duas superfícies daqui.
//
// `~/.local/share/opencode-plugins/guarda-laco.log` é o diretório NEUTRO do `aviso.ts` (não
// o `~/.local/share/opencode/log/`, que é do OpenCode e é podado). Este plugin não tem par
// natural de leitura, ao contrário do `llama-launcher.ts`, então fica no neutro mesmo.
const log = criarLog("guarda-laco")

// Hash barato e estável. Não precisa ser criptográfico — só distinguir chamadas.
function digest(texto: string): string {
  let h1 = 0x811c9dc5, h2 = 0x01000193
  for (let i = 0; i < texto.length; i++) {
    const c = texto.charCodeAt(i)
    h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0
    h2 = Math.imul(h2 + c, 0x85ebca6b) >>> 0
  }
  return `${h1.toString(36)}${h2.toString(36)}`
}

// A chave inclui os ARGUMENTOS porque `bash` com comandos diferentes não é repetição, e
// `read` do mesmo arquivo é. `JSON.stringify` de args pode ser grande (um `write` carrega o
// arquivo inteiro) — daí o hash em vez do texto.
function chaveDe(tool: string, args: unknown): string {
  let s = ""
  try {
    s = JSON.stringify(args ?? {})
  } catch {
    s = String(args)
  }
  return `${tool}:${digest(s)}`
}

function janela(sessionID: string): Registro[] {
  let j = historico.get(sessionID)
  if (!j) {
    j = []
    historico.set(sessionID, j)
    // Sessão nova entrando: o Map cresceria sem teto num processo longo. 32 sessões é
    // muito mais do que um TUI abre por vez, e a mais antiga só perde a contagem.
    // OS TRÊS ESTADOS SAEM JUNTOS: `vetos` e `avisadas` são indexados pela mesma chave e não
    // tinham poda nenhuma até 2026-09-06 — vazavam uma entrada por sessão pela vida do processo.
    if (historico.size > 32) {
      const antiga = historico.keys().next().value as string
      historico.delete(antiga)
      vetos.delete(antiga)
      avisadas.delete(antiga)
    }
  }
  return j
}

// Quantas vezes esta chamada, COM ESTA SAÍDA, aparece na janela da sessão.
function repeticoes(j: Registro[], chave: string, saida: string): Registro[] {
  return j.filter((r) => r.chave === chave && r.saida === saida)
}

export const GuardaLacoToolLegado = (async ({ client }) => {
  // TOAST — o guarda tem de ser visível para o OPERADOR, não só para o modelo.
  // O aviso do `tool.execute.after` vai para o RESULTADO da ferramenta: quem lê é o modelo.
  // O `log()` daqui vai para o `guarda-laco.log`, que ninguém acompanha ao vivo. Sem toast,
  // o caso que este plugin existe para pegar (45 repetições, 20 min) continuaria acontecendo
  // sem NADA na frente de quem olha. `client.tui.showToast` (POST /tui/show-toast) é a
  // superfície própria para isso.
  // DOSE: uma vez por sessão no aviso, e SEMPRE na trava. A trava é rara por construção
  // (8 repetições idênticas) e é a que muda o comportamento do turno, então ela sempre fala.
  // O aviso repetido viraria ruído — que é como um aviso deixa de ser lido (a mesma razão
  // que o `llama-launcher.ts` registra para o dele ser uma vez por sessão).
  // FALHA É IGNORADA de propósito: em `opencode run` não há TUI, e um guarda que estoura
  // porque não conseguiu DESENHAR o aviso seria pior que o defeito que ele vigia.
  //
  // A VERSÃO ANTERIOR DESTE BLOCO ERRAVA NAS DUAS AFIRMAÇÕES que fazia sobre o
  // `llama-launcher.ts`. Medidas em 2026-08-28, e ficam registradas porque as duas levavam
  // à conclusão oposta da certa:
  //   (a) dizia que o `console.error` "em TUI não aparece na tela". APARECE — e é pior do
  //       que aparecer. O Bun colore `console.error` de vermelho e o write cru no fd 2 não
  //       passa pelo shadow buffer do OpenTUI (TypeScript, mesmo processo Bun desde a 1.18),
  //       então a linha cai onde o cursor estiver — dentro da caixa do prompt — e o renderer
  //       nunca repinta aquelas células. Era exatamente esse o sintoma de
  //       "[llama-launcher] preso em vermelho na tela". Daí o `log()` daqui ter deixado de
  //       ser `console.error` também.
  //   (b) dizia que "o toast do `llama-launcher` já é conhecido por ficar por cima do
  //       prompt". Aquele plugin não tinha toast NENHUM quando esta linha foi escrita: o que
  //       ficava por cima do prompt era o `console.error`, que é o defeito de (a). Hoje ele
  //       tem toast, e a cautela com dose continua valendo — pelo motivo certo, que é os
  //       dois plugins desenharem na MESMA superfície.
  //
  // O `avisadas` que guarda a dose foi para o ESCOPO DO MÓDULO em 2026-09-06, junto de
  // `historico` e `vetos`, para entrar na poda de `janela()`. Aqui ficou só a razão de ele
  // existir, que é este bloco inteiro.
  // O `criarToast` do módulo já engole a falha de "sem TUI" (`opencode run`), onde o aviso
  // segue no resultado da ferramenta e no `guarda-laco.log`. O que sobra aqui é a DOSE, que
  // é específica deste plugin — daí o wrapper em vez do toast cru.
  //
  // A DOSE É POR SESSÃO, NÃO POR CHAVE DE CHAMADA: o primeiro `warning` da sessão passa e
  // os seguintes são engolidos, seja qual for a ferramenta que estiver repetindo. É de
  // propósito — quem já viu "possível laço" uma vez não precisa ver de novo a cada nova
  // chave, e o `guarda-laco.log` registra todas. O `error` da TRAVA sempre passa: ali a
  // execução foi RECUSADA, e o operador precisa saber por que a ferramenta não rodou.
  // (Até 2026-08-29 o wrapper recebia uma `chave` que nunca era lida, o que sugeria uma
  // dose por chave que nunca existiu; o parâmetro morto saiu, a regra é esta.)
  const mostrar = criarToast(client, "guarda-laço", 8_000)
  const toast = (sessionID: string, message: string, variant: "warning" | "error") => {
    if (variant === "warning") {
      if (avisadas.has(sessionID)) return
      avisadas.add(sessionID)
    }
    mostrar(message, variant)
  }

  return {
    // ── A COMPACTAÇÃO ZERA A CONTAGEM ────────────────────────────────────────
    // Consertado em 2026-09-06, e é o item de maior valor dos três. Depois de um corte de
    // contexto a releitura DEIXA de ser repetição e vira recuperação legítima: o resultado
    // que o modelo teria "no contexto" acabou de ser apagado do contexto dele. O `historico`,
    // que vive no processo, sobrevive à compactação e continuava contando — então o guarda
    // recusava a chamada com a frase "a resposta já está no seu contexto", que é FALSA logo
    // depois de compactar.
    //
    // Medido na sessão `ses_f8d6bd836ffe…`: o `bash` que lia o catálogo Alfa rodou
    // às 02:05Z, a compactação das 02:16:21Z apagou o resultado, e a partir das 02:23:50Z toda
    // releitura foi recusada. Dezenove voltas, laço estável, sem convergência possível — o 27B
    // não tinha contexto para "mudar a abordagem", que era o que o veto mandava fazer.
    //
    // MESMO EVENTO que o `guarda-recontexto.ts` consome (`session.compacted`, publicado UMA
    // vez com o resumo já gravado; o hook `experimental.session.compacting`
    // NÃO serve aqui porque roda ANTES, com o resumo ainda por gerar — o racional completo
    // está no `libera-ram-pos-compactacao.ts`, removido em 2026-09-08, em `git log --diff-filter=D`). Aqui o tipo NÃO precisa de alargamento:
    // o `@opencode-ai/plugin` instalado importa `Event` do `@opencode-ai/sdk` da mesma versão,
    // onde `EventSessionCompacted` está declarado com `properties.sessionID`.
    //
    // ZERA OS TRÊS estados da sessão, e cada um por seu motivo:
    //   `historico` — a contagem de repetição, que é o conserto em si;
    //   `vetos`     — cadeia de recusas anterior ao corte não fala do modelo pós-corte;
    //   `avisadas`  — a dose de toast é por sessão, e depois de compactar o operador merece
    //                 ver de novo se o laço recomeçar (é sinal diferente do primeiro aviso).
    event: async ({ event }) => {
      if (event.type !== "session.compacted") return
      const id = event.properties.sessionID
      const tinha = historico.get(id)?.length ?? 0
      historico.delete(id)
      vetos.delete(id)
      avisadas.delete(id)
      log(`compactação em ${id}: contagem zerada (${tinha} registros na janela)`)
    },

    // Trava ANTES de gastar a execução. Só chega aqui quem já acumulou TRAVA repetições
    // com saída idêntica — ou seja, a decisão já está tomada pelo histórico, e a chamada
    // recusada é a de número `TRAVA + 1` (é o off-by-one registrado lá em cima).
    "tool.execute.before": async (input: { tool: string; sessionID: string }, output: { args: any }) => {
      const j = historico.get(input.sessionID)
      if (!j) return
      const chave = chaveDe(input.tool, output.args)
      // Aqui ainda não se sabe a saída desta chamada; usa-se a saída com que a chave vinha
      // repetindo. Se ela mudou, a contagem por saída não bate e nada trava.
      const iguais = j.filter((r) => r.chave === chave)
      const porSaida = new Map<string, number>()
      for (const r of iguais) porSaida.set(r.saida, (porSaida.get(r.saida) ?? 0) + 1)
      const pior = Math.max(0, ...porSaida.values())
      if (pior >= TRAVA) {
        const seg = Math.round((Date.now() - (iguais[0]?.quando ?? Date.now())) / 1000)
        const nVetos = (vetos.get(input.sessionID) ?? 0) + 1
        vetos.set(input.sessionID, nVetos)
        log(
          `TRAVOU ${input.tool} em ${input.sessionID}: ${pior}x com a mesma saída em ${seg}s ` +
          `(veto consecutivo ${nVetos}/${VETOS_ATE_PARAR})`,
        )
        toast(
          input.sessionID,
          `execução de \`${input.tool}\` RECUSADA: ${pior}x com resultado idêntico em ${seg}s ` +
          `(veto ${nVetos}/${VETOS_ATE_PARAR}).`,
          "error",
        )

        // TERCEIRO VETO CONSECUTIVO: recusar de novo é repetir o que já não funcionou três
        // vezes. Aborta o turno da sessão pela API (`POST /session/{id}/abort`, assinatura
        // lida em `@opencode-ai/sdk/dist/gen/types.gen.d.ts:2059`) e devolve o controle ao
        // operador. NÃO apaga a sessão nem o contexto — o operador reabre e segue do ponto em
        // que estava, sabendo que o modelo estava girando.
        //
        // A FALHA DO ABORT É ENGOLIDA de propósito, pela mesma razão do toast: guarda que
        // estoura porque o servidor não respondeu é pior que o defeito que ele vigia. Se o
        // abort não pegar, o `throw` abaixo ainda recusa a chamada — o comportamento degrada
        // para o degrau anterior, nunca para "deixa passar".
        if (nVetos >= VETOS_ATE_PARAR) {
          log(`ABORTANDO ${input.sessionID}: ${nVetos} vetos consecutivos sem mudança de rumo`)
          toast(
            input.sessionID,
            `sessão ABORTADA: ${nVetos} recusas seguidas do guarda-laço sem o modelo mudar de ` +
            `rumo. O operador precisa intervir.`,
            "error",
          )
          try {
            await client.session.abort({ path: { id: input.sessionID } })
          } catch (erro) {
            log(`abort de ${input.sessionID} falhou: ${erro instanceof Error ? erro.message : String(erro)}`)
          }
        }
        // Lançar é o que interrompe: o OpenCode entrega a mensagem ao modelo como
        // resultado de erro da ferramenta, então ele LÊ o motivo em vez de só perder a
        // chamada. Não mata a sessão — o operador segue no controle.
        throw new Error(
          `guarda-laco: esta chamada de \`${input.tool}\` já foi executada ${pior} vezes nesta ` +
          `sessão devolvendo EXATAMENTE o mesmo resultado (${seg}s no total). Repeti-la não ` +
          `traz informação nova — a resposta já está no seu contexto. Pare de repetir: ou use ` +
          `a informação que já tem, ou mude a abordagem, ou diga ao operador o que está ` +
          `faltando. Esta execução foi recusada de propósito.`,
        )
      }
    },

    "tool.execute.after": async (
      input: { tool: string; sessionID: string; args: any },
      output: { title: string; output: string; metadata: any } | undefined,
    ) => {
      // O OpenCode dispara este hook mesmo quando a ferramenta NÃO produziu resultado:
      // subtask que morre antes de executar chega aqui com `output` INDEFINIDO — o objeto
      // inteiro, não o campo. O `?? ""` abaixo protege o campo e não protegia o objeto, e
      // sem esta guarda o deref lança `TypeError: undefined is not an object`, que sobe por
      // `SessionPrompt.handleSubtask` -> `run` -> `ensureRunning` e MATA o laço da sessão:
      // o TUI fica girando para sempre, o log para na hora e nada mais é registrado.
      // Medido em 2026-08-28 17:24:22Z (`ses_fb69bcaa5ffe…`): o gatilho foi a
      // compactação falhando por modelo inexistente (ver `agent.compaction.model` no
      // `opencode.jsonc`), mas a CAUSA do congelamento foi esta linha. Ironia registrada:
      // o guarda anti-laço foi quem travou a sessão.
      if (!output) return

      // A ferramenta EXECUTOU: a cadeia de recusas foi quebrada, então o contador de vetos
      // consecutivos volta a zero. Só encadeamento puro de recusas alcança `VETOS_ATE_PARAR`.
      vetos.delete(input.sessionID)

      const chave = chaveDe(input.tool, input.args)
      // O CAMINHO DA SAÍDA TRUNCADA SAI DO DIGEST (2026-09-22). Acima de `tool_output.max_bytes`
      // o OpenCode troca a saída pela cauda com `Full output saved to: .../tool_<id>`, e o `<id>`
      // é NOVO a cada chamada. Com ele no digest, repetição idêntica nunca batia: na sessão
      // `ses_f3a51d91effe…` (21/09) o 27B rodou o mesmo `ls` 46 vezes, 46 saídas
      // "distintas" que viram 2 sem o caminho, e o guarda não avisou nem travou nenhuma.
      //
      // NÚMEROS E HEX TAMBÉM SAEM (2026-09-24). Na sessão `ses_f2f8c2cf1ffe…`
      // (23/09) o 27B alternou duas chamadas por 50 min — subir uma GUI, medir a janela com
      // `xdotool`, `pkill -f` que casava o próprio shell e estourava o timeout — e o guarda não
      // viu nada: 16 execuções, 16 saídas "distintas" só por PID, posição da janela, relógio do
      // log e id de thread em hex. Mascarados, viram UMA. Reexecutado sobre 14 dias do
      // `opencode.db` (todas as sessões, todos os modelos), a máscara só acrescenta vetos
      // nessa sessão. O corte de hex exige um dígito e 4+ caracteres, para não comer palavra.
      const saida = digest(
        (output.output ?? "")
          .replace(/tool_[0-9A-Za-z]+/g, "tool_*")
          .replace(/\b(?=[0-9A-Fa-f]*\d)[0-9A-Fa-f]{4,}\b/g, "#")
          .replace(/\d+/g, "#"),
      )
      const j = janela(input.sessionID)
      const anteriores = repeticoes(j, chave, saida)

      j.push({ chave, saida, quando: Date.now() })
      if (j.length > MAX_JANELA) j.shift()

      // SAÍDA TRUNCADA GANHA O CAMINHO DE LEITURA (2026-09-22). O OpenCode entrega só a cauda e
      // o caminho do arquivo completo, sem dizer o que fazer com ele — e o 27B, na mesma sessão
      // de 21/09, nunca abriu o arquivo: rodou o comando de novo esperando o começo que faltava.
      // `read`/`grep` nesse diretório já rodam sem pedir permissão (42 chamadas concluídas no
      // `opencode.db`). Vem DEPOIS do digest, então não mexe na contagem de repetição.
      const salvo = /Full output saved to: (\S+)/.exec(output.output ?? "")?.[1]
      if (salvo) {
        output.output +=
          `\n\n[guarda-laco] SAÍDA TRUNCADA: acima veio só o FIM. A saída completa está em ` +
          `${salvo} — leia com \`read\` (offset/limit) ou filtre com \`grep\`. Rodar o mesmo ` +
          `comando de novo devolve o mesmo corte.`
      }

      const n = anteriores.length + 1
      if (n < AVISA) return

      const seg = Math.round((Date.now() - anteriores[0].quando) / 1000)
      log(`${input.tool} repetido ${n}x com saída idêntica em ${input.sessionID} (${seg}s)`)
      toast(
        input.sessionID,
        `\`${input.tool}\` repetido ${n}x com o MESMO resultado (${seg}s). Possível laço — a ${TRAVA + 1}ª é recusada.`,
        "warning",
      )

      // ACRESCENTA ao resultado, nunca substitui — o modelo continua vendo a saída real.
      // É a mesma regra do `idioma-pt-br.ts`: hook que só acrescenta é hook seguro.
      output.output =
        `${output.output ?? ""}\n\n` +
        `[guarda-laco] ATENÇÃO: esta é a ${n}ª vez nesta sessão que esta MESMA chamada de ` +
        `\`${input.tool}\` devolve EXATAMENTE este mesmo resultado (${seg}s desde a primeira). ` +
        `Saída vazia ou exit != 0 é um RESULTADO, não uma falha de execução: se o comando não ` +
        `encontrou nada, a resposta é "não há nada", e repetir não vai mudar isso. Use o que ` +
        `já tem, mude a abordagem ou pergunte ao operador. ` +
        `Na ${TRAVA + 1}ª a execução passa a ser recusada.`
    },
  }
}) satisfies PluginLegado

export default definirPluginV2("local.guarda-laco-tool", GuardaLacoToolLegado)
