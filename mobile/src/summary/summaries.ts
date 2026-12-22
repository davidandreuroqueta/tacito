import type { Library } from "@/meetings/library";
import { summarize, type Writer } from "@/summary/summarize";

export const REFUSED = "ERR_SUMMARY_REFUSED";

export type Problem = "refused" | "failed";
export type SummaryState = { folder: string; share: number; problem?: Problem } | undefined;

const problemOf = (error: unknown): Problem =>
  error instanceof Error && "code" in error && error.code === REFUSED ? "refused" : "failed";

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
    return this.state !== undefined && this.state.problem === undefined;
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
      console.warn("summary:", error);
      this.set({ folder, share: 0, problem: problemOf(error) });
    }
  }

  private set(state: SummaryState): void {
    this.state = state;
    for (const listener of this.listeners) listener();
  }
}
