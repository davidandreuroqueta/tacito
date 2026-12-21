import type { Library } from "@/meetings/library";
import type { Outcome } from "@/transcription/transcribe";

export type QueueState = { folder: string; seconds: number } | undefined;

type Work = (folder: string, onProgress: (seconds: number) => void) => Promise<Outcome>;

export class TranscriptionQueue {
  private listeners = new Set<() => void>();
  private state: QueueState;
  private running: Promise<void> | undefined;

  constructor(
    private readonly library: Library,
    private readonly work: Work,
    private readonly ready: () => boolean,
  ) {}

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly current = (): QueueState => this.state;

  waiting(): string | undefined {
    return this.library
      .meetings()
      .filter((meeting) => meeting.state === "recorded" && meeting.hasAudio)
      .at(-1)?.folder;
  }

  run(): Promise<void> {
    this.running ??= this.all().finally(() => {
      this.running = undefined;
      this.set(undefined);
    });
    return this.running;
  }

  private async all(): Promise<void> {
    for (let next = this.waiting(); next && this.ready(); next = this.waiting()) {
      if ((await this.one(next)) === "paused") return;
    }
  }

  private async one(folder: string): Promise<Outcome> {
    try {
      return await this.work(folder, (seconds) => {
        this.set({ folder, seconds });
      });
    } catch (error) {
      this.library.failed(folder, error instanceof Error ? error.message : String(error));
      return "finished";
    }
  }

  private set(state: QueueState): void {
    this.state = state;
    for (const listener of this.listeners) listener();
  }
}
