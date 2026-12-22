import { asList, asNumber, asObject, asText, type Json } from "@/files/files";

export type MeetingState = "recording" | "recorded" | "transcribed" | "error";

export type Send = { state: "sent" | "error"; at: string; detail?: string; error?: string };

export type Meeting = {
  folder: string;
  title: string;
  start: string;
  seconds: number;
  state: MeetingState;
  project: string;
  participants: string[];
  error: string;
  warnings: string[];
  hasAudio: boolean;
  hasText: boolean;
  imported: boolean;
  sharePoint: Send | undefined;
  deletedAt: string;
};

const STATES: Record<string, MeetingState> = {
  recording: "recording",
  recorded: "recorded",
  transcribed: "transcribed",
  summarized: "transcribed",
  error: "error",
};

const texts = (value: unknown): string[] => asList(value).filter((item) => typeof item === "string");

function sendOf(value: unknown): Send | undefined {
  const send = asObject(value);
  if (send.state !== "sent" && send.state !== "error") return undefined;
  return {
    state: send.state,
    at: asText(send.at),
    ...(asText(send.detail) && { detail: asText(send.detail) }),
    ...(asText(send.error) && { error: asText(send.error) }),
  };
}

export function meetingOf(folder: string, meta: Json): Meeting | undefined {
  const state = STATES[asText(meta.state)];
  if (!state || !asText(meta.start)) return undefined;
  return {
    folder,
    title: asText(meta.title) || folder,
    start: asText(meta.start),
    seconds: asNumber(meta.duration_s),
    state,
    project: asText(meta.project),
    participants: texts(meta.participants),
    error: asText(meta.error),
    warnings: texts(meta.warnings),
    hasAudio: texts(meta.audio).length > 0,
    hasText: asNumber(meta.turns) > 0,
    imported: asObject(meta.phone).imported === true,
    sharePoint: sendOf(asObject(meta.sends).sharepoint),
    deletedAt: asText(asObject(meta.phone).deleted_at),
  };
}

export type NewMeeting = {
  id: string;
  title: string;
  project: string;
  start: string;
  system: string;
  imported?: boolean;
};

export function newMeta(meeting: NewMeeting): Json {
  return {
    version: 3,
    kind: "meeting",
    title: meeting.title,
    title_source: "default",
    start: meeting.start,
    end: meeting.start,
    duration_s: 0,
    state: "recording",
    app: "In person",
    project: meeting.project,
    participants: [],
    audio: [],
    warnings: [],
    incidents: [],
    phone: { id: meeting.id, system: meeting.system, ...(meeting.imported && { imported: true }) },
  };
}
