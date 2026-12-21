import type { Meeting } from "@/meetings/meta";
import { clock } from "@/meetings/names";
import type { Turn } from "@/meetings/transcript";

export function transcriptText(meeting: Meeting, when: string, turns: Turn[]): string {
  const said = turns.map((turn) => `[${clock(turn.start)}] ${turn.text}`).join("\n\n");
  return `${meeting.title}\n${when}\n\n${said}\n`;
}
