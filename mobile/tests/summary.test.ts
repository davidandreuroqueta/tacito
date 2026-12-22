import { memoryFiles } from "@/files/memoryFiles";
import { Library } from "@/meetings/library";
import { summaryIn } from "@/meetings/summary";
import type { Turn } from "@/meetings/transcript";
import { REFUSED, Summaries } from "@/summary/summaries";
import { LONGEST_PART, partsOf, summarize, type Writer } from "@/summary/summarize";

const START = new Date(2026, 11, 3, 9, 5);

const turn = (start: number, text: string): Turn => ({
  start,
  end: start + 5,
  speaker: "Room",
  text,
  track: "room",
});

const TURNS = [turn(0, "a".repeat(4000)), turn(60, "b".repeat(4000))];

const writer = (values: Partial<Writer> = {}): Writer => ({
  read: (text) =>
    Promise.resolve({
      points: [`Point ${text[0] ?? ""}`],
      decisions: ["Go with the second offer", "Go with the second offer."],
      tasks: [{ what: "Send the offer", who: "Ana" }],
    }),
  write: (notes) => Promise.resolve({ title: "The offer of Acme", overview: notes, points: ["One"] }),
  ...values,
});

beforeAll(() => {
  jest.spyOn(console, "warn").mockImplementation(() => undefined);
});

describe("summary on the phone", () => {
  it("fills each part without cutting a turn", () => {
    expect(partsOf(["one", "two", "three"], 7)).toEqual(["one\ntwo", "three"]);
    expect(partsOf(["longer than allowed", "two"], 7)).toEqual(["longer than allowed", "two"]);
    expect(partsOf([])).toEqual([]);
  });

  it("reads part by part, says how far it is and does not repeat decisions", async () => {
    const shares: number[] = [];
    const summary = await summarize(TURNS, [{ t: 3, text: "Ask about the price" }], writer(), (share) => {
      shares.push(Math.round(share * 100));
    });
    expect(shares).toEqual([0, 33, 67]);
    expect(summary.overview.split("\n")).toEqual([
      "Ask about the price",
      "Point a",
      "Point b",
      "Go with the second offer",
    ]);
    expect(summary.decisions).toEqual(["Go with the second offer"]);
    expect(summary.tasks).toEqual([{ what: "Send the offer", who: "Ana" }]);
  });

  it("goes on when the model refuses a part, and fails when it refuses them all", async () => {
    const refuse = (text: string) => text.startsWith("a");
    const read: Writer["read"] = (text) =>
      refuse(text) ? Promise.reject(new Error("refused")) : writer().read(text);
    const summary = await summarize(TURNS, [], writer({ read }), jest.fn());
    expect(summary.overview).toContain("Point b");
    const never = writer({ read: () => Promise.reject(new Error("refused")) });
    await expect(summarize(TURNS, [], never, jest.fn())).rejects.toThrow("refused");
  });

  it("keeps the notes of a long meeting within what the model can read", async () => {
    const points = Array.from({ length: 6 }, (_, index) => `${index}`.repeat(1000));
    const read: Writer["read"] = () => Promise.resolve({ points, decisions: [], tasks: [] });
    const { overview } = await summarize([...TURNS, ...TURNS], [], writer({ read }), jest.fn());
    expect(overview.length).toBeLessThanOrEqual(LONGEST_PART);
    expect(overview).toContain("0".repeat(1000));
  });

  it("saves the summary, names an untitled meeting and leaves a chosen title alone", async () => {
    const library = new Library(memoryFiles());
    const meeting = { id: "one", title: "In-person meeting", project: "", system: "ios" };
    const [untitled, titled] = [library.begin(START, meeting), library.begin(START, meeting)];
    library.rename(titled, "My title");
    const summaries = new Summaries(library, () => true, writer);
    const changed = jest.fn();
    summaries.subscribe(changed);
    for (const folder of [untitled, titled]) {
      library.recorded(folder, 60);
      library.transcribed(folder, TURNS, "test");
      await summaries.write(folder);
    }
    expect(changed).toHaveBeenCalled();
    expect(summaries.current()).toBeUndefined();
    expect(library.meeting(untitled)?.title).toBe("The offer of Acme");
    expect(library.meeting(titled)?.title).toBe("My title");
    expect(library.summary(titled)?.points).toEqual(["One"]);
  });

  it("tells why it failed, and can be asked again", async () => {
    const library = new Library(memoryFiles());
    const folder = library.begin(START, { id: "one", title: "Visit", project: "", system: "ios" });
    library.recorded(folder, 60);
    library.transcribed(folder, TURNS, "test");
    let broken = true;
    const summaries = new Summaries(
      library,
      () => true,
      () => writer(broken ? { write: () => Promise.reject(new Error("too long")) } : {}),
    );
    await summaries.write(folder);
    expect(summaries.current()).toEqual({ folder, share: 0, problem: "failed" });
    broken = false;
    await summaries.write(folder);
    expect(library.summary(folder)?.title).toBe("The offer of Acme");
  });

  it("says when the model refused, because asking again changes nothing", async () => {
    const library = new Library(memoryFiles());
    const folder = library.begin(START, { id: "one", title: "Visit", project: "", system: "ios" });
    library.transcribed(folder, TURNS, "test");
    const refusal = Object.assign(new Error("guardrail"), { code: REFUSED });
    const write = (): Promise<never> => Promise.reject(refusal);
    const summaries = new Summaries(
      library,
      () => true,
      () => writer({ write }),
    );
    await summaries.write(folder);
    expect(summaries.current()?.problem).toBe("refused");
  });

  it("does nothing where the phone cannot write", async () => {
    const library = new Library(memoryFiles());
    const folder = library.begin(START, { id: "one", title: "Visit", project: "", system: "ios" });
    library.transcribed(folder, TURNS, "test");
    await new Summaries(library, () => false, writer).write(folder);
    expect(library.summary(folder)).toBeUndefined();
  });

  it("ignores a damaged summary", () => {
    expect(summaryIn(undefined)).toBeUndefined();
    expect(summaryIn({ overview: " ", points: [3, ""] })).toBeUndefined();
    expect(summaryIn({ overview: "Fine", tasks: [{ who: "Ana" }, "x"] })?.tasks).toEqual([]);
  });
});
