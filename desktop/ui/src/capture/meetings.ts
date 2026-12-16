import { dayKey } from "../lib/format";
import { fixture } from "../lib/l10n";
import type { Fields } from "../lib/read";
import { NOW, samples, segments } from "./samples";

const INVENTED = ["Alice Martin", "Bob Chen", "Sam Taylor", "Dan Novak", "Carol Diaz", "Erin Walsh"];

function meeting(id: string, title: string, date: string, minutes: number, people: number): Fields {
  return {
    folder: `/missing/meeting/${id}`,
    title: fixture(title),
    date,
    duration_min: minutes,
    app: "Teams",
    participants: INVENTED.slice(0, people),
  };
}

export function meetings(): Fields[] {
  const today = dayKey(NOW);
  return [
    meeting("a", "Acme product committee", `${today} 10:00`, 58, 4),
    meeting("b", "Acme Data daily", `${today} 09:00`, 14, 6),
    meeting("c", "Globex: usage report", "2026-11-27 12:00", 47, 3),
    meeting("d", "1:1 with Dan", "2026-11-26 16:00", 31, 2),
  ];
}

export function attended(): Fields[] {
  const committee = (id: string, date: string, participants: string[]) => ({
    ...meeting(id, "Acme product committee", date, 58, 0),
    participants,
  });
  return [
    committee("a", "2026-12-02 10:00", ["alice.martin@globex.example", "Alice Martin", "Bob Chen"]),
    committee("c", "2026-11-27 12:00", ["Alice Martin", "Dan Novak"]),
    committee("d", "2026-11-26 16:00", ["Dan Novak"]),
    committee("e", "2026-11-18 10:00", ["Alice Martin", "Carol Diaz"]),
  ];
}

function event(title: string, from: number, until: number, participants: string[]): Fields {
  const at = (seconds: number) => new Date(NOW.getTime() + seconds * 1000).toISOString();
  return { id: title, title: fixture(title), start: at(from), end: at(until), participants };
}

export function upcoming(): Fields[] {
  return [
    event("Globex: usage report", -600, 1800, ["Alice Martin", "Bob Chen"]),
    event("1:1 with Dan", 5400, 7200, ["Dan Novak"]),
  ];
}

export function invitedPeople(now: Date): Fields[] {
  return [
    {
      ...event("Acme Data daily", 3600, 5400, ["Bob Chen"]),
      end: new Date(now.getTime() + 5_400_000).toISOString(),
    },
  ];
}

function spoken(): Fields[] {
  const others = ["Alice Martin", "Bob Chen"];
  return (segments()["segments"] as Fields[]).map((segment, index) => {
    const own = segment["speaker"] === "me";
    return { ...segment, speaker: own ? "Sam Taylor" : others[index % 2], track: own ? "me" : "others" };
  });
}

function voices(): Fields {
  const voice = { track: "others", seconds: 300, sample: [10, 16] };
  return {
    invitees: ["Alice Martin", "Bob Chen"],
    voices: [
      { ...voice, id: "Speaker 1", name: "Alice Martin", source: "known", similarity: 0.82 },
      { ...voice, id: "Speaker 2", name: "", seconds: 74, sample: [30, 36] },
    ],
  };
}

export function workMeeting(): Fields {
  return {
    folder: "/missing/meeting/a",
    name: "2026-12-02 1000",
    meta: {
      title: samples.title(),
      start: "2026-12-02T10:00:00+01:00",
      duration_s: 58 * 60,
      app: "Teams",
      participants: ["Alice Martin", "Bob Chen", "Sam Taylor"],
      state: "transcribed",
    },
    audio: { others: "others.wav", me: "me.wav" },
    has_transcript: true,
    notes: samples.notes(),
    transcript: spoken(),
    summary: samples.summary(),
    voices: voices(),
  };
}

export function profile(): Fields {
  const committee = fixture("Acme product committee");
  const meeting = (id: string, date: string, title: string) => ({
    folder: `/missing/${id}`,
    date: `${date}T10:00:00+01:00`,
    title,
  });
  const task = (text: string, owner: string, date: string, folder: string) => ({
    text: fixture(text),
    owner,
    date,
    title: committee,
    folder,
  });
  return {
    name: "Alice Martin",
    seen_as: ["Alice Martin", "Martin Alice (Globex)"],
    total_meetings: 3,
    first: "2026-11-18T10:00:00+01:00",
    last: "2026-12-02T10:00:00+01:00",
    meetings: [
      meeting("1", "2026-12-02", committee),
      meeting("2", "2026-11-27", fixture("Globex: usage report")),
      meeting("3", "2026-11-18", committee),
    ],
    open_tasks: [
      task("Send Alice the final feature list", "Sam", "2026-12-02", "/missing/1"),
      task("Confirm who pays for hosting", "Alice", "2026-11-18", "/missing/3"),
    ],
  };
}
