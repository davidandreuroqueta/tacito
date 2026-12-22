import { Link } from "expo-router";
import { Pressable, StyleSheet, View } from "react-native";
import { duration, t, timeOfDay } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import type { Match } from "@/meetings/search";
import { throwAway } from "@/screens/throwAway";
import { SwipeRow } from "@/screens/SwipeRow";
import { offerComputer } from "@/sharing/offer";
import { useModel, useQueue } from "@/state/hooks";
import { Icon } from "@/ui/icon";
import { Words } from "@/ui/parts";
import { IS_IOS } from "@/ui/platform";
import { GUTTER, useColors, type Colors } from "@/ui/theme";

type Status = { text: string; tone: keyof Colors } | undefined;

export const percentOf = (seconds: number, total: number): number =>
  total > 0 ? Math.min(99, Math.round((seconds / total) * 100)) : 0;

function useStatus(meeting: Meeting): Status {
  const queue = useQueue();
  const model = useModel();
  if (meeting.state === "error")
    return { text: t(meeting.hasAudio ? "notTranscribed" : "notSaved"), tone: "warning" };
  if (meeting.state === "transcribed") {
    return meeting.sharePoint?.state === "sent" ? { text: t("sentToSharePoint"), tone: "green" } : undefined;
  }
  if (queue?.folder === meeting.folder) {
    return {
      text: t("transcribing", { percent: percentOf(queue.seconds, meeting.seconds) }),
      tone: "pinkText",
    };
  }
  return { text: t(model.kind === "missing" ? "waitingForModel" : "waitingTurn"), tone: "secondary" };
}

function Facts({ match: { meeting, said } }: { match: Match }) {
  const status = useStatus(meeting);
  const facts = [timeOfDay(meeting.start), duration(meeting.seconds), meeting.project]
    .filter(Boolean)
    .join(" · ");
  return (
    <View style={styles.text}>
      <Words as="strong" numberOfLines={2}>
        {meeting.title}
      </Words>
      <Words as="detail" numberOfLines={1}>
        {facts}
      </Words>
      {said && (
        <Words as="detail" tone="ink" numberOfLines={2}>
          {said.text}
        </Words>
      )}
      {status && (
        <Words as="detail" tone={status.tone} numberOfLines={1}>
          {status.text}
        </Words>
      )}
    </View>
  );
}

export function MeetingRow({ match }: { match: Match }) {
  const colors = useColors();
  const { meeting, said } = match;
  const { folder } = meeting;
  const remove = (): void => {
    throwAway(folder);
  };
  const send = (): void => {
    void offerComputer(meeting);
  };
  return (
    <SwipeRow
      actions={[
        { icon: "computer", label: t("send"), tone: "blue", onPress: send },
        { icon: "trash", label: t("delete"), tone: "red", onPress: remove },
      ]}
    >
      <Link
        href={{ pathname: "/meeting/[folder]", params: { folder, ...(said && { at: said.at }) } }}
        asChild
      >
        <Link.Trigger>
          <Pressable accessibilityRole="button" android_ripple={{ color: "#8080801f", foreground: true }}>
            {({ pressed }) => (
              <View
                style={[styles.row, { backgroundColor: pressed && IS_IOS ? colors.chip : colors.background }]}
              >
                <View style={[styles.mark, { backgroundColor: colors.chip }]}>
                  <Icon name={meeting.imported ? "audio" : "meetings"} color={colors.secondary} size={20} />
                </View>
                <Facts match={match} />
              </View>
            )}
          </Pressable>
        </Link.Trigger>
        <Link.Menu>
          <Link.MenuAction title={t("sendToComputer")} icon="laptopcomputer" onPress={send} />
          <Link.MenuAction title={t("deleteMeeting")} icon="trash" destructive onPress={remove} />
        </Link.Menu>
      </Link>
    </SwipeRow>
  );
}

const styles = StyleSheet.create({
  row: { paddingHorizontal: GUTTER, paddingVertical: 11, flexDirection: "row", gap: 14 },
  mark: { width: 44, height: 44, borderRadius: 12, alignItems: "center", justifyContent: "center" },
  text: { flex: 1, gap: 1 },
});
