# Model providers

Tácito calls a language model for five jobs, called roles:

| Role | What it writes |
|---|---|
| `summary` | `summary.md` after a meeting is transcribed |
| `after` | `summary.json`: sections by template, tasks and untouched goals |
| `email` | the follow-up email draft (`email.md`) |
| `live` | answers and the passive panel while a meeting is recorded |
| `brief` | the brief before a meeting (`brief event`) |

You choose where those calls go with `llm.provider`. Recording, transcription, voices and search need no model; set
`summary.enabled` to `false` to skip the summary step. What each provider
receives is listed in [privacy.md](privacy.md); all settings are in [configuration.md](configuration.md).

## The three providers

### `claude-code` (default)

Runs the `claude` command of [Claude Code](https://claude.com/claude-code) in an empty temporary folder with no tools
and no MCP servers (`claude -p --model <model> --tools "" --strict-mcp-config`), so it uses your own Claude Code
login. It also skips your user settings and every hook (`--setting-sources project --settings
'{"disableAllHooks": true}'`), so an output style, a plugin or your own instructions never leak into a summary or an
answer. If your Claude Code login depends on your user settings (an `apiKeyHelper`, or `env` with a proxy or
Bedrock/Vertex), use the `anthropic` or `openai-compatible` provider instead. Tácito looks for the binary on your `PATH`, then in `~/.local/bin`, `~/.claude/local`, `/opt/homebrew/bin`
and `/usr/local/bin`. No key is stored in Tácito.

```json
{"llm": {"provider": "claude-code"}}
```

Models are Claude Code aliases such as `haiku`.

### `anthropic`

Calls the Anthropic Messages API (`<base_url>/v1/messages`) directly.

```json
{"llm": {"provider": "anthropic",
         "anthropic": {"api_key_secret": "ANTHROPIC_API_KEY"}}}
```

Store the key as described under Secrets in [configuration.md](configuration.md). `llm.anthropic.base_url` defaults
to `https://api.anthropic.com`.

### `openai-compatible`

Calls `<base_url>/chat/completions` of any server that speaks the OpenAI chat format: OpenAI itself, Ollama, LM
Studio, vLLM and others. It needs a model name; there is no default.

```json
{"llm": {"provider": "openai-compatible",
         "models": {"default": "gpt-example"},
         "openai_compatible": {"base_url": "https://api.openai.com/v1", "api_key_secret": "OPENAI_API_KEY"}}}
```

`llm.openai_compatible.api_key_secret` is optional: leave it `null` for servers that need no key.

## Fully local: Ollama and LM Studio

With a server on your own Mac, no text leaves it. Ollama (its default address is already the default `base_url`):

```json
{"llm": {"provider": "openai-compatible",
         "models": {"default": "llama3.1"},
         "openai_compatible": {"base_url": "http://localhost:11434/v1", "api_key_secret": null}}}
```

LM Studio, with its local server started:

```json
{"llm": {"provider": "openai-compatible",
         "models": {"default": "your-loaded-model"},
         "openai_compatible": {"base_url": "http://localhost:1234/v1", "api_key_secret": null}}}
```

Use a model with a long context window: a meeting transcript can be long, and the summary role sends all of it.
Small local models may follow the structured formats of `after` less reliably than a large hosted one.

## Which model a role uses

`llm.models` has one entry per role and a `default`. For a role, in order:

1. `llm.models.<role>` if set.
2. `llm.models.default` if set.
3. Otherwise it depends on the provider:
   - `claude-code`: the older per-feature setting (`summary.model` for `summary` and `after`, `email.model` for
     `email`, `live.model` for `live` and `brief`), and finally `haiku`.
   - `anthropic`: the built-in default, `claude-haiku-5-5`.
   - `openai-compatible`: nothing; the call fails until you set `llm.models.default`.

Example: a cheap model for everything and a stronger one for the summary:

```json
{"llm": {"models": {"default": "haiku", "summary": "sonnet"}}}
```

The older per-feature models are Claude Code aliases, so they are ignored by the HTTP providers.

## Secrets

`api_key_secret` is the **name** of a secret, never the key. The pipeline reads it from an environment variable of
that name or from the Keychain (`tacito/<NAME>`); see Secrets in [configuration.md](configuration.md). A missing
secret is an error that names the secret and nothing else.

## Output limit and truncated answers

`llm.max_tokens` (default `8192`) is sent to the two HTTP providers as the output limit. If the model stops because
it reached that limit, Tácito treats it as an error and does not save the cut-off text: raise `llm.max_tokens`
(the summary of a very long meeting may need it) or use a model with a larger output.

Some newer OpenAI models reject `max_tokens` and ask for `max_completion_tokens`. When an `openai-compatible` server
answers HTTP 400 and mentions `max_tokens`, Tácito retries once with `max_completion_tokens`. Nothing else is
retried.

## Safety limits

- A request has one time limit for everything (connect, headers and body), set by the role: for example 900 s for
  `summary` and `after`, 300 s for `email`, 90 s for `brief`.
- A response over 1 MB is an error.
- HTTP redirects are not followed, so a key and a transcript are never resent to another host.
- An HTTP error keeps only the status in its message (for example `anthropic: http 401`), never the response body,
  the prompt or the key.

## Checking the setup

Run with the pipeline's interpreter (`<clone>` is the folder of your clone; the system `python3` cannot import
`tacito`):

```
<clone>/pipeline/.venv/bin/python -I -m tacito doctor
```

It reports the provider and the model the `summary` role would use. For `claude-code` it checks that the binary
exists; for the HTTP providers it checks the model name, the base URL and that the secret can be read. It makes no
request and spends no tokens, so a wrong key or an unreachable server shows up on the first real summary.
