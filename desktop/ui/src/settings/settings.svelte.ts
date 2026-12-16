import { SvelteSet } from "svelte/reactivity";
import { call, reason } from "../lib/bridge";
import { t } from "../lib/l10n";
import {
  type Models,
  type Preset,
  type Settings,
  type Trial,
  type Usage,
  presetOf,
  readModels,
  readSettings,
  readTrial,
  readUsage,
} from "../lib/settings";

export type Page = "general" | "recording" | "transcription" | "ai" | "plugins" | "permissions";
export const PAGES: Page[] = ["general", "recording", "transcription", "ai", "plugins", "permissions"];

export function pageTitle(page: Page): string {
  return {
    general: t("General"),
    recording: t("Recording"),
    transcription: t("Transcription"),
    ai: t("Artificial intelligence"),
    plugins: t("Plugins"),
    permissions: t("Permissions"),
  }[page];
}

export class SettingsState {
  page = $state<Page>("general");
  values = $state.raw<Settings>();
  error = $state("");
  saving = new SvelteSet<string>();
  trial = $state.raw<Trial>();
  trying = $state(false);
  models = $state.raw<Models>();
  listing = $state(false);
  usage = $state.raw<Usage>();
  model = $derived(this.values?.model);
  preset = $derived(this.model ? presetOf(this.model) : undefined);

  show(page: Page): void {
    this.page = page;
  }

  async load(): Promise<void> {
    try {
      this.values = readSettings(await call("settings.get")) ?? this.values;
      this.error = "";
    } catch (problem) {
      this.error = t("I could not read the settings: %@", reason(problem));
    }
  }

  private async save(key: string, method: string, given: Record<string, unknown>): Promise<boolean> {
    this.saving.add(key);
    try {
      this.values = readSettings(await call(method, given)) ?? this.values;
      this.error = "";
      return true;
    } catch (problem) {
      this.error = t("I could not save it: %@", reason(problem));
      return false;
    } finally {
      this.saving.delete(key);
    }
  }

  set(key: string, value: string | boolean | null): Promise<boolean> {
    return this.save(key, "settings.set", { key, value });
  }

  setSecret(provider: string, value: string | undefined): Promise<boolean> {
    return this.save(`secret-${provider}`, "settings.secret", { provider, ...(value ? { value } : {}) });
  }

  async choose(preset: Preset): Promise<void> {
    this.trial = undefined;
    this.models = undefined;
    const compatible = preset.provider === "openai-compatible";
    if (compatible && preset.url && !(await this.set("llm.openai_compatible.base_url", preset.url))) return;
    await this.set("llm.provider", preset.provider);
  }

  async tryModel(): Promise<void> {
    this.trying = true;
    this.trial = undefined;
    try {
      this.trial = readTrial(await call("settings.test"));
    } catch (problem) {
      this.trial = { works: false, detail: reason(problem), seconds: 0 };
    }
    this.trying = false;
    await this.readUsage();
  }

  async listModels(): Promise<void> {
    const model = this.model;
    if (!model || this.listing) return;
    this.listing = true;
    const compatible = model.provider === "openai-compatible";
    const given = { provider: model.provider, ...(compatible ? { base_url: model.compatible.url } : {}) };
    try {
      this.models = readModels(await call("settings.models", given));
    } catch (problem) {
      this.models = { names: [], error: reason(problem) };
    }
    this.listing = false;
  }

  async readUsage(): Promise<void> {
    const read = await call("settings.usage").catch(() => undefined);
    if (read !== undefined) this.usage = readUsage(read);
  }
}

export const settings = new SettingsState();
