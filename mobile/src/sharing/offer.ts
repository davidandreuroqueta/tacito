import { Alert } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { copyTranscript, sendToComputer, shareAudio, shareMarkdown, shareText } from "@/sharing/share";

const offering =
  (share: (meeting: Meeting) => Promise<void>) =>
  async (meeting: Meeting): Promise<void> => {
    try {
      await share(meeting);
    } catch (error) {
      Alert.alert(t("sendFailed"), error instanceof Error ? error.message : String(error));
    }
  };

export const offerComputer = offering(sendToComputer);
export const offerText = offering(shareText);
export const offerMarkdown = offering(shareMarkdown);
export const offerAudio = offering(shareAudio);
export const offerCopy = offering(copyTranscript);
