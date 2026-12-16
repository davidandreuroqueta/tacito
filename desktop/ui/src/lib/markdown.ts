export type Line =
  | { kind: "group"; text: string }
  | { kind: "bullet"; text: string; level: number }
  | { kind: "paragraph"; text: string };

const MARKERS = ["- [ ] ", "- [x] ", "- ", "* ", "• "];
const LONGEST_GROUP = 40;

function strip(text: string): string {
  return text.replaceAll("**", "");
}

function boldGroup(line: string): string | undefined {
  const bold = /^\*\*(.+)\*\*(:?)$/.exec(line);
  if (!bold?.[1] || bold[1].includes("**")) return undefined;
  return bold[1].replace(/^:+|:+$/g, "");
}

function line(raw: string): Line | undefined {
  const text = raw.trim();
  if (!text) return undefined;
  if (text.startsWith("#")) return { kind: "group", text: strip(text.replace(/^#+/, "").trim()) };
  const marker = MARKERS.find((marker) => text.startsWith(marker));
  if (marker) {
    const indent = raw.length - raw.trimStart().length;
    return { kind: "bullet", text: strip(text.slice(marker.length)), level: indent >= 2 ? 1 : 0 };
  }
  const group = boldGroup(text);
  if (group !== undefined) return { kind: "group", text: group };
  if (text.endsWith(":") && text.length <= LONGEST_GROUP && !text.includes(". ")) {
    return { kind: "group", text: text.slice(0, -1) };
  }
  return { kind: "paragraph", text: strip(text) };
}

export function lines(markdown: string): Line[] {
  return markdown
    .split(/\r\n|\r|\n/)
    .map(line)
    .filter((found): found is Line => found !== undefined);
}
