import { invoke, isTauri } from "@tauri-apps/api/core";
import { useBackend } from "../lib/bridge";
import { desktop } from "../lib/desktop.svelte";
import { type Language, setFixtures } from "../lib/l10n";
import { panels } from "./panels";
import { NOW } from "./samples";
import type { Scene } from "./scene";
import { windows } from "./workspace";

async function loadFixtures(language: Language): Promise<void> {
  const strings =
    language === "es"
      ? await import("virtual:strings/fixtures/es")
      : await import("virtual:strings/fixtures/en");
  setFixtures(strings.default);
}

const SYSTEM = navigator.userAgent.includes("Windows") ? "windows" : "linux";

export function scenes(language: Language): Scene[] {
  return [...panels(), ...windows()].map((scene) => ({
    ...scene,
    state: { language, system: SYSTEM, version: "0.3.0", ...scene.state },
  }));
}

function stopClock(): void {
  const Real = Date;
  class Stopped extends Real {
    constructor(...given: unknown[]) {
      super(...((given.length === 0 ? [NOW.getTime()] : given) as [number]));
    }

    static override now(): number {
      return NOW.getTime();
    }
  }
  globalThis.Date = Stopped as DateConstructor;
}

function play(scene: Scene): void {
  stopClock();
  useBackend({
    call: (method) =>
      Promise.resolve(
        structuredClone(method === "window.ready" ? scene.state : (scene.answers[method] ?? null)) as never,
      ),
    picture: () => Promise.resolve(""),
    chooseCalendar: () => Promise.resolve(null),
    close: () => undefined,
    fit: () => undefined,
  });
}

async function settle(ready: () => boolean): Promise<void> {
  const frame = () => new Promise((resolve) => requestAnimationFrame(resolve));
  for (let left = 60; left > 0 && !ready(); left -= 1) await frame();
  for (let left = 6; left > 0; left -= 1) await frame();
}

async function finish(scenes?: Pick<Scene, "name" | "width" | "height">[]): Promise<void> {
  document.documentElement.dataset["ready"] = "yes";
  if (isTauri()) await invoke("captured", { scenes });
}

type Open = (window: string) => Promise<void>;

export async function perform(name: string, language: Language, open: Open): Promise<void> {
  await loadFixtures(language);
  if (name === "list") {
    const listed = scenes(language).map(({ name, width, height }) => ({ name, width, height }));
    document.documentElement.dataset["scenes"] = JSON.stringify(listed);
    return finish(listed);
  }
  const scene = scenes(language).find((scene) => scene.name === name);
  if (!scene) throw new Error(`unknown scene: ${name}`);
  play(scene);
  await desktop.follow(scene.window);
  desktop.opened = scene.opened ?? {};
  await open(scene.window);
  await settle(scene.ready ?? (() => true));
  scene.adjust?.();
  await document.fonts.ready;
  await settle(() => true);
  await finish();
}
