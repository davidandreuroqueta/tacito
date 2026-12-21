import { beforeEach, expect, it } from "vitest";
import { type Answer, useBackend } from "../src/lib/bridge";
import { SettingsState } from "../src/settings/settings.svelte";

type Params = Record<string, unknown>;

const OLLAMA = "http://localhost:11434/v1";
let calls: string[] = [];
let llm = { provider: "", url: "", model: "" };
let failure = "";

function settings(): Answer {
  return {
    settings: {
      llm: {
        provider: llm.provider,
        models: { default: llm.model },
        effective: { summary: llm.model },
        openai_compatible: { base_url: llm.url },
      },
    },
  };
}

function write(key: unknown, value: unknown): void {
  if (key === "llm.provider") llm = { ...llm, provider: String(value), model: "" };
  if (key === "llm.openai_compatible.base_url") llm = { ...llm, url: String(value), model: "" };
  if (key === "llm.models.default") llm.model = String(value);
}

async function answer(method: string, params: Params): Promise<Answer> {
  await new Promise((resolve) => setTimeout(resolve, method === "settings.models" ? 20 : 1));
  calls.push([method, params["key"] ?? params["base_url"], params["value"]].filter(Boolean).join(" "));
  if (failure && method === "settings.set") throw new Error(failure);
  write(params["key"], params["value"]);
  if (method === "settings.models") return { models: ["llama3.1"], suggested: "llama3.1" };
  if (method === "settings.test") return { working: llm.model !== "", detail: llm.model, seconds: 1 };
  return method === "settings.usage" ? {} : settings();
}

async function opened(provider: string, url: string, model: string): Promise<SettingsState> {
  llm = { provider, url, model };
  const state = new SettingsState();
  await state.load();
  calls = [];
  return state;
}

beforeEach(() => {
  failure = "";
  useBackend({
    call: answer,
    chooseCalendar: async () => null,
    picture: async () => "",
    close: () => undefined,
    fit: () => undefined,
  });
});

it("tries the connection only when everything typed is saved", async () => {
  const state = await opened("openai-compatible", "https://api.openai.com/v1", "gpt");
  void state.setServer("llm.openai_compatible.base_url", OLLAMA);
  await state.tryModel();
  expect(calls).toEqual([
    `settings.set llm.openai_compatible.base_url ${OLLAMA}`,
    `settings.models ${OLLAMA}`,
    "settings.set llm.models.default llama3.1",
    "settings.test",
    "settings.usage",
  ]);
  expect(state.trial?.works).toBe(true);
});

it("does not try an old connection when the new one could not be saved", async () => {
  const state = await opened("openai-compatible", OLLAMA, "llama3.1");
  failure = "invalid address";
  void state.setServer("llm.openai_compatible.base_url", "nope");
  await state.tryModel();
  expect(calls).not.toContain("settings.test");
  expect([state.trial?.works, state.trial?.detail]).toEqual([false, "I could not save it: invalid address"]);
});

it("does not show the models of a server that is no longer chosen", async () => {
  const state = await opened("claude-code", OLLAMA, "haiku");
  const late = state.listModels();
  llm = { provider: "openai-compatible", url: OLLAMA, model: "llama3.1" };
  await state.load();
  await late;
  expect(calls.filter((call) => call.startsWith("settings.models"))).toEqual([
    "settings.models",
    `settings.models ${OLLAMA}`,
  ]);
  expect(state.listing).toBe(false);
});
