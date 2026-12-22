import { reason } from "./bridge";
import { t } from "./l10n";

const SHOWN_MS = 2000;

export class Clipboard {
  copied = $state(false);
  error = $state("");

  private timer: ReturnType<typeof setTimeout> | undefined;

  async copy(said: string): Promise<void> {
    this.forget();
    try {
      await navigator.clipboard.writeText(said);
      this.copied = true;
      this.timer = setTimeout(() => (this.copied = false), SHOWN_MS);
    } catch (problem) {
      this.error = t("I could not copy it: %@", reason(problem));
    }
  }

  forget(): void {
    clearTimeout(this.timer);
    this.copied = false;
    this.error = "";
  }
}
