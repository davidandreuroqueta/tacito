import { memoryFiles } from "@/files/memoryFiles";
import { Library } from "@/meetings/library";
import { cleanTitle, clock, folderName, isoLocal, longClock } from "@/meetings/names";
import { marked, notesDocument, paragraphsOf, withoutParagraph, writtenAt } from "@/meetings/notes";
import { turnAt, turnsIn, turnsOf } from "@/meetings/transcript";
import { Search } from "@/meetings/search";
import { Projects, isFolderLink } from "@/projects/projects";
import { SettingsStore } from "@/settings/settings";

const START = new Date(2026, 11, 3, 9, 5, 7);
const VISIT = { id: "one", title: "Visit to Acme", project: "Acme", system: "ios" };

const library = (): Library => new Library(memoryFiles());

describe("names", () => {
  it("names a folder like the computer does", () => {
    expect(folderName(START, "Q1: plan / review?")).toBe("2026-12-03_0905_Q1-plan-review");
    expect(cleanTitle(" ...  ")).toBe("Meeting");
    expect(cleanTitle("x".repeat(80))).toHaveLength(60);
  });

  it("writes local times with their offset", () => {
    expect(isoLocal(START)).toMatch(/^2026-12-03T09:05:07[+-]\d\d:\d\d$/);
    expect(new Date(isoLocal(START)).getTime()).toBe(START.getTime());
  });

  it("shows durations", () => {
    expect([clock(5), clock(754), clock(3725)]).toEqual(["0:05", "12:34", "1:02:05"]);
    expect(longClock(3725.9)).toBe("01:02:05");
  });
});

describe("notes", () => {
  it("dates each line when it is first written", () => {
    let notes = writtenAt([{ t: 0, text: "" }], 0, "First", 12);
    notes = writtenAt(notes, 0, "First line", 20);
    notes = writtenAt(notes, 0, "First line\n", 30);
    notes = writtenAt(notes, 1, "Second", 45);
    expect(notes).toEqual([
      { t: 12, text: "First line" },
      { t: 45, text: "Second" },
    ]);
    expect(withoutParagraph(notes, 0)).toEqual([{ t: 45, text: "Second" }]);
  });

  it("survives a round trip and drops empty lines from the timed document", () => {
    const notes = [
      { t: 3, text: "One" },
      { t: 0, text: "" },
      { t: 9, text: "Two" },
    ];
    expect(paragraphsOf("One\n\nTwo", notesDocument(notes))).toEqual(notes);
    expect(notesDocument(notes)).toEqual({ version: 1, paragraphs: [notes[0], notes[2]] });
  });
});

describe("marks", () => {
  it("takes the empty last line, or adds one, and leaves the next ready", () => {
    const [mark, next] = [
      { t: 65, text: "Important" },
      { t: 0, text: "" },
    ];
    expect(marked([next], "Important", 65)).toEqual([mark, next]);
    expect(marked([{ t: 3, text: "One" }], "Important", 65)).toEqual([{ t: 3, text: "One" }, mark, next]);
  });
});

describe("search", () => {
  const filled = (): Library => {
    const meetings = library();
    const visit = meetings.begin(START, VISIT);
    meetings.recorded(visit, 600);
    meetings.saveNotes(visit, [{ t: 30, text: "- Ask for the catálogo" }]);
    const said = turnsOf([{ start: 90, end: 95, text: "The office of Málaga opens in May." }], "Room");
    meetings.transcribed(visit, said, "test");
    const coffee = meetings.begin(new Date(2026, 11, 4), { ...VISIT, title: "Coffee", project: "" });
    meetings.recorded(coffee, 60);
    return meetings;
  };

  it("looks in titles, projects, notes and words, without caring for accents", () => {
    const meetings = filled();
    const search = new Search(meetings);
    const find = (typed: string) => search.find(typed, meetings.meetings());
    expect(find(" ").map(({ meeting }) => meeting.title)).toEqual(["Coffee", "Visit to Acme"]);
    expect(find("cofféE").map(({ meeting }) => meeting.title)).toEqual(["Coffee"]);
    expect(find("acme")).toHaveLength(1);
    expect(find("catalogo")[0]?.said).toEqual({ text: "Ask for the catálogo", at: 30 });
    expect(find("malaga")[0]?.said).toEqual({ text: "The office of Málaga opens in May.", at: 90 });
    expect(find("nowhere")).toEqual([]);
  });

  it("shows only what surrounds the word", () => {
    const meetings = library();
    const folder = meetings.begin(START, VISIT);
    const text = `${"before ".repeat(20)}budget ${"after ".repeat(20)}`.trim();
    meetings.transcribed(folder, [{ start: 5, end: 9, speaker: "Room", text, track: "room" }], "test");
    const said = new Search(meetings).find("budget", meetings.meetings())[0]?.said?.text ?? "";
    expect(said).toMatch(/^….*budget.*…$/);
    expect(said.length).toBeLessThan(140);
  });
});

describe("transcript", () => {
  it("knows the turn of a moment", () => {
    const turns = turnsIn([
      { start: 2, end: 5, text: "One" },
      { start: 8, end: 9, text: "Two" },
    ]);
    expect([1, 2, 7, 8, 60].map((seconds) => turnAt(turns, seconds))).toEqual([-1, 0, 0, 1, 1]);
  });

  it("splits passages into sentences with their share of the time", () => {
    const long = `${"a".repeat(199)}.`;
    const turns = turnsOf([{ start: 10, end: 30, text: `${long} ${long}` }], "Room");
    expect(turns.map((turn) => [turn.start, turn.end])).toEqual([
      [10, 20],
      [20, 30],
    ]);
  });

  it("does not break numbers or abbreviations without a space", () => {
    const turns = turnsOf([{ start: 0, end: 4, text: "They cost 3.5 million. Yes." }], "Room");
    expect(turns[0]?.text).toBe("They cost 3.5 million. Yes.");
  });

  it("joins short sentences and ignores what is not a turn", () => {
    const turns = turnsOf([{ start: 0, end: 4, text: "Yes. No." }], "Room");
    expect(turns).toEqual([{ start: 0, end: 4, speaker: "Room", text: "Yes. No.", track: "room" }]);
    expect(turnsIn([...turns, null, { start: 1 }])).toEqual(turns);
  });
});

describe("library", () => {
  it("follows a meeting from the recording to the transcript", () => {
    const meetings = library();
    const changed = jest.fn();
    meetings.subscribe(changed);
    const folder = meetings.begin(START, VISIT);
    expect(meetings.meeting(folder)).toMatchObject({
      state: "recording",
      title: "Visit to Acme",
      hasAudio: false,
    });
    meetings.recorded(folder, 61.4);
    expect(meetings.meeting(folder)).toMatchObject({ state: "recorded", seconds: 61, hasAudio: true });
    meetings.savePartial(folder, { through: 30 });
    meetings.transcribed(folder, turnsOf([{ start: 0, end: 4, text: "Yes. No." }], "Room"), "engine");
    expect(meetings.meeting(folder)?.state).toBe("transcribed");
    expect(meetings.partial(folder)).toBeUndefined();
    expect(meetings.meta(folder)).toMatchObject({ turns: 1, words: 2, engine: "engine", version: 3 });
    expect(changed).toHaveBeenCalled();
  });

  it("finds a meeting with accents when the phone lists its folder with the accents apart", () => {
    const files = memoryFiles();
    const lib = new Library({
      ...files,
      list: (path) => files.list(path).map((name) => name.normalize("NFD")),
    });
    const folder = lib.begin(START, { ...VISIT, title: "Reunión presencial" });
    expect(lib.meeting(folder)?.title).toBe("Reunión presencial");
    lib.recorded(folder, 60);
    expect(lib.meta(folder).end).toBe(isoLocal(new Date(START.getTime() + 60_000)));
  });

  it("gives two meetings of the same minute different folders", () => {
    const meetings = library();
    expect(meetings.begin(START, VISIT)).toBe("2026-12-03_0905_Visit-to-Acme");
    expect(meetings.begin(START, VISIT)).toBe("2026-12-03_0905_Visit-to-Acme-2");
  });

  it("lists the latest first and skips damaged folders", () => {
    const files = memoryFiles({ "meetings/broken/meta.json": "{" });
    const meetings = new Library(files);
    const first = meetings.begin(START, VISIT);
    const second = meetings.begin(new Date(START.getTime() + 60_000), VISIT);
    expect(meetings.meetings().map((meeting) => meeting.folder)).toEqual([second, first]);
  });

  it("keeps the title when it is emptied and moves meetings with their project", () => {
    const meetings = library();
    const folder = meetings.begin(START, VISIT);
    meetings.rename(folder, "  ");
    meetings.rename(folder, "Plant visit ");
    meetings.renameProject("Acme", "Acme Iberia");
    expect(meetings.meeting(folder)).toMatchObject({ title: "Plant visit", project: "Acme Iberia" });
  });

  it("retries from the audio, or from the raw recording when there is none", () => {
    const meetings = library();
    const folder = meetings.begin(START, VISIT);
    meetings.failed(folder, "no space");
    expect(meetings.meeting(folder)).toMatchObject({ state: "error", error: "no space" });
    meetings.retry(folder);
    expect(meetings.meeting(folder)).toMatchObject({ state: "recording", error: "" });
    meetings.files.writeText(meetings.path(folder, "room.m4a"), "audio");
    meetings.retry(folder);
    expect(meetings.meeting(folder)?.state).toBe("recorded");
  });

  it("saves notes and removes only the meeting it is asked to", () => {
    const meetings = library();
    const folder = meetings.begin(START, VISIT);
    const other = meetings.begin(START, VISIT);
    meetings.saveNotes(folder, [{ t: 7, text: "Call Bob" }]);
    expect(meetings.notes(folder)).toEqual([{ t: 7, text: "Call Bob" }]);
    expect(meetings.notes(other)).toEqual([]);
    meetings.remove(folder);
    expect(meetings.meetings().map((meeting) => meeting.folder)).toEqual([other]);
  });
});

describe("recently deleted", () => {
  it("hides a deleted meeting, counts its days and brings it back", () => {
    const meetings = library();
    const folder = meetings.begin(START, VISIT);
    meetings.recorded(folder, 60);
    meetings.throwAway(folder, new Date(2026, 11, 10, 12));
    expect(meetings.meetings()).toEqual([]);
    const [thrown] = meetings.deleted();
    if (!thrown) throw new Error("the deleted meeting is missing");
    expect(meetings.daysLeft(thrown, new Date(2026, 11, 10, 18))).toBe(30);
    expect(meetings.daysLeft(thrown, new Date(2026, 11, 30, 12))).toBe(10);
    expect(meetings.daysLeft(thrown, new Date(2027, 1, 1))).toBe(0);
    meetings.recover(folder);
    expect([meetings.deleted(), meetings.meetings().length]).toEqual([[], 1]);
    expect(meetings.meta(folder).phone).toEqual({ id: "one", system: "ios" });
  });
});

describe("projects and settings", () => {
  it("keeps projects by name and checks their link", () => {
    const projects = new Projects(memoryFiles());
    projects.save({ id: "2", name: "Globex", link: "" });
    projects.save({ id: "1", name: "Acme", link: "", folder: { driveId: "d", itemId: "i", name: "n" } });
    projects.save({ id: "2", name: "Globex Data", link: "" });
    expect(projects.all().map((project) => project.name)).toEqual(["Acme", "Globex Data"]);
    expect(projects.named("Acme")?.folder?.itemId).toBe("i");
    projects.remove("1");
    expect(projects.named("Acme")).toBeUndefined();
    expect(isFolderLink(" https://example.sharepoint.com/:f:/s/acme/x ")).toBe(true);
    expect(isFolderLink("https://example.com/acme")).toBe(false);
    expect(isFolderLink("http://example.sharepoint.com/x")).toBe(false);
  });

  it("includes the audio until told otherwise", () => {
    const files = memoryFiles();
    const settings = new SettingsStore(files);
    const untouched = { name: "", shareAudio: true, backup: false, welcomed: false };
    expect(settings.current()).toEqual(untouched);
    settings.change({ name: "Sam", shareAudio: false });
    expect(new SettingsStore(files).current()).toEqual({ ...untouched, name: "Sam", shareAudio: false });
  });
});
