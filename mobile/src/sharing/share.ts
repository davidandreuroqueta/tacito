import { setStringAsync } from "expo-clipboard";
import { shareAsync } from "expo-sharing";
import { dateAndTime } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { destinationOf, markdownOf } from "@/sharepoint/markdown";
import { BUNDLE_TYPE, BUNDLE_UTI } from "@/sharing/bundle";
import { bundleMeeting, textFile } from "@/sharing/bundleFile";
import { transcriptText } from "@/sharing/plainText";
import { library, settings } from "@/state/app";

const MARKDOWN_TYPE = "text/markdown";
const MARKDOWN_UTI = "net.daringfireball.markdown";

export async function sendToComputer({ folder, hasAudio, state }: Meeting): Promise<void> {
  const withAudio = hasAudio && (settings.current().shareAudio || state !== "transcribed");
  const bundle = await bundleMeeting(library, folder, withAudio);
  await shareAsync(bundle, { mimeType: BUNDLE_TYPE, UTI: BUNDLE_UTI });
}

export async function shareMarkdown(meeting: Meeting): Promise<void> {
  const { name } = settings.current();
  const { file } = destinationOf(meeting, name);
  const text = markdownOf(meeting, library.turns(meeting.folder), name);
  await shareAsync(textFile(file, text), { mimeType: MARKDOWN_TYPE, UTI: MARKDOWN_UTI });
}

export async function copyTranscript(meeting: Meeting): Promise<void> {
  await setStringAsync(transcriptText(meeting, dateAndTime(meeting.start), library.turns(meeting.folder)));
}
