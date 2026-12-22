import { getSharedPayloads } from "expo-sharing";
import { bring, openedFile } from "@/recording/incoming";

function sharedFile(path: string): ReturnType<typeof openedFile> {
  if (!path.includes("expo-sharing")) return undefined;
  const shared = getSharedPayloads().find(({ mimeType }) => mimeType?.startsWith("audio/"));
  return shared && openedFile(shared.value);
}

export function redirectSystemPath({ path }: { path: string; initial: boolean }): string {
  try {
    const audio = openedFile(path) ?? sharedFile(path);
    if (!audio) return path.includes("expo-sharing") ? "/" : path;
    bring(audio);
    return "/import";
  } catch {
    return "/";
  }
}
