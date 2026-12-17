import { memoryFiles } from "@/files/memoryFiles";
import { Library } from "@/meetings/library";
import { TranscriptionQueue } from "@/transcription/queue";
import { transcribe, type Tools } from "@/transcription/transcribe";

const VISIT = { id: "one", title: "Visit", project: "", system: "android" };
const LENGTH = 70;

function recordedMeeting() {
  const library = new Library(memoryFiles());
  const folder = library.begin(new Date(), VISIT);
  library.recorded(folder, LENGTH);
  return { library, folder };
}

function tools(changes: Partial<Tools> = {}): Tools {
  return {
    slice: (_, start, longest) => {
      const end = Math.min(LENGTH, start + longest);
      return Promise.resolve({
        wav: `${start}.wav`,
        end,
        last: end === LENGTH,
        peak: start === 30 ? 0 : 0.5,
      });
    },
    listen: (wav) => Promise.resolve(` Said in ${wav} `),
    keepGoing: () => true,
    ...changes,
  };
}

describe("transcribe", () => {
  it("listens to each slice and skips silence", async () => {
    const { library, folder } = recordedMeeting();
    const through: number[] = [];
    const outcome = await transcribe(library, folder, "Room", tools(), (seconds) => through.push(seconds));
    expect(outcome).toBe("finished");
    expect(through).toEqual([0, 30, 60]);
    expect(library.turns(folder).map((turn) => turn.text)).toEqual(["Said in 0.wav Said in 60.wav"]);
  });

  it("stops when asked and continues where it was", async () => {
    const { library, folder } = recordedMeeting();
    const heard: string[] = [];
    const listen = (wav: string) => {
      heard.push(wav);
      return Promise.resolve(heard.length === 2 ? undefined : "Fine.");
    };
    expect(await transcribe(library, folder, "Room", tools({ listen }), jest.fn())).toBe("paused");
    expect(library.meeting(folder)?.state).toBe("recorded");
    expect(await transcribe(library, folder, "Room", tools({ listen }), jest.fn())).toBe("finished");
    expect(heard).toEqual(["0.wav", "60.wav", "60.wav"]);
    expect(library.turns(folder)[0]?.text).toBe("Fine. Fine.");
  });

  it("does not start while it may not run", async () => {
    const { library, folder } = recordedMeeting();
    const listen = jest.fn();
    const paused = tools({ keepGoing: () => false, listen });
    expect(await transcribe(library, folder, "Room", paused, jest.fn())).toBe("paused");
    expect(listen).not.toHaveBeenCalled();
  });
});

describe("queue", () => {
  it("works through the meetings, oldest first, one run at a time", async () => {
    const { library, folder } = recordedMeeting();
    const later = library.begin(new Date(Date.now() + 120_000), VISIT);
    library.recorded(later, LENGTH);
    const done: string[] = [];
    const queue = new TranscriptionQueue(
      library,
      (next, onProgress) => {
        onProgress(1);
        expect(queue.current()).toEqual({ folder: next, seconds: 1 });
        done.push(next);
        library.transcribed(next, [], "engine");
        return Promise.resolve("finished");
      },
      () => true,
    );
    expect(queue.run()).toBe(queue.run());
    await queue.run();
    expect(done).toEqual([folder, later]);
    expect([queue.current(), queue.waiting()]).toEqual([undefined, undefined]);
  });

  it("marks a meeting that fails and stops when paused", async () => {
    const { library, folder } = recordedMeeting();
    const failing = new TranscriptionQueue(
      library,
      () => Promise.reject(new Error("no memory")),
      () => true,
    );
    await failing.run();
    expect(library.meeting(folder)).toMatchObject({ state: "error", error: "no memory" });
    library.files.writeText(library.path(folder, "room.m4a"), "audio");
    library.retry(folder);
    const work = jest.fn(() => Promise.resolve("paused" as const));
    const seen = jest.fn();
    const pausing = new TranscriptionQueue(library, work, () => true);
    const stop = pausing.subscribe(seen);
    await pausing.run();
    stop();
    expect(work).toHaveBeenCalledTimes(1);
    expect(seen).toHaveBeenCalled();
  });
});
