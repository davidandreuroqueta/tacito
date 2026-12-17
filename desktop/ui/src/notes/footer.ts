import { desktop } from "../lib/desktop.svelte";
import { t } from "../lib/l10n";
import type { Tab } from "../lib/notes";
import type { Notebook } from "./notebook.svelte";

const texts: Record<Tab, (notebook: Notebook) => string> = {
  before: (notebook) =>
    notebook.panel.briefLoading
      ? t("Preparing the brief from your earlier meetings…")
      : t("Brief made from your earlier meetings · stays on this computer"),
  notes: () =>
    desktop.shortcut
      ? t("Paste or drag screenshots (Ctrl+V) · %@ hides", desktop.shortcut)
      : t("Paste or drag screenshots (Ctrl+V)"),
  live: (notebook) =>
    notebook.recording
      ? t("Only answers when you ask · local transcription")
      : t("Answers saved during the meeting"),
  transcript: () =>
    desktop.hiddenWhenSharing
      ? t("Local transcript · hidden when sharing the screen")
      : t("Local transcript · visible when sharing the screen"),
  after: (notebook) =>
    notebook.panel.summary
      ? t("Your notes in ink, the AI's in grey · nothing is sent on its own")
      : t("Meeting summary · read only"),
};

export function footerText(notebook: Notebook): string {
  return notebook.footerNotice ?? texts[notebook.shownTab](notebook);
}
