import { Playback, RATES, type Sound } from "@/playback/playback";

const TOTAL = 120;

function player(): { playback: Playback; calls: string[]; finishSeek: () => void } {
  const calls: string[] = [];
  let finishSeek = (): void => undefined;
  const sound: Sound = {
    play: () => calls.push("play"),
    pause: () => calls.push("pause"),
    seekTo: (seconds) => {
      calls.push(`seek ${seconds}`);
      return new Promise((resolve) => {
        finishSeek = resolve;
      });
    },
    setPlaybackRate: (rate) => calls.push(`rate ${rate}`),
  };
  return {
    playback: new Playback(sound, TOTAL),
    calls,
    finishSeek: () => {
      finishSeek();
    },
  };
}

describe("playback", () => {
  it("plays and pauses", async () => {
    const { playback, calls } = player();
    await playback.toggle();
    playback.heard({ playing: true, currentTime: 4, duration: 119.5 });
    await playback.toggle();
    expect(calls).toEqual(["play", "pause"]);
    expect(playback.current()).toEqual({ playing: true, seconds: 4, total: 119.5, rate: 1 });
  });

  it("starts again from the beginning once it is over", async () => {
    const { playback, calls, finishSeek } = player();
    playback.heard({ playing: false, currentTime: TOTAL - 0.1, duration: TOTAL });
    const starting = playback.toggle();
    finishSeek();
    await starting;
    expect(calls).toEqual(["seek 0", "play"]);
  });

  it("shows where it was asked to go until the player gets there", async () => {
    const { playback, finishSeek } = player();
    const seeking = playback.playFrom(60);
    playback.heard({ playing: false, currentTime: 3, duration: TOTAL });
    expect(playback.current().seconds).toBe(60);
    finishSeek();
    await seeking;
    playback.heard({ playing: true, currentTime: 60.2, duration: TOTAL });
    expect(playback.current().seconds).toBe(60.2);
  });

  it("does not jump outside the recording", () => {
    const { playback, calls } = player();
    void playback.jump(-10);
    void playback.seek(500);
    expect(calls).toEqual(["seek 0", `seek ${TOTAL}`]);
  });

  it("goes through every speed and back to the normal one", () => {
    const { playback, calls } = player();
    const heard = jest.fn();
    const stop = playback.subscribe(heard);
    RATES.forEach(() => {
      playback.nextRate();
    });
    stop();
    playback.nextRate();
    expect(calls.slice(0, RATES.length)).toEqual(["rate 1.25", "rate 1.5", "rate 2", "rate 0.75", "rate 1"]);
    expect(heard).toHaveBeenCalledTimes(RATES.length);
  });
});
