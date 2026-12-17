export type Style = { from: number; to: number; look: string };
export type LineStyle = { line?: string; spans: Style[] };

const HEADINGS = ["# ", "## ", "### "];

function bold(text: string): Style[] {
  return Array.from(text.matchAll(/\*\*([^*\n]+)\*\*/g)).flatMap((found) => {
    const [start, end] = [found.index, found.index + found[0].length];
    return [
      { from: start, to: start + 2, look: "marker" },
      { from: start + 2, to: end - 2, look: "bold" },
      { from: end - 2, to: end, look: "marker" },
    ];
  });
}

function base(text: string): LineStyle {
  const heading = HEADINGS.findIndex((marker) => text.startsWith(marker));
  if (heading >= 0) {
    return { line: `heading-${heading + 1}`, spans: [{ from: 0, to: heading + 2, look: "marker" }] };
  }
  if (/^- \[[xX]\] /.test(text)) {
    const done = { from: 6, to: text.length, look: "done" };
    return { line: "task", spans: [{ from: 0, to: 6, look: "marker" }, ...(text.length > 6 ? [done] : [])] };
  }
  if (text.startsWith("- [ ] ")) return { line: "task", spans: [{ from: 0, to: 5, look: "open" }] };
  if (/^[-*] /.test(text)) return { line: "bullet", spans: [{ from: 0, to: 1, look: "quiet" }] };
  if (text.startsWith(">")) return { line: "quote", spans: [{ from: 0, to: 1, look: "marker" }] };
  return { spans: [] };
}

export function styleOf(text: string): LineStyle {
  const { line, spans } = base(text);
  const all = [...spans, ...bold(text)].sort((first, second) => first.from - second.from);
  return line === undefined ? { spans: all } : { line, spans: all };
}

export function toggled(text: string): string | undefined {
  if (text.startsWith("- [ ] ")) return "x";
  return /^- \[[xX]\] /.test(text) ? " " : undefined;
}
