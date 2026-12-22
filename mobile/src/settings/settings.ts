import { asObject, asText, readJson, writeJson, type Files } from "@/files/files";

export type Settings = { name: string; shareAudio: boolean; backup: boolean; welcomed: boolean };

const PATH = "settings.json";

export class SettingsStore {
  private listeners = new Set<() => void>();
  private cached: Settings | undefined;

  constructor(private readonly files: Files) {}

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly current = (): Settings => {
    if (!this.cached) {
      const saved = asObject(readJson(this.files, PATH));
      this.cached = {
        name: asText(saved.name),
        shareAudio: saved.shareAudio !== false,
        backup: saved.backup === true,
        welcomed: saved.welcomed === true,
      };
    }
    return this.cached;
  };

  change(values: Partial<Settings>): void {
    const changed = { ...this.current(), ...values };
    writeJson(this.files, PATH, changed);
    this.cached = changed;
    for (const listener of this.listeners) listener();
  }
}
