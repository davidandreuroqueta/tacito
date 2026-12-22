import { bring, openedFile, takeIncoming } from "@/recording/incoming";
import { memoryFiles } from "@/files/memoryFiles";
import { Library } from "@/meetings/library";
import { closeRecording, recoverUnfinished, type Archiver } from "@/recording/close";
import { loudness, RecordingSession, type Device, type DeviceStatus } from "@/recording/session";

const VISIT = { id: "one", title: "Visit", project: "", system: "android" };
const SPEECH = -20;
const NOTHING = -160;

class FakeDevice implements Device {
  now: DeviceStatus = { recording: false, seconds: 0, level: SPEECH };
  broken = false;
  start = (): Promise<void> => {
    if (this.broken) return Promise.reject(new Error("busy"));
    this.now = { ...this.now, recording: true };
    return Promise.resolve();
  };
  pause = (): void => void (this.now = { ...this.now, recording: false });
  resume = (): void => {
    if (!this.broken) this.now = { ...this.now, recording: true };
  };
  stop = (): Promise<void> => (this.broken ? Promise.reject(new Error("lost")) : Promise.resolve());
  status = (): DeviceStatus => this.now;
}

function setUp() {
  const library = new Library(memoryFiles());
  const device = new FakeDevice();
  const close = jest.fn((folder: string, warnings: string[]) => {
    library.recorded(folder, 60, warnings);
    return Promise.resolve();
  });
  return { library, device, close, session: new RecordingSession(library, device, close) };
}

describe("recording session", () => {
  it("records, pauses and finishes", async () => {
    const { session, device, library } = setUp();
    const folder = await session.start(VISIT);
    device.now = { ...device.now, seconds: 2 };
    session.tick();
    expect(session.current()).toMatchObject({ phase: "recording", seconds: 2, levels: [loudness(SPEECH)] });
    session.pause();
    session.tick();
    expect(session.current().phase).toBe("paused");
    session.resume();
    expect(session.current().phase).toBe("recording");
    expect(await session.finish("gap")).toBe(folder);
    expect(library.meeting(folder)).toMatchObject({ state: "recorded", warnings: [] });
    expect(session.busy()).toBe(false);
  });

  it("does not ask the microphone for its state before it has started", async () => {
    const { session, device } = setUp();
    const asked = jest.spyOn(device, "status");
    const starting = session.start(VISIT);
    session.tick();
    expect(asked).not.toHaveBeenCalled();
    await starting;
    expect(session.current().phase).toBe("recording");
  });

  it("starts only one recording at a time", async () => {
    const { session, library } = setUp();
    expect(await session.start(VISIT)).toBe(await session.start(VISIT));
    expect(library.meetings()).toHaveLength(1);
  });

  it("leaves no meeting behind when the microphone does not start", async () => {
    const { session, device, library } = setUp();
    device.broken = true;
    await expect(session.start(VISIT)).rejects.toThrow("busy");
    expect(library.meetings()).toEqual([]);
    expect(session.busy()).toBe(false);
  });

  it("notices a call, waits for the microphone and warns about the gap", async () => {
    const { session, device, library } = setUp();
    const folder = await session.start(VISIT);
    device.pause();
    session.tick();
    expect(session.current().phase).toBe("interrupted");
    device.broken = true;
    session.resume();
    expect(session.current().phase).toBe("interrupted");
    device.broken = false;
    session.resume();
    expect(session.current().phase).toBe("recording");
    await session.finish("gap");
    expect(library.meeting(folder)?.warnings).toEqual(["gap"]);
  });

  it("shows the recording again when the system resumes the microphone by itself after a call", async () => {
    const { session, device } = setUp();
    await session.start(VISIT);
    device.pause();
    session.tick();
    expect(session.current().phase).toBe("interrupted");
    session.tick();
    expect(session.current().phase).toBe("interrupted");
    device.now = { recording: true, seconds: 30, level: SPEECH };
    session.tick();
    expect(session.current()).toMatchObject({ phase: "recording", seconds: 30, silent: false });
  });

  it("tells when nothing has been heard for a while", async () => {
    const { session, device } = setUp();
    await session.start(VISIT);
    device.now = { recording: true, seconds: 11, level: NOTHING };
    session.tick();
    expect(session.current().silent).toBe(true);
    device.now = { recording: true, seconds: 12, level: SPEECH };
    session.tick();
    expect(session.current().silent).toBe(false);
  });

  it("keeps the meeting as failed when it cannot be closed", async () => {
    const { session, device, library } = setUp();
    const folder = await session.start(VISIT);
    device.broken = true;
    await session.finish("gap");
    expect(library.meeting(folder)).toMatchObject({ state: "error", error: "lost" });
    expect(await session.finish("gap")).toBe("");
  });

  it("measures loudness between zero and one", () => {
    expect([loudness(0), loudness(-25), loudness(NOTHING)]).toEqual([1, 0.25, 0]);
  });
});

describe("closing a recording", () => {
  const raw = (folder: string): string => `Audio/${folder}.aac`;

  function archiverFor(library: Library): Archiver {
    return {
      archive: (source, destination) => {
        const at = (uri: string): string => uri.replace("memory:///", "");
        library.files.writeText(at(destination), library.files.readText(at(source)));
        return Promise.resolve();
      },
      seconds: () => Promise.resolve(90),
    };
  }

  it("archives the audio and then deletes the raw file", async () => {
    const library = new Library(memoryFiles());
    const folder = library.begin(new Date(), VISIT);
    library.files.writeText(raw(folder), "sound");
    await closeRecording(library, folder, raw(folder), archiverFor(library));
    expect(library.files.readText(library.path(folder, "room.m4a"))).toBe("sound");
    expect(library.files.exists(raw(folder))).toBe(false);
    expect(library.meeting(folder)).toMatchObject({ state: "recorded", seconds: 90 });
  });

  it("recovers what was recorded when the app was closed, and keeps the raw file if it cannot", async () => {
    const library = new Library(memoryFiles());
    const saved = library.begin(new Date(), VISIT);
    const lost = library.begin(new Date(), VISIT);
    library.files.writeText(raw(saved), "sound");
    expect(await recoverUnfinished(library, raw, archiverFor(library), "closed")).toBe(2);
    expect(library.meeting(saved)).toMatchObject({ state: "recorded", warnings: ["closed"] });
    expect(library.meeting(lost)?.state).toBe("error");
  });
});

describe("audio that comes from another app", () => {
  it("takes only the copies the system makes for Tácito", () => {
    const inbox = "file:///private/var/mobile/tmp/tacito-Inbox/Visit%20to%20Acme.m4a";
    expect(openedFile(inbox)).toEqual({ uri: inbox, name: "Visit to Acme.m4a" });
    expect(openedFile("content://media/external/audio/1234")).toEqual({
      uri: "content://media/external/audio/1234",
      name: "",
    });
    expect(openedFile("file:///data/user/0/tacito/files/settings.json")).toBeUndefined();
    expect(openedFile("tacito://record")).toBeUndefined();
  });

  it("hands it over once", () => {
    const audio = { uri: "file:///one.m4a", name: "one.m4a" };
    bring(audio);
    expect([takeIncoming(), takeIncoming()]).toEqual([audio, undefined]);
  });
});
