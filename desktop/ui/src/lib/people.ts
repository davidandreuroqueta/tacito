export function folded(text: string): string {
  return text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
}

export function words(text: string): string[] {
  return folded(text)
    .split(/[^\p{L}\p{N}]+/u)
    .filter(Boolean);
}

export function withoutParentheses(text: string): string {
  return text.replace(/\s*\([^)]*\)/g, "").trim();
}

function keys(name: string): Set<string> {
  const base = (name.trim().split("@")[0] ?? "").replace(/[._+-]/g, " ");
  return new Set(words(withoutParentheses(base)).filter((word) => word.length >= 2 && !/^\d+$/.test(word)));
}

function isWithin(part: Set<string>, whole: Set<string>): boolean {
  return [...part].every((word) => whole.has(word));
}

export function isSame(first: string, second: string): boolean {
  if (first.trim().toLowerCase() === second.trim().toLowerCase()) return true;
  const [one, other] = [keys(first), keys(second)];
  return one.size > 0 && other.size > 0 && (isWithin(one, other) || isWithin(other, one));
}

export function isMe(name: string, me: string): boolean {
  const own = words(me);
  const start = words(name).slice(0, own.length);
  return own.length > 0 && own.every((word, index) => word === start[index]);
}

export function initials(name: string): string {
  const base = withoutParentheses(name).split("@")[0] ?? name;
  return base
    .split(/[^\p{L}]+/u)
    .filter(Boolean)
    .slice(0, 2)
    .map((word) => word.slice(0, 1).toUpperCase())
    .join("");
}

const SPEAKER_COLORS = 6;

export function speakerColor(speaker: string, own = false): number {
  if (own) return 0;
  const points = Array.from(speaker, (letter) => letter.codePointAt(0) ?? 0);
  const sum = points.reduce((sum, point) => (Math.imul(sum, 31) + point) & 0x7fffffff, 0);
  return 1 + (sum % (SPEAKER_COLORS - 1));
}
