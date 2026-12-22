import { asObject, asText } from "@/files/files";

const GRAPH = "https://graph.microsoft.com/v1.0";

export type RemoteItem = { driveId: string; itemId: string; name: string };

export class GraphError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

export type Fetch = (url: string, init?: RequestInit) => Promise<Response>;

export function sharingToken(link: string): string {
  const base64 = btoa(String.fromCharCode(...new TextEncoder().encode(link.trim())));
  return `u!${base64.replace(/=+$/, "").replace(/\//g, "_").replace(/\+/g, "-")}`;
}

function itemOf(value: unknown): RemoteItem {
  const item = asObject(value);
  const driveId = asText(asObject(item.parentReference).driveId);
  if (!driveId || !asText(item.id)) throw new GraphError(0, "the answer has no item");
  return { driveId, itemId: asText(item.id), name: asText(item.name) };
}

export class Graph {
  constructor(
    private readonly fetch: Fetch,
    private readonly token: () => Promise<string>,
  ) {}

  async folderOf(link: string): Promise<RemoteItem> {
    const item = asObject(await this.json("GET", `/shares/${sharingToken(link)}/driveItem`));
    if (!item.folder) throw new GraphError(400, "the link is not a folder");
    return itemOf(item);
  }

  async folderIn(parent: RemoteItem, name: string): Promise<RemoteItem> {
    const found = await this.child(parent, name);
    if (found) return found;
    try {
      const body = { name, folder: {}, "@microsoft.graph.conflictBehavior": "fail" };
      return itemOf(await this.json("POST", `${this.at(parent)}/children`, JSON.stringify(body)));
    } catch (error) {
      const created =
        error instanceof GraphError && error.status === 409 ? await this.child(parent, name) : undefined;
      if (created) return created;
      throw error;
    }
  }

  async freeName(parent: RemoteItem, name: string, own: RemoteItem | undefined): Promise<string> {
    let free = name;
    for (let number = 2; ; number += 1) {
      const found = await this.child(parent, free);
      if (!found || found.itemId === own?.itemId) return free;
      free = name.replace(/(\.md)?$/, ` (${number})$1`);
    }
  }

  async save(parent: RemoteItem, name: string, text: string): Promise<RemoteItem> {
    const path = `${this.at(parent)}:/${encodeURIComponent(name)}:/content`;
    return itemOf(await this.json("PUT", path, text, "text/markdown; charset=utf-8"));
  }

  async remove(item: RemoteItem): Promise<void> {
    try {
      await this.call("DELETE", this.at(item));
    } catch (error) {
      if (!(error instanceof GraphError && error.status === 404)) throw error;
    }
  }

  private async child(parent: RemoteItem, name: string): Promise<RemoteItem | undefined> {
    try {
      return itemOf(await this.json("GET", `${this.at(parent)}:/${encodeURIComponent(name)}`));
    } catch (error) {
      if (error instanceof GraphError && error.status === 404) return undefined;
      throw error;
    }
  }

  private at({ driveId, itemId }: RemoteItem): string {
    return `/drives/${encodeURIComponent(driveId)}/items/${encodeURIComponent(itemId)}`;
  }

  private async json(
    method: string,
    path: string,
    body?: string,
    type = "application/json",
  ): Promise<unknown> {
    return (await this.call(method, path, body, type)).json();
  }

  private async call(method: string, path: string, body?: string, type?: string): Promise<Response> {
    const headers: Record<string, string> = { Authorization: `Bearer ${await this.token()}` };
    if (body !== undefined && type) headers["Content-Type"] = type;
    const answer = await this.fetch(`${GRAPH}${path}`, {
      method,
      headers,
      ...(body !== undefined && { body }),
    });
    if (!answer.ok) throw new GraphError(answer.status, await this.reason(answer));
    return answer;
  }

  private async reason(answer: Response): Promise<string> {
    try {
      return asText(asObject(asObject(await answer.json()).error).message) || `HTTP ${answer.status}`;
    } catch {
      return `HTTP ${answer.status}`;
    }
  }
}
