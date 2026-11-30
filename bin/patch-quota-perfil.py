#!/usr/bin/env python3
"""Faz o `@slkiser/opencode-quota` 6.x medir a cota da conta DA SESSAO.

O pacote le o Claude Code em `~/.claude` fixo e os logins Anthropic da tabela `credential` do
`opencode.db`, global entre perfis. O wrapper `bin/opencode` fixa `CLAUDE_CONFIG_DIR` por perfil
(`~/.claude-work` ou `~/.claude-personal`), e estes patches fazem o pacote seguir essa variavel:

  (A6) o caminho do `.credentials.json` do Claude Code honra `CLAUDE_CONFIG_DIR` -- e o caminho
       usado nas sessoes do provider `claude-agent`;
  (H6) `readAnthropicLogins` devolve o login do perfil; a identidade do cache em disco deriva
       desse token, entao cada conta tem o seu cache;
  (K)  o alias da credencial nao repete o nome do provider (`[OpenAI 2]`, nao `[OpenAI OpenAI 2]`).

Sem a variavel, nada muda. Os patches das versoes 4.x e 5.x e o historico de cada um estao no
git (`git log -p -- bin/patch-quota-perfil.py`).

Isto edita `node_modules` no cache do OpenCode, e um reinstall ou bump APAGA o patch em silencio.
Por isso o `bin/conferir-config.sh` roda o `--conferir`, e o script e idempotente:

    python3 ~/.config/opencode/bin/patch-quota-perfil.py            # aplica/confere
    python3 ~/.config/opencode/bin/patch-quota-perfil.py --conferir # so confere, sai !=0 se faltar
"""
import json
import shutil
import subprocess
import sys
from pathlib import Path

MARCADOR_K = "OPENCODE_QUOTA_PATCH_ALIAS_SEM_PROVEDOR"

ALVO_K_DE = """        const alias = row.label.trim();
        return !alias ||"""

ALVO_K_PARA = """        // %s (K): o alias entra depois do provider, entao `OpenAI 2` viraria `[OpenAI OpenAI 2]`.
        const prefixoDoProvider = new RegExp(`^${providerName.replace(/[.*+?^${}()|[\\]\\\\]/gu, "\\\\$&")}\\\\s+`, "iu");
        const alias = row.label.trim().replace(prefixoDoProvider, "").trim();
        return !alias ||""" % MARCADOR_K


# (A6/H6) -- 2026-11-21, pacote 6.x: o caminho do Claude Code segue fixo em `~/.claude` e os
# logins seguem vindo do `opencode.db` global. A identidade do cache deriva do token, entao (I) cai.
MARCADOR_A6 = "OPENCODE_QUOTA_PATCH_PERFIL_POR_SESSAO_V6"

ALVO_A6_DE = """    const credentialsPath = join(homedir(), ".claude", ".credentials.json");"""

ALVO_A6_PARA = """    // %s (A6): honra CLAUDE_CONFIG_DIR, que o wrapper bin/opencode fixa por perfil.
    const credentialsPath = join((process.env.CLAUDE_CONFIG_DIR ?? "").trim() || join(homedir(), ".claude"), ".credentials.json");""" % MARCADOR_A6

MARCADOR_H6 = "OPENCODE_QUOTA_PATCH_LOGIN_DO_PERFIL_V6"

ALVO_H6_DE = """export async function readAnthropicLogins() {
    return (await readCredentialRows(["anthropic"], { methods: ["oauth"] })).flatMap((row) => {"""

ALVO_H6_PARA = """// %s (H6): com CLAUDE_CONFIG_DIR, o login do perfil substitui os do opencode.db, que sao globais.
async function loginDoPerfil(dir) {
    const ler = (nome) => readFile(join(dir, nome), "utf8").then(JSON.parse).catch(() => ({}));
    const oauth = (await ler(".credentials.json"))?.claudeAiOauth ?? {};
    const row = { id: `claude-config-dir:${dir}`, integrationId: "anthropic", label: "", active: true,
        value: { type: "oauth", access: oauth.accessToken, expires: oauth.expiresAt } };
    const auth = resolveAnthropicOAuth(row);
    if (auth.state === "none")
        return [];
    const email = (await ler(".claude.json"))?.oauthAccount?.emailAddress;
    const tipo = typeof oauth.subscriptionType === "string" ? oauth.subscriptionType : "";
    row.label = [tipo ? `${tipo.charAt(0).toUpperCase()}${tipo.slice(1)}` : "", email].filter(Boolean).join(": ");
    return [{ row, auth }];
}
export async function readAnthropicLogins() {
    const perfilClaude = (process.env.CLAUDE_CONFIG_DIR ?? "").trim();
    if (perfilClaude)
        return await loginDoPerfil(perfilClaude);
    return (await readCredentialRows(["anthropic"], { methods: ["oauth"] })).flatMap((row) => {""" % MARCADOR_H6

PATCHES = [
    ("dist/lib/anthropic.js", MARCADOR_A6, [(ALVO_A6_DE, ALVO_A6_PARA)],
     ".js.bak-antes-perfil-por-sessao-v6-20261121"),
    ("dist/lib/anthropic.js", MARCADOR_H6, [(ALVO_H6_DE, ALVO_H6_PARA)],
     ".js.bak-antes-login-do-perfil-v6-20261121"),
    ("dist/lib/opencode-auth.js", MARCADOR_K, [(ALVO_K_DE, ALVO_K_PARA)],
     ".js.bak-antes-alias-sem-provedor-20261108"),
]


RAIZ_CACHE = Path.home() / ".cache/opencode"
PADRAO_COPIAS = "npm/@slkiser/opencode-quota@*/*/node_modules/@slkiser/opencode-quota"


def alvos():
    """Todas as copias instaladas; versao sem ancora conhecida cai em `ancora_mudou`."""
    for pacote in sorted(RAIZ_CACHE.glob(PADRAO_COPIAS)):
        versao = json.loads((pacote / "package.json").read_text(encoding="utf-8"))["version"]
        copia = f"{pacote.parents[2].relative_to(RAIZ_CACHE)} ({versao})"
        for relativo, marcador, trocas, sufixo in PATCHES:
            arquivo = pacote / relativo
            if arquivo.is_file():
                yield copia, arquivo, marcador, trocas, sufixo


def aplica(arquivo, marcador, trocas, sufixo, conferir):
    texto = arquivo.read_text(encoding="utf-8")
    if marcador in texto:
        return "ja_aplicado"
    if conferir:
        return "faltando"
    if any(de not in texto for de, _ in trocas):
        return "ancora_mudou"
    backup = arquivo.with_suffix(sufixo)
    if not backup.exists():
        backup.write_text(texto, encoding="utf-8")
    for de, para in trocas:
        texto = texto.replace(de, para, 1)
    arquivo.write_text(texto, encoding="utf-8")
    return "aplicado"


def bun():
    for candidato in (shutil.which("bun"), str(Path.home() / ".bun/bin/bun")):
        if candidato and Path(candidato).is_file():
            return candidato
    return None


def roda_teste(js, arquivo, nome):
    """Roda `js` no bun contra `arquivo`. Devolve (resultado, None) ou (None, motivo)."""
    executavel = bun()
    if not executavel:
        return None, f"bun nao encontrado para testar {nome} (o proprio opencode roda nele)"
    saida = None
    try:
        saida = subprocess.run([executavel, "-e", js, str(arquivo)],
                               capture_output=True, text=True, timeout=60)
        return json.loads(saida.stdout.strip().splitlines()[-1]), None
    except (subprocess.SubprocessError, ValueError, IndexError) as e:
        stderr = saida.stderr.strip()[-300:] if saida else ""
        return None, f"teste {nome} nao rodou: {type(e).__name__}: {e} {stderr}".strip()


# TESTES DE COMPORTAMENTO. Perfis falsos num diretorio temporario, XDG
# isolado e `fetch` trocado: nada consulta a API nem toca o `opencode.db` de verdade.
PREPARO_JS = """
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const raiz = mkdtempSync(join(tmpdir(), "quota-perfil-"));
for (const v of ["XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CONFIG_HOME"]) process.env[v] = raiz;
const perfil = (token, email) => {
  const dir = mkdtempSync(join(raiz, "perfil-"));
  writeFileSync(join(dir, ".credentials.json"), JSON.stringify({ claudeAiOauth: {
    accessToken: token, expiresAt: Date.now() + 3600_000, subscriptionType: "pro" } }));
  writeFileSync(join(dir, ".claude.json"), JSON.stringify({ oauthAccount: { emailAddress: email } }));
  return dir;
};
const semCli = join(raiz, "sem-claude");
"""

TESTE_ALIAS_JS = """
const { formatCredentialDisplayNames: nomes } = await import(process.argv.at(-1));
const nome = (provider, label, fallbackName) =>
  nomes(provider, [{ row: { label, active: true }, fallbackName }])[0];
console.log(JSON.stringify([
  nome("OpenAI", "OpenAI 2", "OpenAI (Plus)"),
  nome("OpenAI", "openai work", "OpenAI (Plus)"),
  nome("OpenAI", "OpenAI", "OpenAI (Plus)"),
  nome("OpenAI", "OpenAIzinho", "OpenAI (Plus)"),
  nome("Claude", "Claude Pro: a@b", "Claude"),
]));
"""

ALIAS_ESPERADOS = [
    "[OpenAI 2] (Plus)",
    "[OpenAI work] (Plus)",
    "[OpenAI] (Plus)",
    "[OpenAI OpenAIzinho] (Plus)",
    "[Claude Pro: a@b]",
]


def testa_alias(arquivo):
    """Devolve None se o nome do provider so aparece uma vez, sem cortar alias parecido."""
    r, motivo = roda_teste(TESTE_ALIAS_JS, arquivo, "do alias sem provider")
    if r is None:
        return motivo
    if r != ALIAS_ESPERADOS:
        return f"o (K) nao tem efeito nesta versao: {r!r}"
    return None


TESTE_PERFIL_V6_JS = PREPARO_JS + """
const autorizacoes = [];
globalThis.fetch = async (_url, init) => {
  autorizacoes.push(new Headers(init?.headers).get("authorization"));
  const janela = (usado, ms) => ({ utilization: usado, resets_at: new Date(Date.now() + ms).toISOString() });
  return new Response(JSON.stringify({ five_hour: janela(10, 3600_000), seven_day: janela(20, 86400_000) }),
    { status: 200, headers: { "content-type": "application/json" } });
};
const lib = await import(process.argv.at(-1));
const dist = process.argv.at(-1).replace(/lib\\/anthropic\\.js$/, "");
const { bindCredentialSource } = await import(dist + "lib/opencode-auth.js");
const { anthropicProvider } = await import(dist + "providers/anthropic.js");
bindCredentialSource({ readRows: async () => [{ id: "global", integrationId: "anthropic", label: "Claude Pro: outra@conta",
  active: true, value: { type: "oauth", access: "tok-global", expires: Date.now() + 3600_000 } }] });
const identidade = async (dir) => {
  process.env.CLAUDE_CONFIG_DIR = dir;
  return String(await lib.anthropicLoginsIdentity(await lib.readAnthropicLogins(), { binaryPath: semCli }));
};
const idA = await identidade(perfil("tok-a", "a@x")), idB = await identidade(perfil("tok-b", "b@x"));
process.env.CLAUDE_CONFIG_DIR = perfil("tok-do-perfil", "conta@perfil");
const ctx = { config: { anthropicBinaryPath: semCli, currentProviderID: "anthropic" },
              resolveRuntimeProviderIds: async () => new Set(["anthropic"]) };
const r = await anthropicProvider.fetch(ctx);
console.log(JSON.stringify({ identidadesDistintas: idA !== "null" && idA !== idB,
  contas: (r.accounts ?? []).map((c) => c.name), autorizacoes }));
"""


def testa_perfil_v6(arquivo):
    """Devolve None se a 6.x mede, rotula e guarda o cache pela conta do perfil."""
    r, motivo = roda_teste(TESTE_PERFIL_V6_JS, arquivo, "do perfil na v6")
    if r is None:
        return motivo
    if not r.get("identidadesDistintas"):
        return f"perfis dividem a identidade do cache: {r!r}"
    if r.get("contas") != ["[Claude Pro: conta@perfil]"]:
        return f"a cota nao saiu rotulada com a conta do perfil: {r.get('contas')!r}"
    autorizacoes = r.get("autorizacoes", [])
    if not autorizacoes or any(a != "Bearer tok-do-perfil" for a in autorizacoes):
        return f"consulta com credencial que nao e a do perfil: {autorizacoes!r}"
    return None


TESTES = {MARCADOR_H6: testa_perfil_v6, MARCADOR_K: testa_alias}


if __name__ == "__main__":
    conferir = "--conferir" in sys.argv[1:]
    encontrados = list(alvos())
    if not encontrados:
        print(f"nenhuma copia do opencode-quota em {RAIZ_CACHE} — pacote nao instalado?")
        raise SystemExit(1 if conferir else 0)

    faltando = 0
    for copia, arquivo, marcador, trocas, sufixo in encontrados:
        estado = aplica(arquivo, marcador, trocas, sufixo, conferir)
        motivo = None
        if estado in ("faltando", "ancora_mudou"):
            faltando += 1
        elif marcador in TESTES:
            motivo = TESTES[marcador](arquivo)
            if motivo:
                estado = "sem_efeito"
                faltando += 1
        print(f"{estado:12} {copia}  {arquivo.parent.name}/{arquivo.name}")
        if estado == "sem_efeito":
            print(f"             {motivo}")

    if faltando:
        if conferir:
            print(f"\n{faltando} copia(s) SEM o patch. Reaplique com:\n"
                  f"    python3 {Path(__file__).resolve()}")
        else:
            print(f"\n{faltando} copia(s) com a ancora mudada — o pacote foi atualizado e o "
                  f"patch precisa ser refeito a mao sobre o codigo novo.")
        raise SystemExit(2)
    print("\nOK: todas as copias medem a cota da conta da sessao (CLAUDE_CONFIG_DIR), guardam o "
          "cache por conta e exibem o alias sem repetir o nome do provider.")
