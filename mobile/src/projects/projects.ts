import { asList, asObject, asText, readJson, writeJson, type Files } from "@/files/files";
import type { RemoteItem } from "@/sharepoint/graph";

export type Project = { id: string; name: string; link: string; folder?: RemoteItem };

const PATH = "projects.json";

function folderOf(value: unknown): RemoteItem | undefined {
  const folder = asObject(value);
  const [driveId, itemId] = [asText(folder.driveId), asText(folder.itemId)];
  return driveId && itemId ? { driveId, itemId, name: asText(folder.name) } : undefined;
}

function projectOf(value: unknown): Project {
  const project = asObject(value);
  const folder = folderOf(project.folder);
  return {
    id: asText(project.id),
    name: asText(project.name),
    link: asText(project.link),
    ...(folder && { folder }),
  };
}

export function isFolderLink(link: string): boolean {
  return /^https:\/\/[^/\s]+\.sharepoint\.com\/\S+$/i.test(link.trim());
}

export class Projects {
  private listeners = new Set<() => void>();
  private cached: Project[] | undefined;

  constructor(private readonly files: Files) {}

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly all = (): Project[] => {
    this.cached ??= asList(readJson(this.files, PATH))
      .map(projectOf)
      .filter((project) => project.id && project.name)
      .sort((one, other) => one.name.localeCompare(other.name));
    return this.cached;
  };

  named(name: string): Project | undefined {
    return this.all().find((project) => project.name === name);
  }

  save(project: Project): void {
    this.write([...this.all().filter((other) => other.id !== project.id), project]);
  }

  remove(id: string): void {
    this.write(this.all().filter((project) => project.id !== id));
  }

  private write(projects: Project[]): void {
    writeJson(this.files, PATH, projects);
    this.cached = undefined;
    for (const listener of this.listeners) listener();
  }
}
