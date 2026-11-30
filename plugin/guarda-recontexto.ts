import { definirPluginV2, type PluginLegado } from "../lib/plugin-v2.ts"
import { criarAviso } from "../lib/aviso.ts"

// Avisa quando a sessão entra no laço de RECONTEXTO: compactar, perder o conteúdo lido,
// reler os mesmos arquivos, compactar de novo — sem nunca escrever nada.
//
// O INCIDENTE QUE ORIGINOU ISTO (2026-09-04, sessão `ses_f958eb96fffe…`,
// agente `typescript`, `llamacpp/qwen3.8-27b`): o pedido foi uma linha, "Implemente a Fase 3
// do plano Feed Alfa". A sessão rodou 38 minutos, 71 passos, QUATRO compactações (03:39, 03:43,
// 03:49, 03:54) e ZERO escritas, relendo o mesmo conjunto de cinco arquivos a cada ciclo.
// Quem parou foi o operador.
//
// A CAUSA não é do modelo, é de ORÇAMENTO: a evidência que a tarefa exigia (~50k tokens)
// não cabia na janela útil por ciclo (~26k), então a compactação disparava antes de qualquer
// edição, o resumo devolvia as leituras como "em andamento", e o modelo relia para
// reconstruir o que tinha perdido. O conserto de verdade é FATIAR o pedido; este plugin não
// conserta nada, ele só encurta o tempo até alguém perceber.
//
// POR QUE O `guarda-laco-tool.ts` NÃO PEGA ISTO, e ele mesmo diz: aquele guarda compara
// "chamada idêntica E saída idêntica" dentro de uma janela de tool calls. Aqui as chamadas
// NÃO são idênticas — a cada ciclo o modelo relê o mesmo arquivo com offsets diferentes, ou
// alterna entre cinco arquivos, e a saída de cada uma carrega informação de verdade. O que
// se repete é o CICLO, não a chamada, e o eixo que o revela é a compactação.
//
// O CRITÉRIO É "compactou N vezes sem escrever nenhuma vez". Escrita é o sinal de progresso
// mais barato que existe: uma sessão que edita arquivo entre compactações está avançando,
// por mais que releia coisas. Zero escritas depois de duas compactações é a assinatura do
// laço, e não tem falso positivo óbvio — investigação longa e legítima (revisão de código,
// resposta a pergunta) raramente compacta duas vezes, e quando compacta, não é urgente
// avisar: o toast custa nada e some sozinho.
//
// ESTE PLUGIN NÃO BLOQUEIA. A compactação é interna ao runtime e não passa por
// `tool.execute.before`; não há o que recusar. O que ele faz é tornar VISÍVEL uma sessão que
// já não vai entregar nada. A decisão é do operador.
//
// QUANTO ELE ECONOMIZA, MEDIDO e não estimado — a primeira versão deste comentário dizia
// "minuto ~10" e estava 2x otimista. No incidente, contando do `message=created`:
//   1ª compactação .... +16,2 min
//   2ª compactação .... +20,4 min   <- onde AVISA dispara
//   3ª ................ +26,3 min   <- onde INSISTE dispara
//   4ª ................ +31,5 min
//   operador parou .... +38 min
// Ou seja: corta o desperdício pela METADE, não a um quarto. Baixar AVISA para 1 não ajuda —
// a primeira compactação é rotina e não distingue sessão longa produtiva de laço.
//
// CUIDADO AO LER O LOG CRU: `grep 'agent=compaction'` devolve SEIS linhas naquela sessão, não
// quatro. As duas primeiras (03:27, 03:32) são o `summarize()` de TÍTULO, que roda no mesmo
// slot de modelo e não compacta contexto nenhum. Este plugin conta o evento
// `session.compacted`, que são as quatro reais — a mesma contagem que o `opencode.db` mostra
// em mensagens com `summary=true`.

// Compactações sem escrita em que cada degrau age. A primeira compactação é rotina e não diz
// nada — sessão longa compacta. A SEGUNDA é o sinal: no incidente ela chegou aos ~10 min,
// com o ciclo já fechado e visível no log. Da terceira em diante o aviso sobe de tom, porque
// a essa altura o custo já passou de meia hora de GPU.
const AVISA = 2
const INSISTE = 3

// ── HISTÓRICO DO CORTE, DESATIVADO EM 2026-10-05 ──────────────────────────────
// O bloco até as constantes registra por que o corte existiu e como seus limiares foram
// calibrados. Ele não descreve mais a ação atual: os mesmos números agora só redirecionam.
// TERCEIRO DEGRAU, criado em 2026-09-06: a partir daqui o guarda deixava de só avisar e CORTAVA o
// auto-continue da compactação — a sessão para e espera o operador.
//
// O QUE ISTO CONSERTA, medido na sessão `ses_f8d6bd836ffe…` (agente `typescript`,
// `llamacpp/qwen3.8-27b`): 9h41 de relógio (05/09 17:18:27Z → 06/09 02:59:14Z), 438 mensagens,
// 371 leituras contra 22 escritas. Das 25 mensagens `role=user` do banco, ONZE eram a sintética
// "Continue if you have next steps…", onze eram as de compactação e apenas TRÊS vieram do
// humano — a última às 01:14, uma hora e quarenta e cinco antes do fim. Quem manteve a sessão
// viva não foi o operador: foi o auto-continue. O toast deste plugin avisou e não mudou nada,
// porque não havia ninguém na frente da tela para ler.
//
// O HOOK É OFICIAL e estava sem uso nenhum aqui: `experimental.compaction.autocontinue`
// (`@opencode-ai/plugin/dist/index.d.ts:296`) roda depois da compactação e ANTES da mensagem
// sintética, e `output.enabled = false` pula o turno. Confirmado no binário 1.18.23: o
// `trigger(...)` guarda a injeção da mensagem `role:"user"` dentro de um `if`.
//
// ORDEM CONTRA O `session.compacted`: não foi possível determinar, no binário, se o evento é
// publicado antes ou depois deste hook, e o desenho abaixo NÃO depende disso. O critério de
// progresso (`progressosNoCiclo === 0`) vale nas duas ordens; o que muda é o degrau cair na 3ª ou
// na 4ª compactação seguida sem escrita. Por isso o log registra a contagem VISTA aqui — a
// primeira atuação real diz qual das duas é, e aí o número pode ser calibrado com dado.
//
// POR QUE NÃO É O MESMO NÚMERO DO AVISO: avisar é grátis e pode errar; parar a sessão custa o
// turno de quem estava trabalhando de verdade. `PARAR = INSISTE` mantém o corte no degrau em
// que o plugin já subia o tom, que no incidente de 04/09 chegava aos ~26 min.
//
// NÃO É PERDA DE TRABALHO: a sessão continua inteira no disco, com o resumo já gravado. O
// operador digita qualquer coisa e ela retoma — o que morre é só o piloto automático.
//
// ── OS NÚMEROS SÃO MEDIDOS, e a primeira escolha estava errada ───────────────
// Este degrau nasceu com `PARAR = INSISTE` (3), copiado no olho do degrau de aviso. Rodado
// contra o `opencode.db` inteiro — 285 sessões raiz, 53 com ao menos uma compactação — esse
// valor CORTARIA 33 delas, 62%. É o mesmo erro que o `guarda-sem-producao.ts` registra ter
// cometido (limiar 40 avisaria em 57% das sessões; subiu para 150). Guarda que atua na maioria
// vira rotina e deixa de ser lido.
//
// Distribuição da maior sequência de compactações sem escrita, por sessão:
//    1:12   2:8   3:3   4:8   5:8   6:3   7:1   10:2  11:2  12:1  14:1  15:1  16:1  21:1  26:1
//
// SUBIR O NÚMERO SOZINHO NÃO RESOLVE: `PARAR = 5` cai para 22/53, mas no incidente de 06/09
// dispararia às 02:55:23 — quatro minutos antes do fim, inútil. Com 3, dispara às 02:35:58 e
// economiza 23 min. O eixo "compactação sem escrita" não separa laço de trabalho legítimo
// sozinho, porque sessão de REVISÃO não escreve por natureza (a mesma ressalva que o
// `guarda-sem-producao.ts` faz).
//
// O SEGUNDO EIXO QUE SEPARA é a taxa de chamada de leitura REPETIDA na sessão — mesma tool
// com o mesmo input, que é o critério do `guarda-laco-tool.ts` sem o digest de saída. Medido:
//    seq>=6 OU (seq>=3 e rep>=30%) -> 21/53 (40%)
//    seq>=6 OU (seq>=3 e rep>=20%) -> 25/53 (47%)
// Os dois pegam os quatro laços documentados, e o OR é necessário porque eles caem em lados
// opostos: `fatia6-1` tem seq 5 com rep 34% (só o eixo de repetição a pega), e
// `Implementar Fase 5 Feed Alfa` tem seq 26 com rep 14% (só o eixo de sequência a pega). Ficam
// de fora sessões que compactam sem reler, como `teste guarda-recontexto` (seq 4, rep 4%) e
// `Verificar PRs abertas` (seq 3, rep 0%).
//
// O QUE ESTE DADO NÃO PROVA: o rótulo "laço" das 33 vem do título e da duração da sessão, não
// de inspeção uma a uma. Medida é a TAXA DE DISPARO; a classificação é leitura, e é por isso
// que o degrau CORTA O PILOTO AUTOMÁTICO em vez de encerrar a sessão.

// ── `PARAR` 6 -> 5 EM 2026-09-25, E O NÚMERO É DE SIMULAÇÃO, NÃO DE GOSTO ────────────
// O guarda atuou como projetado na `ses_f27477dbcffe…` (agente `dotnet`,
// `llamacpp/qwen3.8-27b`, "Etapa 7 Conclusão"): cortou o auto-continue às 17:40:44Z na 6ª
// compactação sem escrita e de novo às 18:01:41Z na 7ª. O que a sessão mostrou é que o
// degrau chega TARDE: a última escrita foi 14:24:26Z, então o piloto automático sustentou
// 3h16 de releitura de `descoberta.ts` (1.486 linhas, relido inteiro em três ciclos) antes do
// primeiro corte.
//
// SIMULAÇÃO sobre as 557 sessões do `opencode.db`, replicando o estado deste plugin
// (compactação incrementa; escrita OU mensagem humana com conteúdo zera; `SO_CONTINUE` não
// zera). "Prematuro" = depois do corte simulado a sessão VOLTOU a escrever sozinha, antes de
// qualquer mensagem humana com conteúdo — ou seja, o corte teria interrompido trabalho vivo:
//
//   PARAR=3 .... 54 cortes, 15 prematuros (28%)
//   PARAR=4 .... 42 cortes,  8 prematuros (19%)
//   PARAR=5 .... 28 cortes,  4 prematuros (14%)   <- escolhido
//   PARAR=6 .... 22 cortes,  4 prematuros (18%)   (vigente até aqui)
//   PARAR=7 .... 18 cortes,  4 prematuros (22%)
//
// 6 -> 5 é o degrau de Pareto: +27% de cobertura (22 -> 28 sessões) com o MESMO número
// absoluto de prematuros. 5 -> 4 é que cobra, dobrando os prematuros. Na sessão acima o corte
// teria caído às 17:12:51Z, 28 min antes.
//
// REJEITADO NO MESMO DIA, com medida, para não ser proposto de novo: normalizar a chave de
// repetição do `read` para só o `filePath` (ignorando `offset`/`limit`), de modo a enxergar a
// releitura fatiada que o digest atual não vê. A sessão acima tem 289 leituras e apenas 9
// repetidas (3%) justamente porque o modelo relê com offsets diferentes — mas com a chave
// normalizada ela sobe só para 13%, SEGUE abaixo do `REPETICAO` de 30% e não anteciparia
// corte nenhum. O preço, esse sim, aparece: das 82 sessões com 2+ compactações, as que passam
// de 30% saltam de 22 para 41. Custo real, ganho zero no caso que motivou a ideia.
// POLÍTICA DE 2026-10-10: estes limiares REDIRECIONAM, e o degrau terminal volta um ciclo
// depois — ver "REDIRECIONAR E, SEM EFEITO, CORTAR". A política de 2026-10-05 (redirecionar e
// NUNCA cortar) ficou cinco dias no ar e está medida no bloco abaixo.
const REDIRECIONA = 5                  // compactações sem progresso que bastam sozinhas
const REDIRECIONA_COM_REPETICAO = 3    // ... ou este número, se a sessão também estiver relendo
const REPETICAO = 0.3            // fração de chamadas de leitura com tool+input repetidos

// ── REDIRECIONAR E, SEM EFEITO, CORTAR ───────────────────────────────────────
// O corte seco deixava parada uma sessão que só precisava de um empurrão. Na
// `ses_f2430e980ffe…` o pedido era CRIAR um doc de pendências; o 27B leu o plano por seis
// ciclos (o `guarda-leitura` barrava `read` e ele desviou por `sed -n` no bash) e nunca
// escreveu. O corte veio na 6ª compactação e a sessão ficou esperando o operador, que não
// estava lá.
//
// Na primeira vez que os critérios acima batem, o auto-continue segue, e este texto entra no
// system prompt de cada turno até o próximo progresso.
//
// O QUE O "NUNCA CORTAR" DE 2026-10-05 CUSTOU, medido em 2026-10-10 na
// `ses_ede682211ffe…` (agente `dotnet`, `llamacpp/qwen3.8-27b`, este repositório):
// o redirecionamento entrou na 6ª compactação às 05:53:48Z e a sessão seguiu até a 17ª às
// 11:18:53Z — ONZE compactações e ~5h30 de GPU depois do único empurrão, 745 leituras, 60
// repetidas, ZERO escrita. O laço só terminou porque o operador cancelou à mão às 12:33:42Z
// (`message=cancel` no log, `error=Aborted`). O resumo NÃO era o culpado: o
// `guarda-copia-resumo` registrou herança de 37% a 79% em todos os ciclos, sempre "resumo
// novo" — a compactação avançava, a sessão é que não escrevia.
//
// E O TEXTO NÃO CONVENCE O MODELO: das duas sessões que receberam o redirecionamento desde
// 2026-10-05 (commit anterior, 5 -> 8 compactações, e a acima, 6 -> 17), NENHUMA voltou a escrever
// por conta própria. Taxa de recuperação 0/2. Injetar a ordem é barato e fica; esperar que ela
// baste é o que deixou a GPU oito horas em laço.
//
// POR QUE O DEGRAU TERMINAL É NO CICLO SEGUINTE, e não mais tarde: na simulação de 2026-09-25
// (557 sessões), os cortes prematuros NÃO caem quando se espera mais — são 4 em `PARAR=5`, 4
// em 6 e 4 em 7; o que cai é a cobertura (28 -> 22 -> 18). Esperar não compra segurança, só
// perde laço. Uma folga de um ciclo equivale a `PARAR=6` (22 cortes, 4 prematuros) e preserva
// o empurrão que o commit de 2026-10-05 quis manter: a `ses_f2430e980ffe…` citada acima teria
// recebido a ordem de escrever ANTES de qualquer corte, que é o conserto que ela precisava.
//
// O CORTE NÃO ENCERRA A SESSÃO: `output.enabled = false` só pula a mensagem sintética de
// continuação. O histórico e o resumo estão no disco, e qualquer pedido do operador retoma —
// um "Continue" seco inclusive REARMA a sequência (ver `chat.message`), porque depois do corte
// ele é sinal de gente na frente da tela, não de piloto automático.
//
// POR QUE NÃO MEXER EM `PARAR`/`REPETICAO`: a simulação de 2026-09-26 (117 sessões com
// compactação) testou isentar o corte quando o ciclo ainda lia conteúdo novo (hash por linha
// da saída). Isenção a 20-50% não mudou os cortes (23-24) nem os prematuros (2): na 5ª
// compactação sem escrita quase nenhuma sessão ainda lê coisa nova. O limiar não separa
// saudável de laço; o que falta ao laço é a escrita, então a correção é pedi-la.
const REDIRECIONAMENTO =
  `LAÇO DE RECONTEXTO DETECTADO: esta sessão compactou várias vezes seguidas sem escrever nenhum ` +
  `arquivo, e o que você leu nos ciclos anteriores se perdeu a cada resumo. NÃO leia mais nada ` +
  `agora (nem por read, nem por sed/cat/head no bash). Sua próxima ação é ESCREVER: crie ou ` +
  `atualize o arquivo que a tarefa pede com o que você já apurou, marcando como "pendente" o que ` +
  `ainda falta verificar. Se a tarefa não pede arquivo, escreva as conclusões na resposta. Só ` +
  `volte a ler depois de salvar, e salve de novo a cada achado.`

// Mensagem do operador que não traz conteúdo novo — ver o bloco do `chat.message`. Casa a
// mensagem INTEIRA: "continue com o item 3" traz direção e zera normalmente.
const SO_CONTINUE = /^\s*(continu[ea]r?|prossiga|siga|segue|go on|keep going)\s*[.!]*\s*$/i

// As quatro que entraram na medição acima. NÃO é a lista do `guarda-sem-producao.ts` (que
// inclui `list` e `webfetch`): mudar o conjunto muda a taxa, e os 30% acima valem para ESTE
// conjunto. Ao mexer aqui, remeça — o número não sobrevive à troca.
// `shell` é o `bash` do v2 (2026-10-12), não conjunto novo; replay v2: 14 -> 13 redirecionadas, 11 -> 10 cortes.
const LEITURA = new Set(["read", "bash", "shell", "grep", "glob"])

// Hash barato, igual ao do `guarda-laco-tool.ts`: a chave guarda o input de um `write` inteiro
// se for texto cru, e uma sessão do histórico chegou a 1.039 leituras.
function digest(texto: string): string {
  let h1 = 0x811c9dc5, h2 = 0x01000193
  for (let i = 0; i < texto.length; i++) {
    const c = texto.charCodeAt(i)
    h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0
    h2 = Math.imul(h2 + c, 0x85ebca6b) >>> 0
  }
  return `${h1.toString(36)}${h2.toString(36)}`
}

// Ferramentas que contam como progresso. `patch` entra porque alguns agentes editam por ele.
const ESCRITA = new Set(["write", "edit", "patch"])

function textoDoResumoMaisRecente(resposta: any): string | undefined {
  const mensagens = Array.isArray(resposta) ? resposta : Array.isArray(resposta?.data) ? resposta.data : []
  for (let i = mensagens.length - 1; i >= 0; i--) {
    const mensagem = mensagens[i]
    const info = mensagem?.info ?? mensagem
    if (info?.summary !== true && mensagem?.type !== "compaction") continue
    const partes = mensagem?.parts ?? mensagem?.content ?? []
    const texto = (Array.isArray(partes) ? partes : [partes])
      .map((p: any) => typeof p === "string" ? p : p?.type === "text" ? (p.text ?? "") : "")
      .join("\n")
    if (texto.trim()) return texto
  }
  return undefined
}

function resumoTerminal(texto: string | undefined): boolean {
  if (!texto) return false
  const estado = /## Work State\s+([\s\S]*?)(?=\n## |$)/i.exec(texto)?.[1] ?? ""
  const ativo = /### Active\s+([\s\S]*?)(?=\n### |$)/i.exec(estado)?.[1] ?? ""
  const proximo = /## Next Move\s+([\s\S]*?)(?=\n## |$)/i.exec(texto)?.[1] ?? ""
  const nenhum = (secao: string) => /^\s*(?:[-*]|\d+[.)])?\s*\((?:none|nenhum|nenhuma)\)\s*$/i.test(secao)
  return nenhum(ativo) && nenhum(proximo)
}

// A JANELA É O CICLO, NÃO A SESSÃO (corrigido em 2026-09-05, com a sessão
// `ses_f90175ae4ffe…` na mão). A primeira versão contava escritas desde o
// início da sessão e calava para sempre depois da primeira: `if (st.escritas > 0) return`.
// Numa sessão de tarefa única isso está certo; numa sessão que atravessa VÁRIAS tarefas,
// não. Aquela sessão implementou a Fase 5 do plano Alfa pela manhã (26 compactações
// registradas neste log até 08:37, depois escritas de verdade e um commit às 11:45) e à
// tarde entrou na Fase 6: 5 compactações entre 15:38 e 16:11, ZERO escritas, 33 minutos
// relendo `src/calendario.ts` e `jobs/rotacao.ts` cinco vezes cada. O guarda não
// disse NADA — o `escritas` da manhã o tinha silenciado em definitivo, e quem viu o laço
// foi um segundo agente lendo o `opencode.db` de fora.
//
// O conserto é contar escrita DESDE A ÚLTIMA COMPACTAÇÃO. É o que a frase original do
// comentário sempre disse ("uma sessão que edita arquivo ENTRE compactações está
// avançando"); o código é que media outra coisa. Uma tarefa nova que trava depois de uma
// tarefa que entregou volta a ser visível, e a sessão longa e produtiva segue muda, porque
// ela escreve entre um ciclo e outro.
//
// `leituras`/`repetidas`/`vistas` são da SESSÃO INTEIRA, não do ciclo — é assim que a taxa foi
// medida no `opencode.db`, e é o que faz sentido: relerem-se os mesmos arquivos ANTES e DEPOIS
// de uma compactação é justamente a assinatura do recontexto. Zerar por ciclo apagaria o sinal.
type Estado = {
  compactacoes: number
  progressosNoCiclo: number
  avisadaEm: number
  leituras: number
  repetidas: number
  vistas: Set<string>
  redirecionada: boolean // o `REDIRECIONAMENTO` já foi dado nesta sequência sem escrita
  cortada: boolean // o último auto-continue foi cortado e um `Continue` humano pode rearmá-lo
  tarefasConcluidas?: number // último total observado em `todowrite`; aumento é progresso real
  compactando: boolean // entre o `session.compacting` e o fim da compactação
}

export const GuardaRecontextoLegado = (async ({ client }) => {
  const { log, toast } = criarAviso(client, "guarda-recontexto")
  const sessoes = new Map<string, Estado>()

  const estadoDe = (id: string): Estado => {
    let e = sessoes.get(id)
    if (!e) {
      e = {
        compactacoes: 0, progressosNoCiclo: 0, avisadaEm: 0, leituras: 0, repetidas: 0, vistas: new Set(),
        redirecionada: false, cortada: false, compactando: false,
      }
      sessoes.set(id, e)
      // PODA, acrescentada em 2026-09-06 junto do `vistas`. Sem ela o Map guarda uma entrada
      // por sessão pela vida do processo — e o processo do incidente ficou 9h41 de pé. Era
      // barato quando a entrada tinha três inteiros; com o Set de hashes de chamada não é
      // mais: uma sessão do histórico fez 1.039 leituras. Mesmo teto e mesma razão do
      // `guarda-laco-tool.ts`: 32 é muito mais do que um TUI abre por vez, e a sessão mais
      // antiga só perde a contagem — o pior caso é um laço deixar de ser visto numa sessão
      // que ninguém tocava havia 32 sessões.
      if (sessoes.size > 32) sessoes.delete(sessoes.keys().next().value as string)
    }
    return e
  }

  return {
    // ── MENSAGEM HUMANA ZERA A SEQUÊNCIA ─────────────────────────────────────
    // Acrescentado em 2026-09-17, e é correção de uma contradição com o propósito escrito
    // no histórico de `PARAR`: o degrau existe porque a sessão de 06/09 ficou 9h41 viva pelo
    // auto-continue "sem ninguém na frente da tela". Mensagem de usuário é justamente o
    // sinal de que HÁ alguém na frente da tela — e, na prática desta casa, ela costuma
    // trazer a tarefa FATIADA, que é o conserto que a mensagem deste guarda pede.
    //
    // O QUE ACONTECIA SEM ISTO, medido na `ses_f5001bb5affe…`: cinco
    // compactações sem escrita até 17:19Z, corte, o operador mandou pedido novo às 19:13Z
    // (o laço reiniciou em `step=0`) e às 19:28Z o corte veio DE NOVO com `compactacoes=6`
    // — cinco delas anteriores à chegada dele. O guarda passa a punir a retomada, que é o
    // oposto do que ele existe para fazer.
    //
    // A DISTINÇÃO É DO BINÁRIO, não heurística: a mensagem sintética de continuação é
    // injetada com `synthetic: true` e `metadata.compaction_continue: true`
    // (`SessionCompaction.process`, no ramo `v==="continue" && w.auto`). Mensagem que chega
    // sem essas marcas veio de gente.
    //
    // ZERA SÓ A SEQUÊNCIA. `leituras`/`repetidas`/`vistas` continuam da sessão inteira, pelo
    // motivo já escrito acima: reler os mesmos arquivos ANTES e DEPOIS de uma compactação é
    // a assinatura do recontexto, e zerar isso apagaria o sinal. Uma retomada que volte a
    // reler tudo reacende o eixo de repetição em três compactações, não em seis.
    //
    // BURACO CONHECIDO, nomeado em vez de escondido: a compactação por OVERFLOW de anexo
    // recria a mensagem do usuário COPIANDO as parts originais, sem marca de sintética
    // (mesmo ramo do binário, bloco `if(x)`). Ela passaria por humana aqui. O alcance é
    // pequeno nesta máquina — os postos locais declaram `attachment: false` e o `ud4xl` sobe
    // com `--no-mmproj` —, mas se o eixo de overflow virar rotina, o critério precisa de um
    // segundo sinal.
    // `readonly unknown[]` e não o formato da part: o hook entrega `Part[]`, e um tipo
    // ESTRUTURAL aqui reprova no `tsc` (`TS1360`) porque `Part` não é atribuível a um objeto
    // com `metadata?: Record<string, unknown>`. A contravariância que os outros hooks deste
    // arquivo usam só vale quando o tipo reduzido é MAIS FRACO — então o recorte fica no
    // runtime, onde a marca é lida.
    "chat.message": async (
      input: { sessionID: string },
      output: { parts?: readonly unknown[] },
    ) => {
      const st = sessoes.get(input.sessionID)
      if (!st || st.compactacoes === 0) return
      const injetada = (output.parts ?? []).some((bruta) => {
        const p = bruta as { synthetic?: boolean; metadata?: { compaction_continue?: boolean } }
        return p.synthetic === true || p.metadata?.compaction_continue === true
      })
      if (injetada) return
      // "CONTINUE" NÃO É RETOMADA (2026-09-22). Zerar existe porque a mensagem humana costuma
      // trazer a tarefa fatiada; um "Continue" não traz nada e só religa o piloto automático.
      // Medido na `ses_f3a51d91effe…`: corte às 22:40Z com `compactacoes=4`, o
      // operador digitou "Continue" às 22:56Z, a sequência zerou e o laço do mesmo `ls` seguiu
      // por mais duas compactações. Aqui a mensagem é só registrada, sem zerar.
      const texto = (output.parts ?? [])
        .map((bruta) => {
          const p = bruta as { type?: string; text?: string }
          return p.type === "text" ? (p.text ?? "") : ""
        })
        .join(" ")
      if (SO_CONTINUE.test(texto)) {
        // DEPOIS DO CORTE, "Continue" É REARME. A regra de 2026-09-22 (não zerar com
        // "Continue") existe porque o piloto automático religava sozinho; aqui o piloto JÁ
        // está desligado, então quem digitou foi gente, e negar o rearme deixaria a sessão
        // cortada de novo na primeira compactação seguinte — punindo a retomada.
        if (st.cortada) {
          log(
            `${input.sessionID}: "${texto.trim()}" do operador após corte — ` +
            `sequência rearmada (era compactacoes=${st.compactacoes})`,
          )
          st.compactacoes = 0
          st.avisadaEm = 0
          st.progressosNoCiclo = 0
          st.redirecionada = false
          st.cortada = false
          return
        }
        log(`${input.sessionID}: "${texto.trim()}" do operador — sem conteúdo novo, sequência mantida (compactacoes=${st.compactacoes})`)
        return
      }
      log(
        `${input.sessionID}: mensagem do operador — sequência zerada ` +
        `(era compactacoes=${st.compactacoes}; leituras=${st.leituras} e repetidas=${st.repetidas} seguem)`,
      )
      st.compactacoes = 0
      st.avisadaEm = 0
      st.progressosNoCiclo = 0
      st.redirecionada = false
      st.cortada = false
    },

    // Conta progresso. `tool.execute.after` e não `.before`: o que interessa é a escrita que
    // ACONTECEU, não a que o modelo tentou e o `permission` recusou. Em tarefa de análise ou
    // revisão pode não haver arquivo para escrever; nesse caso, aumentar o número de itens
    // `completed` no `todowrite` também prova avanço. Reenviar a mesma lista não conta.
    "tool.execute.after": async (input: { tool: string; sessionID: string; args?: unknown }) => {
      if (ESCRITA.has(input.tool)) {
        estadoDe(input.sessionID).progressosNoCiclo++
        return
      }
      if (input.tool === "todowrite") {
        const st = estadoDe(input.sessionID)
        const todos = (input.args as { todos?: Array<{ status?: string }> } | undefined)?.todos
        if (!Array.isArray(todos)) return
        const concluidas = todos.filter((t) => t?.status === "completed").length
        if (st.tarefasConcluidas !== undefined && concluidas > st.tarefasConcluidas) {
          st.progressosNoCiclo++
        }
        st.tarefasConcluidas = concluidas
        return
      }
      // Segundo eixo do corte: quantas leituras desta sessão repetem tool+input. Só a CHAMADA,
      // sem o digest da saída — de propósito. O `guarda-laco-tool.ts` compara também a saída
      // porque ele RECUSA a execução e não pode errar; aqui a métrica é agregada e o que
      // interessa é o hábito de reler, mesmo quando o arquivo mudou no meio.
      if (!LEITURA.has(input.tool)) return
      const st = estadoDe(input.sessionID)
      st.leituras++
      let s = ""
      try {
        s = JSON.stringify(input.args ?? {})
      } catch {
        s = String(input.args)
      }
      const chave = `${input.tool}:${digest(s)}`
      if (st.vistas.has(chave)) st.repetidas++
      else st.vistas.add(chave)
    },

    // Este hook decide quando ligar o redirecionamento e, um ciclo depois, quando cortar o
    // auto-continue. A qualidade do resumo é observada pelo `guarda-copia-resumo.ts`.
    //
    // O `input` é declarado com MENOS campos do que o hook entrega (o tipo completo traz
    // `agent`, `model`, `provider` e `message`): sob `strictFunctionTypes` isso é contravariância
    // legítima — o tipo cheio é atribuível ao reduzido —, e é o mesmo recorte que o
    // `guarda-laco-tool.ts` usa nos hooks de ferramenta.
    "experimental.compaction.autocontinue": async (
      input: { sessionID: string },
      output: { enabled: boolean },
    ) => {
      // Um resumo que declara simultaneamente `Active: (none)` e `Next Move: (none)` é terminal.
      // Auto-continuar nesse estado fez o 27B obedecer ao Objective histórico e recriar quatro
      // vezes um PR já mergeado (`ses_e90d35146ffe…`, 2026-10-24). Falhar para o
      // lado de devolver o controle ao operador é seguro: o histórico e o resumo ficam no disco.
      try {
        const resumo = textoDoResumoMaisRecente(await client.session.messages({ path: { id: input.sessionID } }))
        if (resumoTerminal(resumo)) {
          output.enabled = false
          log(`${input.sessionID}: auto-continue CORTADO — resumo terminal sem trabalho ativo nem próximo passo`)
          toast("tarefa concluída no resumo; auto-continue cortado", "info", 8_000)
          return
        }
      } catch {
        // Falha ao consultar o resumo não pode bloquear uma compactação saudável.
      }

      const st = sessoes.get(input.sessionID)
      if (!st) return
      st.compactando = false
      // Escreveu no ciclo que acabou de fechar: a sessão está entregando, siga em frente.
      // (Se o `session.compacted` já rodou antes deste hook, ele zerou os dois campos e a
      // condição seguinte também barra — as duas ordens dão o mesmo resultado aqui.)
      if (st.progressosNoCiclo > 0) return

      // Uma sequência longa basta para redirecionar; uma curta precisa também de releitura.
      const taxa = st.leituras > 0 ? st.repetidas / st.leituras : 0
      const porSequencia = st.compactacoes >= REDIRECIONA
      const porRepeticao = st.compactacoes >= REDIRECIONA_COM_REPETICAO && taxa >= REPETICAO
      if (!porSequencia && !porRepeticao) return

      // PRIMEIRO DEGRAU: o empurrão. A sessão segue no piloto automático com a ordem de
      // escrever no system prompt, que é o que basta quando o modelo só precisava de direção.
      if (!st.redirecionada) {
        st.redirecionada = true
        const msg =
          `laço de recontexto após ${st.compactacoes} compactações sem progresso — a sessão segue ` +
          `mais um ciclo com ordem de escrever antes de ler; sem escrita nele, o auto-continue é cortado.`
        log(`${input.sessionID}: ${msg} [leituras=${st.leituras}, repetidas=${st.repetidas}]`)
        toast(msg, "warning", 20_000)
        return
      }

      // DEGRAU TERMINAL: a ordem já estava no prompt e o ciclo fechou sem escrever nada. O
      // empurrão foi tentado e falhou — insistir é o que custou 5h30 de GPU em 2026-10-10.
      output.enabled = false
      st.cortada = true
      const pct = Math.round(taxa * 100)
      const msg =
        `auto-continue CORTADO após ${st.compactacoes} compactações sem escrita ` +
        `(${st.leituras} leituras, ${pct}% repetidas): a ordem de escrever já estava no prompt e o ` +
        `ciclo seguinte também não escreveu. Nada se perdeu — a sessão está no disco com o resumo. ` +
        `Fatie a tarefa (um arquivo por sessão, com o trecho do plano colado no prompt) e mande o ` +
        `pedido novo; um "Continue" seco rearma e repete o laço.`
      log(`${input.sessionID}: ${msg}`)
      toast(msg, "error", 30_000)
    },

    // A compactação passa pelo mesmo `LLMRequestPrep.prepare` que dispara o
    // `experimental.chat.system.transform` (lido no binário 1.18.32), então sem esta marca a
    // ordem de escrever iria para o prompt do compactor. Este hook roda antes dela começar; o
    // `autocontinue` e o `session.compacted` desmarcam.
    "experimental.session.compacting": async (input: { sessionID: string }) => {
      const st = sessoes.get(input.sessionID)
      if (st) st.compactando = true
    },

    "experimental.chat.system.transform": async (
      input: { sessionID?: string },
      output: { system: string[] },
    ) => {
      if (!input.sessionID) return
      const st = sessoes.get(input.sessionID)
      if (!st?.redirecionada || st.compactando || st.progressosNoCiclo > 0) return
      output.system.push(REDIRECIONAMENTO)
    },

    event: async ({ event }) => {
      // SEM alargamento de tipo. Houve época em que o pacote instalado não listava
      // `session.compacted` na união `Event` e os consumidores comparavam como string; isso
      // ENVELHECEU. O `@opencode-ai/plugin` aqui é 1.18.27, ele importa
      // `Event` do `@opencode-ai/sdk` da mesma versão, e lá `EventSessionCompacted` está
      // declarado como `{ type: "session.compacted"; properties: { sessionID: string } }`
      // (types.gen.d.ts:419). O estreitamento abaixo é conferido pelo compilador, então o
      // dia em que o campo mudar de nome vira erro de build em vez de no-op silencioso.
      if (event.type !== "session.compacted") return

      const id = event.properties.sessionID
      if (!id) return

      const st = estadoDe(id)
      st.compactacoes++
      st.compactando = false

      // Escreveu alguma coisa desde a compactação anterior? Então o ciclo que acabou de
      // fechar produziu algo, e a sessão está avançando por mais que compacte. Zera a
      // contagem inteira: o próximo laço volta a ser medido do zero, em vez de ficar
      // silenciado pelo que a tarefa ANTERIOR entregou.
      if (st.progressosNoCiclo > 0) {
        st.progressosNoCiclo = 0
        st.compactacoes = 0
        st.avisadaEm = 0
        st.redirecionada = false
        return
      }
      if (st.compactacoes < AVISA) return
      // Um aviso por degrau, não um por compactação.
      if (st.compactacoes === st.avisadaEm) return
      st.avisadaEm = st.compactacoes

      const msg =
        `${st.compactacoes} compactações seguidas sem nenhuma escrita — ` +
        `assinatura do laço de recontexto. A tarefa provavelmente não cabe na janela: ` +
        `fatie o pedido (um arquivo por sessão, com o trecho do plano colado no prompt).`
      log(`${id}: ${msg}`)
      toast(msg, st.compactacoes >= INSISTE ? "error" : "warning", st.compactacoes >= INSISTE ? 20_000 : 12_000)
    },
  }
}) satisfies PluginLegado

export default definirPluginV2("local.guarda-recontexto", GuardaRecontextoLegado)
