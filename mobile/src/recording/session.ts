import type { Library } from "@/meetings/library";

export type DeviceStatus = { recording: boolean; seconds: number; level: number };

export type Device = {
  start: (folder: string) => Promise<void>;
  pause: () => void;
  resume: () => void;
  stop: () => Promise<void>;
  status: () => DeviceStatus;
};

export type Phase = "idle" | "starting" | "recording" | "paused" | "interrupted" | "closing";

export type SessionState = {
  phase: Phase;
  folder: string;
  seconds: number;
  levels: number[];
  silent: boolean;
};

export const LEVELS = 64;
export const TICK_MS = 100;
const FLOOR_DB = -50;
const SILENCE_DB = -70;
const SILENT_AFTER = 10;

const IDLE: SessionState = { phase: "idle", folder: "", seconds: 0, levels: [], silent: false };

export const loudness = (decibels: number): number => Math.min(1, Math.max(0, 1 - decibels / FLOOR_DB)) ** 2;

type Close = (folder: string, warnings: string[]) => Promise<void>;

export class RecordingSession {
  private listeners = new Set<() => void>();
  private state = IDLE;
  private heardAt = 0;
  private cuts = 0;

  constructor(
    private readonly library: Library,
    private readonly device: Device,
    private readonly close: Close,
  ) {}

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly current = (): SessionState => this.state;

  readonly busy = (): boolean => this.state.phase !== "idle";

  async start(meeting: { id: string; title: string; project: string; system: string }): Promise<string> {
    if (this.busy()) return this.state.folder;
    const folder = this.library.begin(new Date(), meeting);
    this.heardAt = 0;
    this.cuts = 0;
    this.set({ ...IDLE, phase: "starting", folder });
    try {
      await this.device.start(folder);
      this.set({ ...this.state, phase: "recording" });
    } catch (error) {
      this.set(IDLE);
      this.library.remove(folder);
      throw error;
    }
    return folder;
  }

  pause(): void {
    if (this.state.phase !== "recording") return;
    this.device.pause();
    this.set({ ...this.state, phase: "paused", levels: [] });
  }

  resume(): void {
    if (this.state.phase !== "paused" && this.state.phase !== "interrupted") return;
    this.device.resume();
    this.heardAt = this.state.seconds;
    if (this.device.status().recording) this.set({ ...this.state, phase: "recording", silent: false });
  }

  tick(): void {
    if (this.state.phase === "interrupted") {
      this.noticeSystemResume();
      return;
    }
    if (this.state.phase !== "recording") return;
    const { recording, seconds, level } = this.device.status();
    if (!recording) {
      this.cuts += 1;
      this.set({ ...this.state, phase: "interrupted", levels: [] });
      return;
    }
    if (level > SILENCE_DB) this.heardAt = seconds;
    const levels = [...this.state.levels, loudness(level)].slice(-LEVELS);
    this.set({ ...this.state, seconds, levels, silent: seconds - this.heardAt > SILENT_AFTER });
  }

  async finish(interruption: string): Promise<string> {
    const { folder, phase } = this.state;
    if (phase === "idle" || phase === "starting" || phase === "closing") return folder;
    this.set({ ...this.state, phase: "closing", levels: [] });
    try {
      await this.device.stop();
      await this.close(folder, this.cuts > 0 ? [interruption] : []);
    } catch (error) {
      this.library.failed(folder, error instanceof Error ? error.message : String(error));
    } finally {
      this.set(IDLE);
    }
    return folder;
  }

  private noticeSystemResume(): void {
    const { recording, seconds } = this.device.status();
    if (!recording) return;
    this.heardAt = seconds;
    this.set({ ...this.state, phase: "recording", seconds, silent: false });
  }

  private set(state: SessionState): void {
    this.state = state;
    for (const listener of this.listeners) listener();
  }
}
