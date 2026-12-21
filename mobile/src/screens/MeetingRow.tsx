import { Link } from "expo-router";
import { Pressable, StyleSheet, View } from "react-native";
import { duration, t, timeOfDay } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { useModel, useQueue } from "@/state/hooks";
import { Icon } from "@/ui/icon";
import { Words } from "@/ui/parts";
import { useColors, type Colors } from "@/ui/theme";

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

export function MeetingRow({ meeting }: { meeting: Meeting }) {
  const colors = useColors();
  const status = useStatus(meeting);
  const facts = [timeOfDay(meeting.start), duration(meeting.seconds), meeting.project]
    .filter(Boolean)
    .join(" · ");
  return (
    <Link href={{ pathname: "/meeting/[folder]", params: { folder: meeting.folder } }} asChild>
      <Pressable accessibilityRole="button" android_ripple={{ color: "#8080801f" }} style={styles.row}>
        <View style={[styles.mark, { backgroundColor: colors.chip }]}>
          <Icon name="meetings" color={colors.secondary} size={20} />
        </View>
        <View style={styles.text}>
          <Words as="strong" numberOfLines={2}>
            {meeting.title}
          </Words>
          <Words as="detail" numberOfLines={1}>
            {facts}
          </Words>
          {status && (
            <Words as="detail" tone={status.tone} numberOfLines={1}>
              {status.text}
            </Words>
          )}
        </View>
      </Pressable>
    </Link>
  );
}

const styles = StyleSheet.create({
  row: { paddingHorizontal: 20, paddingVertical: 11, flexDirection: "row", gap: 14 },
  mark: { width: 44, height: 44, borderRadius: 12, alignItems: "center", justifyContent: "center" },
  text: { flex: 1, gap: 1 },
});
