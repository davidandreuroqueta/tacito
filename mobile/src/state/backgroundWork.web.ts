import { seedSamples } from "@/samples/seed";
import { library, projects, session, settings } from "@/state/app";

const TICK_MS = 100;

export function startBackgroundWork(): () => void {
  if (library.meetings().length === 0) seedSamples({ library, projects, settings });
  const ticking = setInterval(() => {
    session.tick();
  }, TICK_MS);
  return () => {
    clearInterval(ticking);
  };
}
