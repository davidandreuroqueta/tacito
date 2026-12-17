import { isMe } from "./people";
import { rows, text } from "./read";

export type EmailDraft = { subject: string; body: string; to: string[] };

const LABELS = ["Subject:", "Asunto:"];

export function isAddress(email: string): boolean {
  return email.length <= 254 && /^[^@\s,;?&<>"':/]+@[^@\s,;?&<>"':/]*\.[^@\s,;?&<>"':/]*$/.test(email);
}

export function readEmail(content: string): EmailDraft | undefined {
  const [first = "", ...rest] = content.replaceAll("\r\n", "\n").split("\n");
  const label = LABELS.find((label) => first.startsWith(label));
  if (!label) return undefined;
  return { subject: first.slice(label.length).trim(), body: rest.join("\n").trim(), to: [] };
}

export function recipients(attendees: unknown, me: string): string[] {
  return rows(attendees).flatMap((attendee) => {
    const email = text(attendee["email"]);
    return email && isAddress(email) && !isMe(text(attendee["name"]) ?? "", me) ? [email] : [];
  });
}

export function emailText(draft: EmailDraft): string {
  return `Subject: ${draft.subject}\n\n${draft.body}\n`;
}

function encoded(content: string): string {
  return encodeURIComponent(content).replace(
    /[!'()*]/g,
    (letter) => `%${letter.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

export function mailto(draft: EmailDraft): string {
  const to = draft.to.filter(isAddress).map((address) => encoded(address).replace("%40", "@"));
  const body = draft.body.replaceAll("\r\n", "\n").replaceAll("\n", "\r\n");
  const query = [
    draft.subject ? `subject=${encoded(draft.subject)}` : "",
    body ? `body=${encoded(body)}` : "",
  ].filter(Boolean);
  return `mailto:${to.join(",")}${query.length > 0 ? `?${query.join("&")}` : ""}`;
}
