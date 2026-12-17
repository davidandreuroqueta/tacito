import { call, on, reason, tell } from "../lib/bridge";
import { t } from "../lib/l10n";
import { header } from "../lib/meetings";
import { fields, text } from "../lib/read";
import type { AudioFiles } from "../lib/transcript";
import { type Voice, changes, readVoices, sampleOf } from "../lib/voices";

const KEY = "voice ";

export class Naming {
  folder = $state("");
  title = $state("");
  voices = $state.raw<Voice[]>([]);
  invitees = $state.raw<string[]>([]);
  typed = $state<Record<string, string>>({});
  playing = $state<string>();
  saving = $state(false);
  status = $state("");
  error = $state("");
  changed = $derived(changes(this.voices, this.typed));
  canSave = $derived(!this.saving && Object.keys(this.changed).length > 0);

  private audio: AudioFiles = {};

  follow(): () => void {
    return on("clip", (data) => {
      const key = text(fields(data)["key"]) ?? "";
      this.playing = key.startsWith(KEY) ? key.slice(KEY.length) : undefined;
    });
  }

  async load(folder: string): Promise<void> {
    if (folder !== this.folder) this.saving = false;
    this.folder = folder;
    this.status = "";
    this.error = "";
    try {
      const read = fields(await call("meeting.read", { folder }));
      if (this.folder !== folder) return;
      this.receive(read);
    } catch (problem) {
      this.error = reason(problem);
    }
  }

  private receive(read: Record<string, unknown>): void {
    const file = readVoices(read["voices"]);
    this.title = header(fields(read["meta"]), text(read["name"]) ?? "").title;
    this.audio = fields(read["audio"]) as AudioFiles;
    this.voices = file?.voices ?? [];
    this.invitees = file?.invitees ?? [];
    this.typed = Object.fromEntries(this.voices.map((voice) => [voice.id, voice.name ?? ""]));
    if (!file)
      this.error = t(
        "This meeting has no separated voices (it predates the feature or the separation failed).",
      );
  }

  async play(voice: Voice): Promise<void> {
    if (this.playing === voice.id) {
      this.stop();
      return;
    }
    const cue = sampleOf(voice, this.audio);
    if (!cue) {
      this.error = t("The audio of this recording is no longer there.");
      return;
    }
    this.playing = voice.id;
    try {
      await call("clip.play", { folder: this.folder, ...cue, key: KEY + voice.id });
    } catch (problem) {
      this.playing = undefined;
      this.error = reason(problem);
    }
  }

  stop(): void {
    this.playing = undefined;
    tell("clip.stop");
  }

  async store(): Promise<void> {
    if (!this.canSave) return;
    const folder = this.folder;
    const names = $state.snapshot(this.changed);
    if (this.playing) this.stop();
    this.saving = true;
    this.error = "";
    this.status = t("Saving and rebuilding the transcript…");
    const failure = await call("meeting.names", { folder, names }).then(() => undefined, reason);
    if (this.folder !== folder) return;
    await this.load(folder);
    this.saving = false;
    if (failure === undefined) this.status = t("Saved. The transcript now has the names.");
    else this.error = t("I could not save everything: ") + failure + t(". Press Save again.");
  }
}

export const naming = new Naming();
