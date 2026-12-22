export type Sound = {
  play: () => void;
  pause: () => void;
  seekTo: (seconds: number) => Promise<void>;
  setPlaybackRate: (rate: number) => void;
};

export type Moment = { playing: boolean; seconds: number; total: number; rate: number };

export type Heard = { playing: boolean; currentTime: number; duration: number };

export const RATES = [1, 1.25, 1.5, 2, 0.75];
export const JUMP = 10;
const ALMOST_OVER = 0.4;

export class Playback {
  private listeners = new Set<() => void>();
  private state: Moment;
  private seeks = 0;

  constructor(
    private readonly sound: Sound,
    total: number,
  ) {
    this.state = { playing: false, seconds: 0, total, rate: RATES[0] ?? 1 };
  }

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly current = (): Moment => this.state;

  heard({ playing, currentTime, duration }: Heard): void {
    const seconds = this.seeks > 0 ? this.state.seconds : currentTime;
    this.set({ ...this.state, playing, seconds, total: duration || this.state.total });
  }

  async toggle(): Promise<void> {
    const { playing, seconds, total } = this.state;
    if (playing) {
      this.sound.pause();
      return;
    }
    if (total > 0 && seconds >= total - ALMOST_OVER) await this.seek(0);
    this.sound.play();
  }

  async playFrom(seconds: number): Promise<void> {
    await this.seek(seconds);
    this.sound.play();
  }

  async seek(seconds: number): Promise<void> {
    const target = Math.min(Math.max(0, seconds), this.state.total);
    this.set({ ...this.state, seconds: target });
    this.seeks += 1;
    try {
      await this.sound.seekTo(target);
    } finally {
      this.seeks -= 1;
    }
  }

  jump(seconds: number): Promise<void> {
    return this.seek(this.state.seconds + seconds);
  }

  nextRate(): void {
    const rate = RATES[(RATES.indexOf(this.state.rate) + 1) % RATES.length] ?? 1;
    this.sound.setPlaybackRate(rate);
    this.set({ ...this.state, rate });
  }

  private set(state: Moment): void {
    this.state = state;
    for (const listener of this.listeners) listener();
  }
}
