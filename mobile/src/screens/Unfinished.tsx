import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { clock } from "@/meetings/names";
import { retryMeeting } from "@/recording/retry";
import { percentOf } from "@/screens/MeetingRow";
import { ModelCard } from "@/screens/ModelCard";
import { useModel, useQueue } from "@/state/hooks";
import { Button, Notice, Progress, Words } from "@/ui/parts";

function Transcribing({ meeting }: { meeting: Meeting }) {
  const queue = useQueue();
  const model = useModel();
  if (model.kind !== "ready") return <ModelCard />;
  const seconds = queue?.folder === meeting.folder ? queue.seconds : 0;
  const percent = percentOf(seconds, meeting.seconds);
  return (
    <View style={styles.progress}>
      <Words as="strong">{t("transcribing", { percent })}</Words>
      <Progress share={percent / 100} />
      <Words as="detail">{t("transcribedTo", { done: clock(seconds), total: clock(meeting.seconds) })}</Words>
      <Words as="detail">{t("keepOpen")}</Words>
    </View>
  );
}

export function Unfinished({ meeting }: { meeting: Meeting }) {
  const { state, folder, hasAudio, error } = meeting;
  if (state !== "error") return <Transcribing meeting={meeting} />;
  const help = t(hasAudio ? "failedDetail" : "notSavedDetail");
  return (
    <Notice icon="warning" title={t(hasAudio ? "notTranscribed" : "notSaved")} detail={`${help} ${error}`}>
      <Button label={t("retry")} onPress={() => void retryMeeting(folder)} />
    </Notice>
  );
}

const styles = StyleSheet.create({ progress: { gap: 10 } });
