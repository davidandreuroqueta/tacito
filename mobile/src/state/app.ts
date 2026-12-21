import { appFiles } from "@/files/appFiles";
import { Library } from "@/meetings/library";
import { Projects } from "@/projects/projects";
import { closeRecording, phoneArchiver } from "@/recording/close";
import { device } from "@/recording/device";
import { rawPath } from "@/recording/options";
import { RecordingSession } from "@/recording/session";
import { SettingsStore } from "@/settings/settings";

export const library = new Library(appFiles);
export const projects = new Projects(appFiles);
export const settings = new SettingsStore(appFiles);

export const session = new RecordingSession(library, device, (folder, warnings) =>
  closeRecording(library, folder, rawPath(folder), phoneArchiver, warnings),
);
