import { invoke } from "@tauri-apps/api/core";
import { getCurrentWindow } from "@tauri-apps/api/window";

export type Answer = Record<string, unknown> | unknown[] | string | number | boolean | null;
type Handler = (data: never) => void;

export type Backend = {
  call: (method: string, params: Record<string, unknown>) => Promise<Answer>;
  picture: (folder: string, path: string) => Promise<string>;
  chooseCalendar: () => Promise<string | null>;
  close: () => void;
  fit: (height: number) => void;
};

const handlers = new Map<string, Set<Handler>>();

const desktop: Backend = {
  call: (method, params) => invoke<Answer>("call", { method, params }),
  picture: async (folder, path) => {
    const bytes = await invoke<ArrayBuffer>("picture", { folder, path });
    return URL.createObjectURL(new Blob([bytes]));
  },
  chooseCalendar: () => invoke<string | null>("choose_calendar"),
  close: () => void getCurrentWindow().close(),
  fit: (height) => void invoke("fit", { height }),
};

let backend: Backend = desktop;

export function useBackend(other: Backend): void {
  backend = other;
}

export function call(method: string, params: Record<string, unknown> = {}): Promise<Answer> {
  return backend.call(method, params);
}

export function picture(folder: string, path: string): Promise<string> {
  return backend.picture(folder, path);
}

export function chooseCalendar(): Promise<string | null> {
  return backend.chooseCalendar();
}

export function closeWindow(): void {
  backend.close();
}

export function fitted(element: HTMLElement): () => void {
  const observer = new ResizeObserver(() => backend.fit(Math.ceil(element.getBoundingClientRect().height)));
  observer.observe(element);
  return () => observer.disconnect();
}

export function tell(method: string, params: Record<string, unknown> = {}): void {
  call(method, params).catch((problem: unknown) => console.error(method, problem));
}

export function on<T>(event: string, handler: (data: T) => void): () => void {
  const listeners = handlers.get(event) ?? new Set<Handler>();
  listeners.add(handler);
  handlers.set(event, listeners);
  return () => listeners.delete(handler);
}

export function dispatch(event: string, data: unknown): void {
  for (const handler of handlers.get(event) ?? []) handler(data as never);
}

export async function listenToDesktop(): Promise<void> {
  await getCurrentWindow().listen<{ event: string; data: unknown }>("message", ({ payload }) =>
    dispatch(payload.event, payload.data),
  );
}

export function reason(problem: unknown): string {
  if (typeof problem === "string") return problem;
  return problem instanceof Error ? problem.message : String(problem);
}
