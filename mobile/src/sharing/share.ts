import { setStringAsync } from "expo-clipboard";
import { shareAsync } from "expo-sharing";
import { dateAndTime } from "@/i18n/texts";
import { AUDIO_FILE } from "@/meetings/library";
import type { Meeting } from "@/meetings/meta";
import { destinationOf, markdownOf, safeName } from "@/sharepoint/markdown";
import { BUNDLE_TYPE, BUNDLE_UTI } from "@/sharing/bundle";
import { bundleMeeting, copyOf, textFile } from "@/sharing/bundleFile";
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

export async function shareText(meeting: Meeting): Promise<void> {
  const text = transcriptText(meeting, dateAndTime(meeting.start), library.turns(meeting.folder));
  await shareAsync(textFile(`${safeName(meeting.title)}.txt`, text), {
    mimeType: "text/plain",
    UTI: "public.plain-text",
  });
}

export async function shareAudio(meeting: Meeting): Promise<void> {
  const audio = library.files.uri(library.path(meeting.folder, AUDIO_FILE));
  await shareAsync(copyOf(audio, `${safeName(meeting.title)}.m4a`), {
    mimeType: "audio/mp4",
    UTI: "com.apple.m4a-audio",
  });
}

export async function copyTranscript(meeting: Meeting): Promise<void> {
  await setStringAsync(transcriptText(meeting, dateAndTime(meeting.start), library.turns(meeting.folder)));
}
