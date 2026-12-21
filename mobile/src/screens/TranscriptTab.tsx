import { useState } from "react";
import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { clock } from "@/meetings/names";
import { ModelCard } from "@/screens/ModelCard";
import { percentOf } from "@/screens/MeetingRow";
import type { Player } from "@/screens/usePlayer";
import { copyTranscript } from "@/sharing/share";
import { library } from "@/state/app";
import { useModel, useQueue } from "@/state/hooks";
import { Button, Chip, layout, Notice, Progress, Words } from "@/ui/parts";

function CopyButton({ meeting }: { meeting: Meeting }) {
  const [copied, setCopied] = useState(false);
  return (
    <Chip
      icon={copied ? "check" : "copy"}
      label={t(copied ? "copied" : "copy")}
      onPress={() =>
        void copyTranscript(meeting).then(() => {
          setCopied(true);
        })
      }
    />
  );
}

function Waiting({ meeting }: { meeting: Meeting }) {
  const queue = useQueue();
  const model = useModel();
  if (model.kind !== "ready") return <ModelCard />;
  const seconds = queue?.folder === meeting.folder ? queue.seconds : 0;
  const share = percentOf(seconds, meeting.seconds);
  return (
    <View style={styles.waiting}>
      <Words as="strong">{t("transcribing", { percent: share })}</Words>
      <Progress share={share / 100} />
      <Words as="detail">{t("transcribedTo", { done: clock(seconds), total: clock(meeting.seconds) })}</Words>
      <Words as="detail">{t("keepOpen")}</Words>
    </View>
  );
}

type TranscriptTabProps = { meeting: Meeting; player: Player | undefined; onRetry: () => void };

export function TranscriptTab({ meeting, player, onRetry }: TranscriptTabProps) {
  if (meeting.state === "error") {
    const { hasAudio, error } = meeting;
    const help = t(hasAudio ? "failedDetail" : "notSavedDetail");
    return (
      <Notice icon="warning" title={t(hasAudio ? "notTranscribed" : "notSaved")} detail={`${help} ${error}`}>
        <Button label={t("retry")} onPress={onRetry} />
      </Notice>
    );
  }
  if (meeting.state !== "transcribed") return <Waiting meeting={meeting} />;
  const turns = library.turns(meeting.folder);
  if (turns.length === 0) return <Words as="detail">{t("emptyTranscript")}</Words>;
  return (
    <View style={styles.turns}>
      <View style={layout.across}>
        <CopyButton meeting={meeting} />
      </View>
      {turns.map((turn) => (
        <View key={turn.start} style={styles.turn}>
          <Chip
            label={clock(turn.start)}
            {...(player && {
              icon: "play" as const,
              onPress: () => {
                player.playAt(turn.start);
              },
            })}
          />
          <Words selectable>{turn.text}</Words>
        </View>
      ))}
      <Words as="detail">{t("voicesLater")}</Words>
    </View>
  );
}

const styles = StyleSheet.create({
  waiting: { gap: 10 },
  turns: { gap: 20 },
  turn: { gap: 6, alignItems: "flex-start" },
});
