import type { Library } from "@/meetings/library";
import type { Projects } from "@/projects/projects";
import { SAMPLE_MEETINGS, SAMPLE_NAME, SAMPLE_PROJECTS } from "@/samples/samples";
import type { SettingsStore } from "@/settings/settings";

type Stores = { library: Library; projects: Projects; settings: SettingsStore };

const ENGINE = "sample";
const MINUTE_MS = 60_000;

export function seedSamples({ library, projects, settings }: Stores, now = new Date()): void {
  settings.change({ name: SAMPLE_NAME });
  for (const project of SAMPLE_PROJECTS) projects.save(project);
  SAMPLE_MEETINGS.forEach((sample, index) => {
    const start = new Date(now.getTime() - sample.minutesAgo * MINUTE_MS);
    const { title, project, seconds, notes, turns } = sample;
    const folder = library.begin(start, { id: `sample-${index}`, title, project, system: "ios" });
    library.recorded(folder, seconds);
    library.saveNotes(folder, notes);
    library.transcribed(
      folder,
      turns.map((turn) => ({ ...turn, speaker: "Room", track: "room" })),
      ENGINE,
    );
    if (sample.summary) library.summarized(folder, sample.summary);
    if (sample.sentAs)
      library.sent(folder, { state: "sent", at: start.toISOString(), detail: sample.sentAs });
  });
}
