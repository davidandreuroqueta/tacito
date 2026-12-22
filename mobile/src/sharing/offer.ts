import type { Meeting } from "@/meetings/meta";
import { copyTranscript, sendToComputer, shareAudio, shareMarkdown, shareText } from "@/sharing/share";
import { tellFailure } from "@/ui/tellFailure";

const offering =
  (share: (meeting: Meeting) => Promise<void>) =>
  async (meeting: Meeting): Promise<void> => {
    try {
      await share(meeting);
    } catch (error) {
      tellFailure("sendFailed", "sendFailedDetail", error);
    }
  };

export const offerComputer = offering(sendToComputer);
export const offerText = offering(shareText);
export const offerMarkdown = offering(shareMarkdown);
export const offerAudio = offering(shareAudio);
export const offerCopy = offering(copyTranscript);
