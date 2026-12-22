import { readFileSync } from "node:fs";
import { join } from "node:path";
import { strFromU8, unzipSync } from "fflate";
import { memoryFiles } from "@/files/memoryFiles";
import { Library } from "@/meetings/library";
import { Projects } from "@/projects/projects";
import { Graph, GraphError, sharingToken, type Fetch } from "@/sharepoint/graph";
import { destinationOf, markdownOf, pathOf, safeName } from "@/sharepoint/markdown";
import { forgetSent, sendToSharePoint } from "@/sharepoint/send";
import { bundledNames, writeBundle } from "@/sharing/bundle";
import { transcriptText } from "@/sharing/plainText";

const SAMPLE = join(__dirname, "../../Tests/ContractSamples/phone-meeting");
const FOLDER = "2026-12-03_0905_Visit-to-the-Acme-plant";
const PERSON = "Sam Taylor";
const NAMES = ["meta.json", "transcript.json", "notes.md", "notes.json"];

const sample = (name: string): string => readFileSync(join(SAMPLE, name), "utf8");

function sampleLibrary(): Library {
  return new Library(
    memoryFiles(Object.fromEntries(NAMES.map((name) => [`meetings/${FOLDER}/${name}`, sample(name)]))),
  );
}

function sampleMeeting(library = sampleLibrary()) {
  const meeting = library.meeting(FOLDER);
  if (!meeting) throw new Error("the sample is not a meeting");
  return meeting;
}

describe("the contract with the computer", () => {
  it("reads the shared sample", () => {
    const library = sampleLibrary();
    expect(sampleMeeting(library)).toMatchObject({ state: "transcribed", project: "Acme", hasText: true });
    expect(library.notes(FOLDER).map((paragraph) => paragraph.t)).toEqual([75, 655]);
  });

  it("writes the keys of the shared sample", () => {
    const library = new Library(memoryFiles());
    const folder = library.begin(new Date(), { id: "one", title: "Visit", project: "Acme", system: "ios" });
    library.recorded(folder, 60);
    library.transcribed(folder, [], "engine");
    library.sent(folder, { state: "sent", at: "now", detail: "path" });
    expect(Object.keys(library.meta(folder)).sort()).toEqual(
      Object.keys(JSON.parse(sample("meta.json"))).sort(),
    );
  });

  it("packs the files of a meeting in one", async () => {
    const pieces: Uint8Array[] = [];
    const names = bundledNames((name) => name !== "notes.json", "room.m4a");
    expect(names).toEqual(["meta.json", "transcript.json", "notes.md", "room.m4a"]);
    await writeBundle(
      names.map((name) => ({ name, chunks: [Buffer.from(name), Buffer.from("!")] })),
      (bytes) => pieces.push(bytes),
    );
    const unpacked = unzipSync(Buffer.concat(pieces));
    expect(Object.entries(unpacked).map(([name, bytes]) => [name, strFromU8(bytes)])).toEqual(
      names.map((name) => [name, `${name}!`]),
    );
  });

  it("copies the transcript as text", () => {
    const library = sampleLibrary();
    const text = transcriptText(sampleMeeting(library), "3 Dec", library.turns(FOLDER));
    expect(text).toMatch(/^Visit to the Acme plant\n3 Dec\n\n\[1:12\] The line stops/);
  });
});

describe("the file for SharePoint", () => {
  it("is the one the plugin of the computer writes", () => {
    const library = sampleLibrary();
    expect(markdownOf(sampleMeeting(library), library.turns(FOLDER), PERSON)).toBe(sample("sharepoint.md"));
    expect(pathOf(destinationOf(sampleMeeting(), PERSON))).toBe(
      "Sam Taylor/2026-12/2026-12-03 0905 Visit to the Acme plant.md",
    );
  });

  it("has a name SharePoint accepts", () => {
    expect(safeName("Q1: plan / review?")).toBe("Q1- plan - review-");
    expect(safeName("  Budget \t\n review.. ")).toBe("Budget review");
    expect(safeName("x".repeat(300))).toHaveLength(120);
    expect(destinationOf({ ...sampleMeeting(), start: "soon", title: "Chat" }, "a/b")).toEqual({
      person: "a-b",
      month: "undated",
      file: "Chat.md",
    });
  });
});

class FakeDrive {
  readonly calls: string[] = [];
  readonly known = new Set<string>();
  readonly saved = new Map<string, string>();
  refuse: { status: number; message: string } | undefined;

  readonly fetch: Fetch = (url, init) => {
    const path = decodeURIComponent(url.replace("https://graph.microsoft.com/v1.0", ""));
    const method = init?.method ?? "GET";
    this.calls.push(`${method} ${path}`);
    if (this.refuse) return this.answer(this.refuse.status, { error: { message: this.refuse.message } });
    const answers: Record<string, () => Promise<Response>> = {
      GET: () => this.found(path),
      POST: () => this.item(this.made(init?.body as string)),
      PUT: () => this.item(this.kept(path, init?.body as string)),
    };
    return (answers[method] ?? (() => this.answer(404, {})))();
  };

  private found(path: string): Promise<Response> {
    if (path.startsWith("/shares/")) return this.item("root", { folder: {} });
    const name = path.split(":/")[1] ?? "";
    return this.known.has(name) || this.saved.has(name) ? this.item(name) : this.answer(404, {});
  }

  private made(body: string): string {
    const { name } = JSON.parse(body) as { name: string };
    this.known.add(name);
    return name;
  }

  private kept(path: string, body: string): string {
    const name = path.split(":/")[1]?.replace(":/content", "").replace(/:$/, "") ?? "";
    this.saved.set(name, body);
    return name;
  }

  private item(id: string, more: object = {}): Promise<Response> {
    return this.answer(200, { id, name: id, parentReference: { driveId: "drive" }, ...more });
  }

  private answer(status: number, body: object): Promise<Response> {
    return Promise.resolve({ ok: status < 400, status, json: () => Promise.resolve(body) } as Response);
  }
}

function sending() {
  const library = sampleLibrary();
  const projects = new Projects(memoryFiles());
  const project = { id: "acme", name: "Acme", link: "https://example.sharepoint.com/:f:/s/acme/x" };
  projects.save(project);
  const drive = new FakeDrive();
  const graph = new Graph(drive.fetch, () => Promise.resolve("token"));
  return { drive, project, projects, library, all: { library, projects, graph, person: PERSON } };
}

describe("sending to SharePoint", () => {
  it("creates the folders it needs and remembers where it sent the meeting", async () => {
    const { drive, project, projects, library, all } = sending();
    await sendToSharePoint(all, FOLDER, project);
    expect([...drive.known]).toEqual([PERSON, "2026-12"]);
    expect([...drive.saved.values()]).toEqual([sample("sharepoint.md")]);
    expect(projects.named("Acme")?.folder).toEqual({ driveId: "drive", itemId: "root", name: "root" });
    expect(library.meeting(FOLDER)?.sharePoint).toMatchObject({
      state: "sent",
      detail: "Acme/Sam Taylor/2026-12/2026-12-03 0905 Visit to the Acme plant.md",
    });
  });

  it("replaces the file it sent before when the title changes", async () => {
    const { drive, projects, project, library, all } = sending();
    await sendToSharePoint(all, FOLDER, project);
    library.rename(FOLDER, "Plant visit");
    await sendToSharePoint(all, FOLDER, projects.named("Acme") ?? project);
    expect(drive.calls.filter((call) => call.startsWith("GET /shares"))).toHaveLength(1);
    expect(drive.calls.at(-1)).toContain(
      "DELETE /drives/drive/items/2026-12-03 0905 Visit to the Acme plant.md",
    );
    expect(drive.saved.size).toBe(2);
  });

  it("keeps apart two meetings with the same name", async () => {
    const { drive, projects, project, library, all } = sending();
    drive.saved.set("2026-12-03 0905 Visit to the Acme plant.md", "of a colleague");
    await sendToSharePoint(all, FOLDER, project);
    await sendToSharePoint(all, FOLDER, projects.named("Acme") ?? project);
    expect([...drive.saved]).toEqual([
      ["2026-12-03 0905 Visit to the Acme plant.md", "of a colleague"],
      ["2026-12-03 0905 Visit to the Acme plant (2).md", sample("sharepoint.md")],
    ]);
    expect(library.meeting(FOLDER)?.sharePoint?.detail).toMatch(/plant \(2\)\.md$/);
    forgetSent(library, FOLDER);
    expect(library.files.readText("sharepoint-files.json").trim()).toBe("{}");
  });

  it("keeps the reason when it is refused", async () => {
    const { drive, project, library, all } = sending();
    drive.refuse = { status: 403, message: "Access denied" };
    await expect(sendToSharePoint(all, FOLDER, project)).rejects.toThrow(GraphError);
    expect(library.meeting(FOLDER)?.sharePoint).toMatchObject({ state: "error", error: "Access denied" });
  });

  it("sends nothing without a transcript", async () => {
    const { drive, project, library, all } = sending();
    library.files.remove(library.path(FOLDER, "transcript.json"));
    await expect(sendToSharePoint(all, FOLDER, project)).rejects.toThrow("no transcript");
    expect(drive.calls).toEqual([]);
  });

  it("encodes a pasted link as Graph asks", () => {
    expect(
      sharingToken("https://onedrive.live.com/redir?resid=1231244193912!12&authKey=1201919!12921!1"),
    ).toBe(
      "u!aHR0cHM6Ly9vbmVkcml2ZS5saXZlLmNvbS9yZWRpcj9yZXNpZD0xMjMxMjQ0MTkzOTEyITEyJmF1dGhLZXk9MTIwMTkxOSExMjkyMSEx",
    );
  });
});
