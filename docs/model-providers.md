# Model providers

Tácito calls a language model for six jobs, called roles:

| Role | What it writes |
|---|---|
| `summary` | `summary.md` after a meeting is transcribed |
| `after` | `summary.json`: sections by template, tasks and untouched goals |
| `email` | the follow-up email draft (`email.md`) |
| `live` | answers and the passive panel while a meeting is recorded |
| `brief` | the brief before a meeting (`brief event`) |
| `ask` | the answers of Ask Tácito (`ask`); it uses the model of `live` |

You choose where those calls go with `llm.provider`. Recording, transcription, voices and search need no model; set
`summary.enabled` to `false` to skip the summary step. What each provider
receives is listed in [privacy.md](privacy.md); all settings are in [configuration.md](configuration.md).

## The three providers

### `claude-code` (default)

Runs the `claude` command of [Claude Code](https://claude.com/claude-code) in an empty temporary folder with no tools
and no MCP servers (`claude -p --model <model> --tools "" --strict-mcp-config --output-format json`), so it uses
your own Claude Code login. What Tácito tells the model goes through standard input and through a private temporary file
(`--system-prompt-file`), never through the arguments, which other programs on the computer can see. A one-off call adds `--no-session-persistence`, so Claude Code keeps no copy of it; a chat
of Ask Tácito is the exception (see "Chat sessions"). It also skips your user settings and every hook (`--setting-sources project --settings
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

## What each provider costs and where it runs

| Provider | Where the model runs | What you pay |
|---|---|---|
| `claude-code` | Anthropic, through your Claude Code login | Your Claude subscription (Pro, Max, Team) counts the calls against its usage limits; there is no bill per call. With an API key login, Anthropic bills the tokens |
| `anthropic` | Anthropic | Every call is billed per token to the API key. Prompt caching makes follow-up questions of a chat cheaper |
| `openai-compatible`, remote (OpenAI, OpenRouter) | The provider's servers | Every call is billed per token, and a chat resends the whole conversation on every question |
| `openai-compatible`, local (Ollama, LM Studio) | Your Mac | Nothing but electricity; no text leaves the Mac |

`python -m tacito usage` shows what the calls used (see "Usage log").

Base URLs for `llm.openai_compatible.base_url`:

| Service | `base_url` | Key |
|---|---|---|
| OpenAI | `https://api.openai.com/v1` | needed |
| OpenRouter | `https://openrouter.ai/api/v1` | needed |
| Ollama | `http://localhost:11434/v1` | none |
| LM Studio | `http://localhost:1234/v1` | none |

`python -m tacito models --provider openai-compatible --base-url <url>` lists the models a server offers before you
save it (see `models` in [data-format.md](data-format.md)).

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

Changing the provider, or the server of `openai-compatible`, in Settings clears `llm.models`: a model name of one provider
means nothing to another. With Ollama and LM Studio, Tácito then takes the first model they offer; with any other
server, it asks you to choose one. If you edit `config.json` by hand, change the models too.

## Chat sessions

Ask Tácito keeps one session per chat (`ask --session ID`): the meetings are sent once, and a follow-up question
sends only the question and any meeting the chat has not seen yet.

- `claude-code` resumes the same Claude Code session (`--session-id` on the first question, `--resume` after), run in
  the fixed folder `~/Library/Caches/Tacito/claude-workdir`.
- `anthropic` resends the conversation with prompt-cache breakpoints, so the meetings are read from the cache.
- `openai-compatible` resends the conversation: free on a local server, billed every turn on a remote one.

A chat never grows without limit: past 150000 characters or 20 questions, or when you change the provider or the
model, the next question starts a fresh session with the meetings it needs, and the answer says so (`reset: true`).
`ask --end-session ID` deletes the session file. Details in [data-format.md](data-format.md).

## Usage log

Every model call, of every role and provider, adds one line to `~/Library/Application Support/Tacito/usage.jsonl`:
when, role, provider, model, seconds, characters in and out, tokens (in, out, read from the cache), cost in USD when
the provider reports it, and whether it worked. Never the prompt or the answer. The file is cut to its last 5000
lines. `python -m tacito usage [--days N]` sums it by role and provider.

- `claude-code` reports tokens and `total_cost_usd`. On a subscription that cost is what the tokens would cost on the
  API, a measure of use, not a charge.
- `anthropic` reports tokens; the cost is left empty.
- `openai-compatible` reports tokens when the server sends them; OpenRouter also sends the cost.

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
