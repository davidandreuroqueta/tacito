export type Incoming = { uri: string; name: string; ended?: number | null };

const COPIED_BY_IOS = /^file:\/\/.*Inbox\/[^/]+$/;
const LENT_BY_ANDROID = /^content:\/\//;

let waiting: Incoming | undefined;

export function bring(audio: Incoming): void {
  waiting = audio;
}

export function takeIncoming(): Incoming | undefined {
  const next = waiting;
  waiting = undefined;
  return next;
}

export function openedFile(uri: string): Incoming | undefined {
  if (!COPIED_BY_IOS.test(uri) && !LENT_BY_ANDROID.test(uri)) return undefined;
  const name = decodeURIComponent(uri.split("/").at(-1) ?? "");
  return { uri, name: /\p{Letter}/u.test(name.replace(/\.[^.]+$/, "")) ? name : "" };
}
