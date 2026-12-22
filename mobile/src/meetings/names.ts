const MAX_TITLE = 60;

function two(value: number): string {
  "worklet";
  return String(value).padStart(2, "0");
}

export function localDay(date: Date): string {
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

export function localTime(date: Date): string {
  return `${two(date.getHours())}:${two(date.getMinutes())}`;
}

export function isoLocal(date: Date): string {
  const offset = -date.getTimezoneOffset();
  const sign = offset < 0 ? "-" : "+";
  const zone = `${sign}${two(Math.floor(Math.abs(offset) / 60))}:${two(Math.abs(offset) % 60)}`;
  return `${localDay(date)}T${localTime(date)}:${two(date.getSeconds())}${zone}`;
}

export function cleanTitle(title: string): string {
  const words = title
    .replace(/[/:\\?%*|"<>\n\r\t]/g, " ")
    .split(/\s+/)
    .filter(Boolean);
  const cleaned = words
    .join("-")
    .replace(/-{2,}/g, "-")
    .slice(0, MAX_TITLE)
    .replace(/^[-.·]+|[-.·]+$/g, "");
  return cleaned || "Meeting";
}

export function folderName(start: Date, title: string): string {
  return `${localDay(start)}_${localTime(start).replace(":", "")}_${cleanTitle(title)}`;
}

export function clock(seconds: number): string {
  "worklet";
  const total = Math.max(0, Math.floor(seconds));
  const minutes = Math.floor((total % 3600) / 60);
  const rest = two(total % 60);
  return total >= 3600 ? `${Math.floor(total / 3600)}:${two(minutes)}:${rest}` : `${minutes}:${rest}`;
}

export function longClock(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  return `${two(Math.floor(total / 3600))}:${two(Math.floor((total % 3600) / 60))}:${two(total % 60)}`;
}
