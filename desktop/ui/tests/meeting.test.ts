import { describe, expect, it } from "vitest";
import { cardKey, readCards } from "../src/lib/cards";
import { emailText, mailto, readEmail, recipients } from "../src/lib/email";
import { insertion, nextPanel, panelSummary, quoteAnswer, readAnswers, readPanel } from "../src/lib/live";
import { lines } from "../src/lib/markdown";
import { SCREENSHOT, initialTab, visibleTabs } from "../src/lib/notes";
import { pendingIds, readSummary } from "../src/lib/summary";
import { cueOf, lineAt, matches, merge, readLines, readSegments, turns } from "../src/lib/transcript";

describe("the email draft", () => {
  it("is read from the file in both languages and written in one", () => {
    const draft = readEmail("Asunto: Review\r\n\r\nHello\r\nSam\r\n");
    expect(draft).toEqual({ subject: "Review", body: "Hello\nSam", to: [] });
    expect(emailText({ subject: "Review", body: "Hello", to: [] })).toBe("Subject: Review\n\nHello\n");
    expect(readEmail("Hello")).toBeUndefined();
  });

  it("opens the mail program with addresses that cannot add fields", () => {
    const people = [
      { name: "Alice Martin", email: "alice@example.com" },
      { name: "Sam Taylor", email: "sam@example.com" },
      { name: "Eve", email: "eve@example.com?bcc=all@example.com" },
    ];
    const to = recipients(people, "Sam Taylor");
    expect(to).toEqual(["alice@example.com"]);
    expect(mailto({ subject: "A & B", body: "It's\ndone", to })).toBe(
      "mailto:alice@example.com?subject=A%20%26%20B&body=It%27s%0D%0Adone",
    );
  });
});

describe("the summary", () => {
  it("keeps only tasks with an identity and links that are safe to open", () => {
    const summary = readSummary({
      tasks: [
        { id: 1, text: "Send the offer", links: { jira: { ref: "A-1", url: "javascript:alert(1)" } } },
        { id: 2, text: "Call Alice" },
        { id: 3, text: "Book a room", done: true },
        { text: "No identity" },
      ],
    });
    expect(summary?.tasks.map((task) => task.id)).toEqual([1, 2, 3]);
    expect(summary?.tasks[0]?.links["jira"]).toEqual({ ref: "A-1", url: undefined });
    expect(summary && pendingIds(summary, "jira")).toEqual([2]);
    expect(readSummary([])).toBeUndefined();
  });

  it("is laid out from its Markdown", () => {
    expect(
      lines("## **Goals**\n\n- [ ] Ship **it**\n  - Soon\n**Next:**\nRisks:\nAll good. Really:"),
    ).toEqual([
      { kind: "group", text: "Goals" },
      { kind: "bullet", text: "Ship it", level: 0 },
      { kind: "bullet", text: "Soon", level: 1 },
      { kind: "group", text: "Next" },
      { kind: "group", text: "Risks" },
      { kind: "paragraph", text: "All good. Really:" },
    ]);
  });

  it("shows plugin cards without addresses that are not web pages", () => {
    const [card] = readCards([{ plugin: "crm", id: "7", url: "file:///etc/hosts", state: "odd" }]);
    expect([card?.url, card?.state]).toEqual([undefined, "ok"]);
  });

  it("tells a live card from the one with the same id after the meeting", () => {
    const events = ["live.segments", "meeting.processed", "meeting.processed"];
    const cards = readCards(events.map((event) => ({ plugin: "crm", event, id: "7" })));
    expect(new Set(cards.map(cardKey)).size).toBe(2);
  });
});

describe("the transcript", () => {
  it("joins what each live request adds, once and in order", () => {
    const first = readSegments([{ speaker: "me", start: 5, text: "Hello" }, { text: "No time" }]);
    const second = readSegments([
      { speaker: "others", start: 2, end: 4, text: "Hi" },
      { speaker: "me", start: 5, text: "Hello again" },
    ]);
    expect(merge(first, second).map((segment) => segment.text)).toEqual(["Hi", "Hello"]);
  });

  it("is searched without accents or capitals", () => {
    const segments = readSegments([{ start: 0, text: "Café and CAFE" }]);
    expect(matches(segments, "cafe")).toEqual([
      { segment: 0, range: [0, 4] },
      { segment: 0, range: [9, 13] },
    ]);
  });

  it("groups consecutive lines of a speaker and plays them from their track", () => {
    const said = turns(
      readLines(
        [
          { speaker: "Sam", start: 1, end: 2, text: "One" },
          { speaker: "Sam", start: 2, end: 4, text: "two" },
          { speaker: "", voice: "Voice 1", start: 5, end: 6, text: "Three" },
        ],
        "Sam",
      ),
    );
    expect(said.map((turn) => [turn.speaker, turn.text])).toEqual([
      ["Sam", "One two"],
      ["Voice 1", "Three"],
    ]);
    const files = { me: "me.m4a", others: "others.m4a" };
    expect(said.map((turn) => cueOf(turn, files)?.file)).toEqual(["me.m4a", "others.m4a"]);
    expect(lineAt(4.8, said)?.speaker).toBe("Voice 1");
  });
});

describe("the live answers", () => {
  const [answer] = readAnswers([
    { mode: "free", question: "Who pays?", answer: "Globex\n\nby May", at_s: 65 },
  ]);

  it("are quoted in the notes on a paragraph of their own", () => {
    const quote = answer ? quoteAnswer(answer) : "";
    expect(quote).toBe("> **“Who pays?”** · 1:05\n> Globex\n> by May");
    expect(["", "a", "a\n", "a\n\n"].map((before) => insertion("> q", before))).toEqual([
      "> q\n",
      "\n\n> q\n",
      "\n> q\n",
      "> q\n",
    ]);
  });

  it("keep the last panel until a new one says something new", () => {
    const panel = readPanel({ decisions: [{ text: "Go" }], tasks: [], questions: [] });
    const same = readPanel({ decisions: [], new: false });
    expect(nextPanel(panel, same)).toBe(panel);
    expect(nextPanel(undefined, same)).toBe(same);
    expect(panel && panelSummary(panel)).toBe("1 decision · 0 tasks · 0 questions");
    expect(readPanel({})).toBeUndefined();
  });
});

describe("the notes", () => {
  it("offer the tabs that have something to show", () => {
    const facts = {
      recording: true,
      hasAnswers: false,
      hasSummary: false,
      withEvent: true,
      transcript: true,
    };
    expect(visibleTabs(facts)).toEqual(["before", "notes", "live", "transcript"]);
    expect(visibleTabs({ ...facts, recording: false, hasSummary: true })).toEqual(["notes", "after"]);
    expect([initialTab(true, true), initialTab(false, true)]).toEqual(["notes", "after"]);
  });

  it("show only screenshots inside the meeting folder", () => {
    const text = "![](screenshots/001.png) ![](/etc/a.png) ![](https://example.com/a.png)";
    expect([...text.matchAll(SCREENSHOT)].map((match) => match[1])).toEqual(["screenshots/001.png"]);
  });
});
