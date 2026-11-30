# Upstream draft — `@slkiser/opencode-quota`: Anthropic quota is not session-scoped

Rascunho para abrir como issue no repositório do plugin. **Não foi enviado.** Escrito em
inglês porque o pacote é; o resto deste repositório segue em PT-BR.

O patch local que contorna isto vive em `bin/patch-quota-perfil.py`, e a guarda (5e) do
`bin/conferir-config.sh` reprova o commit no dia em que ele sumir num reinstall. Se esta
issue virar correção a montante, os dois saem juntos.

---

## Title

Anthropic quota reads a shared, last-writer-wins credential file — wrong account on multi-profile setups

## Environment

- `@slkiser/opencode-quota` 4.8.2
- opencode 1.18.x, Linux
- Two Claude accounts used side by side, each in its own Claude Code config directory
  (`CLAUDE_CONFIG_DIR=~/.claude-work` and `~/.claude-personal`), which is the documented
  Claude Code mechanism for multiple accounts on one machine
- `opencode-claude-auth` supplies the Anthropic credential per session from
  `$CLAUDE_CONFIG_DIR/.credentials.json`

## What happens

The quota shown for an Anthropic session is not the quota of the account paying for that
session. It is the quota of whichever account most recently wrote OpenCode's shared
`auth.json`, and with two profiles open that file alternates every few minutes.

Three independent causes — two in `dist/lib/anthropic.js`, one in `dist/lib/quota-state.js`:

1. **`readAnthropicOAuthAccessToken` prefers the shared file.** It tries
   `resolveAnthropicOAuthCached()` (OpenCode's `~/.local/share/opencode/auth.json`) first and
   only falls back to the local Claude Code credentials. That file is process-global: the
   `opencode-claude-auth` plugin syncs it, every few minutes, with the credential of whatever
   profile that particular OpenCode process is running under.

2. **The Claude Code path is hardcoded.** `getClaudeCredentialsPath()` returns
   `join(homedir(), ".claude", ".credentials.json")` and ignores `CLAUDE_CONFIG_DIR`. On a
   multi-profile setup that directory usually holds no credentials at all, so the fallback
   can never fire and cause 1 always wins.

3. **The on-disk provider cache has no account identity.** Even with the right credential per
   process, `fetchQuotaProviderResult` reads
   `~/.cache/opencode/quota-provider-state/anthropic-<sha1(key)>.json` (valid for
   `minIntervalMs`) before calling the API, and `buildQuotaProviderStateCacheKey` builds the
   key from provider, model and config options only. Two sessions on the same model, one per
   account, produce the same key and share one file: whichever fetches first after expiry
   writes it, and the other renders those numbers as its own.

## Evidence

Credential-sync log of `opencode-claude-auth` over one week: **400 credential reads, 197
profile switches** (`.claude-work` ↔ `.claude-personal`) on the same `auth.json`, roughly one
every 2.5 minutes — two live OpenCode processes, each rewriting the file for its own profile.

Observed live, same machine, 43 minutes apart:

```
03:15  auth.json anthropic entry → token of profile A
03:58  auth.json anthropic entry → token of profile B   (expiry matches profile B's credentials)
```

Querying `api.anthropic.com/api/oauth/usage` with one token at a time gives different
answers per account, as expected — so the panel is showing a real number for the wrong
account. It can also show **nothing**: when the shared file happens to hold the token of an
account whose usage endpoint is rate-limited, `queryAnthropicQuota` returns

```json
{"success": false, "error": "... Anthropic API error 429 ..."}
```

while the session's own account would have answered fine.

## Reproduction

1. Configure two Claude accounts in two config dirs, as Claude Code supports.
2. Launch two OpenCode sessions, each with its own `CLAUDE_CONFIG_DIR`.
3. Let both run for a few minutes so each syncs `auth.json` at least once.
4. Compare the quota the plugin renders in each session against the usage endpoint queried
   with that session's own credential. They diverge, and which session is wrong flips over
   time.

## Suggested fix

Make the session credential win when the session declares one, and let the Claude Code path
follow `CLAUDE_CONFIG_DIR`:

```js
function getClaudeCredentialsPath() {
    const profile = (process.env.CLAUDE_CONFIG_DIR ?? "").trim();
    return profile
        ? join(profile, ".credentials.json")
        : join(homedir(), ".claude", ".credentials.json");
}

async function readAnthropicOAuthAccessToken(options) {
    // ...
    if (options.includeClaudeCredentials && (process.env.CLAUDE_CONFIG_DIR ?? "").trim()) {
        const fromProfile = await readClaudeCredentialsAccessTokenFromFile();
        if (fromProfile.state === "configured") {
            return { ...fromProfile, source: "claude-credentials" };
        }
        // fall through, recording detail/location as the existing code does
    }
    const opencodeCredentials = await resolveAnthropicOAuthCached();
    // ... unchanged from here
}
```

With `CLAUDE_CONFIG_DIR` unset, behaviour is byte-for-byte what it is today.

A/B with that change, same profile, same minute:

```
before: {"success": false, ... "Anthropic API error 429" ...}
after:  {"success": true, "five_hour": {"percentRemaining": 28}, "seven_day": {"percentRemaining": 94}}
```

and the two profiles then report different numbers, which is the point.

Fixing 1 and 2 is not enough on its own, because of 3. Put the account in the cache key:

```js
export function buildQuotaProviderStateCacheKey(providerId, ctx, options = {}) {
    // ...
    const profile = (process.env.CLAUDE_CONFIG_DIR ?? "").trim();
    const accountIdentity = profile ? `|claudeConfigDir=${profile}` : "";
    return `${providerId}...|currentProviderID=${currentProviderID}${accountIdentity}`;
}
```

A/B, isolated `XDG_CACHE_HOME`, profile A's session fetches first and profile B's second, both on
`anthropic/claude-opus-5`:

```
before: A: 5h=31% reset 23:00Z | weekly=54% reset 09-22 17:00Z
        B: 5h=31% reset 23:00Z | weekly=54% reset 09-22 17:00Z   <- A's numbers, one cache file
after:  A: 5h=31% reset 23:00Z | weekly=54% reset 09-22 17:00Z
        B: 5h=75% reset 23:20Z | weekly=78% reset 09-23 03:00Z   <- its own, two cache files
```

A more general key would be a hash of the credential's account id rather than the env var, so
that it also covers setups that switch accounts without `CLAUDE_CONFIG_DIR`.

## Why it matters

The failure is silent: a plausible percentage from the wrong account looks exactly like a
correct one, and the quota bar is what people use to decide whether to keep working on a
subscription. A wrong number here is worse than no number.
