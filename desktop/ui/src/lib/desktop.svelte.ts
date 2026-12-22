import { type Answer, call, on } from "./bridge";
import { fields, flag, isFields, number, rows, text, texts } from "./read";

export type Phase = "listening" | "asking" | "recording" | "transcribing" | "paused";

const DRIFT_MS = 1500;

export class DesktopState {
  raw = $state.raw<Record<string, unknown>>({});
  opened = $state.raw<Record<string, unknown>>({});

  phase = $derived((text(this.raw["phase"]) ?? "listening") as Phase);
  recording = $derived(isFields(this.raw["recording"]) ? this.raw["recording"] : undefined);
  question = $derived(isFields(this.raw["question"]) ? this.raw["question"] : undefined);
  notebook = $derived(isFields(this.raw["notebook"]) ? this.raw["notebook"] : undefined);
  preferences = $derived(fields(this.raw["preferences"]));
  now = $state.raw(new Date());
  seconds = $state(0);
  me = $derived(text(this.raw["me"]) ?? "");
  showsTranscript = $derived(flag(this.preferences["show_live_transcript"]));
  hiddenWhenSharing = $derived(
    this.raw["system"] === "windows" && flag(this.preferences["hidden_when_sharing"]),
  );
  windows = $derived(this.raw["system"] === "windows");
  shortcut = $derived(text(this.raw["shortcut"]) ?? "");
  canRecord = $derived(flag(this.raw["can_record"]));
  error = $derived(text(this.raw["error"]) ?? "");
  pending = $derived(number(this.raw["pending"]) ?? 0);
  upcoming = $derived(rows(this.raw["upcoming"]));
  checks = $derived(rows(this.raw["checks"]));
  recordsScreen = $derived(!this.checks.some((row) => row["id"] === "screen" && row["state"] === "denied"));
  choices = $derived(texts(this.recording?.["choices"]));

  private since: number | undefined;
  private timer: ReturnType<typeof setInterval> | undefined;

  receive(state: unknown): void {
    this.raw = fields(state);
    this.followClock(number(this.recording?.["seconds"]));
  }

  private followClock(seconds: number | undefined): void {
    if (seconds === undefined) {
      clearInterval(this.timer);
      this.timer = undefined;
      this.since = undefined;
      this.seconds = 0;
      return;
    }
    const since = Date.now() - seconds * 1000;
    if (this.since === undefined || Math.abs(this.since - since) > DRIFT_MS) this.since = since;
    this.timer ??= setInterval(() => this.beat(), 1000);
    this.beat();
  }

  private beat(): void {
    this.now = new Date();
    this.seconds = Math.max(0, (Date.now() - (this.since ?? Date.now())) / 1000);
  }

  async follow(window: string): Promise<Answer> {
    on("state", (state) => this.receive(state));
    on("shown", (opened) => (this.opened = fields(opened)));
    const state = await call("window.ready", { window });
    this.receive(state);
    return state;
  }
}

export const desktop = new DesktopState();
