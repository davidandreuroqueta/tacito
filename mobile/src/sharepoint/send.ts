import { asObject, asText, readJson, writeJson } from "@/files/files";
import type { Library } from "@/meetings/library";
import { isoLocal } from "@/meetings/names";
import type { Project, Projects } from "@/projects/projects";
import type { Graph, RemoteItem } from "@/sharepoint/graph";
import { destinationOf, markdownOf, pathOf } from "@/sharepoint/markdown";

const SENT_FILES = "sharepoint-files.json";

export type Sending = { library: Library; projects: Projects; graph: Graph; person: string };

function sentBefore(library: Library, folder: string): RemoteItem | undefined {
  const item = asObject(asObject(readJson(library.files, SENT_FILES))[folder]);
  const [driveId, itemId] = [asText(item.driveId), asText(item.itemId)];
  return driveId && itemId ? { driveId, itemId, name: asText(item.name) } : undefined;
}

export function forgetSent({ files }: Library, folder: string): void {
  const kept = Object.entries(asObject(readJson(files, SENT_FILES))).filter(([name]) => name !== folder);
  if (files.exists(SENT_FILES)) writeJson(files, SENT_FILES, Object.fromEntries(kept));
}

async function folderOf({ graph, projects }: Sending, project: Project): Promise<RemoteItem> {
  if (project.folder) return project.folder;
  const folder = await graph.folderOf(project.link);
  projects.save({ ...project, folder });
  return folder;
}

async function upload(sending: Sending, folder: string, project: Project): Promise<string> {
  const { library, graph, person } = sending;
  const meeting = library.meeting(folder);
  const turns = library.turns(folder);
  if (!meeting || turns.length === 0) throw new Error("the meeting has no transcript yet");
  const destination = destinationOf(meeting, person);
  const root = await folderOf(sending, project);
  const own = await graph.folderIn(root, destination.person);
  const month = await graph.folderIn(own, destination.month);
  const previous = sentBefore(library, folder);
  const name = await graph.freeName(month, destination.file, previous);
  const file = await graph.save(month, name, markdownOf(meeting, turns, person));
  writeJson(library.files, SENT_FILES, { ...asObject(readJson(library.files, SENT_FILES)), [folder]: file });
  if (previous && (previous.itemId !== file.itemId || previous.driveId !== file.driveId))
    await graph.remove(previous);
  return `${project.name}/${pathOf({ ...destination, file: name })}`;
}

export async function sendToSharePoint(sending: Sending, folder: string, project: Project): Promise<void> {
  const at = (): string => isoLocal(new Date());
  try {
    const detail = await upload(sending, folder, project);
    sending.library.sent(folder, { state: "sent", at: at(), detail });
  } catch (error) {
    const reason = error instanceof Error ? error.message : String(error);
    sending.library.sent(folder, { state: "error", at: at(), error: reason });
    throw error;
  }
}
