import { expect, test } from "bun:test"
import { homedir } from "node:os"
import { cortarParaCaber, limparRequisicaoCompactacaoV2, prepararCompactacaoV2 } from "../plugin/llama-launcher.ts"

if (!homedir().includes("guardas-test-")) throw new Error("Use um HOME de testes isolado guardas-test-.")

const contador = {
  mensagens: async (ms: any[]) => Math.ceil(JSON.stringify(ms).length / 2),
  texto: async (texto: string) => Math.ceil(texto.length / 2),
}
function evento(messages: any[], extra = {}) {
  return {
    kind: "compaction", model: { providerID: "llamacpp", id: "qwen3.8-27b-think" },
    request: new Request("http://127.0.0.1:8010/v1/chat/completions", {
      method: "POST", headers: { "content-type": "application/json", "content-length": "1" },
      body: JSON.stringify({ messages, stream: true, ...extra }),
    }),
  }
}

test("reduz entrada para alvo suave preservando início, erro final e mensagens autorais", async () => {
  const ms = [
    { role: "system", content: "Resuma com fidelidade." },
    { role: "user", content: "Corrigir RegistroWriter sem mudar seq." },
    { role: "assistant", content: "Preservar idempotência." },
    { role: "tool", tool_call_id: "t1", content: "INÍCIO\n" + "log\n".repeat(26000) + "\nERRO FINAL: seq=42" },
  ]
  const original = JSON.stringify(ms)
  const r = await cortarParaCaber(ms, contador)
  expect(r.antes).toBeGreaterThan(40960)
  expect(r.depois).toBeLessThanOrEqual(40960)
  expect(r.messages.slice(0, 3)).toEqual(ms.slice(0, 3))
  expect(r.messages[3].content).toStartWith("INÍCIO\n")
  expect(r.messages[3].content).toEndWith("ERRO FINAL: seq=42")
  expect((r.messages[3] as any).tool_call_id).toBe("t1")
  expect(JSON.stringify(ms)).toBe(original)
})

test("preserva imagens e metadados ao reduzir partes textuais", async () => {
  const imagem = { type: "image_url", image_url: { url: "data:image/png;base64,AAAA" } }
  const ms = [{ role: "tool", content: [{ type: "text", text: "a".repeat(100000) + "FIM", extra: "preservar" }, imagem] }]
  const r = await cortarParaCaber(ms, contador)
  const partes = r.messages[0].content as any[]
  expect(partes[1]).toEqual(imagem)
  expect(partes[0].extra).toBe("preservar")
  expect(partes[0].text).toEndWith("FIM")
  expect(r.depois).toBeLessThanOrEqual(40960)
})

test("corpo final usa parâmetros do 9B, saída completa e thinking desativado", async () => {
  const e = evento([{ role: "user", content: "Resumo" }], { model: "qwen3.8-27b-think", max_completion_tokens: 512, temperature: 0.7 })
  await limparRequisicaoCompactacaoV2(e, contador)
  const b = await e.request.json()
  expect(b.model).toBe("qwen35-9b-q4km")
  expect(b.max_tokens).toBe(8192)
  expect(b.max_completion_tokens).toBeUndefined()
  expect(b.temperature).toBe(0.2)
  expect(b.presence_penalty).toBe(0)
  expect(b.chat_template_kwargs.enable_thinking).toBe(false)
  expect(b.stream).toBe(true)
  expect(e.request.headers.has("content-length")).toBe(false)
})

test("falha de recontagem impede envio acima da janela e preserva a requisição original", async () => {
  const ms = [{ role: "tool", content: "segredo".repeat(15000) }]
  const e = evento(ms)
  let chamadas = 0
  const original = e.request
  await expect(limparRequisicaoCompactacaoV2(e, {
    mensagens: async () => { if (++chamadas === 2) throw new Error("segredo"); return 70000 },
    texto: async () => 50000,
  })).rejects.toThrow("Não foi possível validar")
  expect(e.request).toBe(original)
  const b = await e.request.json()
  expect(chamadas).toBe(2)
  expect(b.messages).toEqual(ms)
})

test("recusa overflow irredutível em vez de truncar usuário ou reservar saída insuficiente", async () => {
  const e = evento([{ role: "user", content: "u".repeat(120000) }])
  await expect(limparRequisicaoCompactacaoV2(e, contador)).rejects.toThrow("excede o orçamento")
})

test("alvo suave permite histórico autoral acima de 40k que ainda cabe no orçamento real", async () => {
  const ms = [{ role: "user", content: "u".repeat(90000) }]
  const e = evento(ms)
  await limparRequisicaoCompactacaoV2(e, contador)
  expect((await e.request.json()).messages).toEqual(ms)
})

test("chamadas pagas e turnos normais não recebem tuning local", async () => {
  for (const pago of [true, false]) {
    const e = evento([{ role: "user", content: "Resumo" }])
    if (pago) e.model = { providerID: "claude-agent", id: "opus" }
    else e.kind = "primary"
    const req = e.request
    await limparRequisicaoCompactacaoV2(e, contador)
    expect(e.request).toBe(req)
  }
})

test("concisão mantém requisitos de retomada e desabilita ferramentas só no Qwen local", () => {
  const e = { model: { providerID: "llamacpp", id: "qwen3.8-27b-think" }, system: [], messages: [], tools: { shell: {} }, options: {} } as any
  prepararCompactacaoV2(e)
  expect(e.system[0].text).toContain("cada fato uma única vez")
  expect(e.system[0].text).toContain("Não sacrifique informações necessárias")
  expect(e.system[0].text).toContain("uma ação confirmada como concluída")
  expect(e.system[0].text).toContain("nunca transforme trabalho concluído em pendência")
  expect(e.tools).toEqual({})
})

test("compactação local pede o resumo em português e o corte do system preserva o pedido", async () => {
  const e = { model: { providerID: "llamacpp", id: "qwen3.8-27b-think" }, system: [], messages: [], tools: {}, options: {} } as any
  prepararCompactacaoV2(e)
  const sistema: string = e.system[0].text
  expect(sistema).toContain("Português do Brasil")
  const evento: any = {
    kind: "compaction",
    model: e.model,
    request: new Request("http://127.0.0.1:8010/v1/chat/completions", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ messages: [{ role: "system", content: `${sistema}\nprompt do agente` }, { role: "user", content: "x" }] }),
    }),
  }
  await limparRequisicaoCompactacaoV2(evento, contador)
  expect((await evento.request.json()).messages[0].content).toBe(sistema)
})
