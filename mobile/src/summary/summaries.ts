import type { Library } from "@/meetings/library";
import { summarize, type Writer } from "@/summary/summarize";

export type SummaryState = { folder: string; share: number; error?: string } | undefined;

export class Summaries {
  private listeners = new Set<() => void>();
  private state: SummaryState;

  constructor(
    private readonly library: Library,
    private readonly ready: () => boolean,
    private readonly writer: () => Writer,
  ) {}

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly current = (): SummaryState => this.state;

  private busy(): boolean {
    return this.state !== undefined && this.state.error === undefined;
  }

  async write(folder: string): Promise<void> {
    const turns = this.library.turns(folder);
    if (this.busy() || turns.length === 0 || !this.ready()) return;
    this.set({ folder, share: 0 });
    try {
      const summary = await summarize(turns, this.library.notes(folder), this.writer(), (share) => {
        this.set({ folder, share });
      });
      this.library.summarized(folder, summary);
      this.set(undefined);
    } catch (error) {
      this.set({ folder, share: 0, error: error instanceof Error ? error.message : String(error) });
    }
  }

  private set(state: SummaryState): void {
    this.state = state;
    for (const listener of this.listeners) listener();
  }
}
