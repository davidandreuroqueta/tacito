import { call, reason } from "../lib/bridge";
import { t } from "../lib/l10n";
import { fields, texts } from "../lib/read";

export class Dictionary {
  terms = $state.raw<string[]>([]);
  base = $state.raw<string[]>([]);
  typed = $state("");
  busy = $state(false);
  loaded = $state(false);
  error = $state("");
  canAdd = $derived(this.typed.trim() !== "" && !this.busy);

  private async change(method: string, given: Record<string, unknown> = {}): Promise<void> {
    this.busy = true;
    try {
      const read = fields(await call(method, given));
      this.terms = texts(read["terms"]);
      this.base = texts(read["base"]);
      this.error = "";
    } catch (problem) {
      this.error = t("I could not update the dictionary: %@", reason(problem));
    }
    this.busy = false;
    this.loaded = true;
  }

  load(): void {
    if (!this.loaded) void this.change("glossary.list");
  }

  add(): void {
    if (!this.canAdd) return;
    const term = this.typed.trim();
    this.typed = "";
    void this.change("glossary.add", { term });
  }

  remove(term: string): void {
    void this.change("glossary.remove", { term });
  }
}

export const dictionary = new Dictionary();
