import { type Component, mount } from "svelte";
import "./brand.css";
import { listenToDesktop } from "./lib/bridge";
import { desktop } from "./lib/desktop.svelte";
import { type Language, loadLanguage } from "./lib/l10n";
import { type Fields, fields } from "./lib/read";

type Window = Component;
const windows: Record<string, () => Promise<{ default: Window }>> = {
  main: () => import("./main/MainWindow.svelte"),
  notes: () => import("./notes/NotesWindow.svelte"),
  prompt: () => import("./prompt/PromptWindow.svelte"),
  notice: () => import("./prompt/PromptWindow.svelte"),
  voices: () => import("./voices/VoicesWindow.svelte"),
};

const query = new URLSearchParams(location.search);

async function open(window: string): Promise<void> {
  const target = document.getElementById("app");
  const component = await windows[window]?.();
  if (!target || !component) throw new Error(`unknown window: ${window}`);
  mount(component.default, { target });
}

function languageOf(code: unknown): Language {
  return code === "es" ? "es" : "en";
}

async function speak(language: Language): Promise<void> {
  await loadLanguage(language);
  document.documentElement.lang = language;
}

async function capture(name: string): Promise<void> {
  const language = languageOf(query.get("lang"));
  await speak(language);
  const { perform } = await import("./capture");
  await perform(name, language, open);
}

async function run(window: string): Promise<void> {
  document.documentElement.dataset["corners"] = query.get("corners") ?? "round";
  desktop.opened = JSON.parse(query.get("opened") ?? "{}") as Fields;
  await listenToDesktop();
  const state = fields(await desktop.follow(window));
  await speak(languageOf(state["language"]));
  await open(window);
}

const scene = query.get("capture");
void (scene ? capture(scene) : run(query.get("window") ?? "main"));
