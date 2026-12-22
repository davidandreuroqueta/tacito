const GROUPS = '[role="tablist"], [role="radiogroup"], [role="menu"]';
const STEPS: Record<string, number> = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };

export function nextIndex(key: string, current: number, count: number): number | undefined {
  if (count === 0) return undefined;
  if (key === "Home") return 0;
  if (key === "End") return count - 1;
  const step = STEPS[key];
  return step === undefined ? undefined : (current + step + count) % count;
}

export function rove(event: KeyboardEvent): void {
  const item = event.currentTarget as HTMLElement;
  const role = item.getAttribute("role") ?? "";
  const group = item.closest(GROUPS);
  const items = [...(group?.querySelectorAll<HTMLElement>(`[role="${role}"]`) ?? [])];
  const next = items[nextIndex(event.key, items.indexOf(item), items.length) ?? -1];
  if (!next) return;
  event.preventDefault();
  next.focus();
  if (role === "radio") next.click();
}

export function within(event: Event, selector: string): boolean {
  return event.target instanceof Element && event.target.closest(selector) !== null;
}
