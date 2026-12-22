import { Pressable, StyleSheet, Text, View } from "react-native";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { useRecordButton } from "@/recording/useRecordButton";
import { useSession } from "@/state/hooks";
import { Icon } from "@/ui/icon";
import { LiveDot } from "@/ui/liveDot";
import { useColors } from "@/ui/theme";

export function RecordAccessory() {
  const colors = useColors();
  const { recording, starting, press } = useRecordButton();
  const phase = useSession((state) => state.phase);
  const seconds = useSession((state) => Math.floor(state.seconds));
  const live = phase === "recording";
  return (
    <Pressable
      accessibilityRole="button"
      disabled={starting}
      onPress={() => void press()}
      style={({ pressed }) => [styles.bar, { opacity: pressed ? 0.6 : 1 }]}
    >
      {recording ? (
        <>
          <LiveDot live={live} />
          <Text style={[styles.label, { color: colors.ink }]}>{t(live ? "recordingNow" : "paused")}</Text>
          <Text style={[styles.label, styles.time, { color: colors.pinkText }]}>{clock(seconds)}</Text>
        </>
      ) : (
        <View style={styles.start}>
          <Icon name="recordFilled" color={colors.pink} size={24} />
          <Text style={[styles.label, { color: colors.ink }]}>{t("record")}</Text>
        </View>
      )}
    </Pressable>
  );
}

const styles = StyleSheet.create({
  bar: { flex: 1, flexDirection: "row", alignItems: "center", gap: 10, paddingHorizontal: 20 },
  start: { flex: 1, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 8 },
  label: { fontSize: 17, fontWeight: "600" },
  time: { marginLeft: "auto", fontVariant: ["tabular-nums"] },
});
