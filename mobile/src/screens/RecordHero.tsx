import { StyleSheet, Text, View } from "react-native";
import { t, type TextKey } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import type { Phase } from "@/recording/session";
import { useSession } from "@/state/hooks";
import { LiveDot } from "@/ui/liveDot";
import { useColors } from "@/ui/theme";
import { Wave } from "@/ui/wave";

const STATE_TEXT: Partial<Record<Phase, TextKey>> = {
  recording: "recordingNow",
  paused: "paused",
  interrupted: "paused",
  closing: "saving",
};

export function RecordState({ compact = false }: { compact?: boolean }) {
  const colors = useColors();
  const phase = useSession((state) => state.phase);
  const seconds = useSession((state) => Math.floor(state.seconds));
  const live = phase === "recording";
  const key = STATE_TEXT[phase];
  return (
    <View style={styles.state} accessibilityLiveRegion="polite">
      <LiveDot live={live} />
      <Text style={[styles.stateText, { color: live ? colors.pinkText : colors.secondary }]}>
        {`${key ? t(key) : ""}${compact ? ` ${clock(seconds)}` : ""}`}
      </Text>
    </View>
  );
}

export function RecordHero() {
  const colors = useColors();
  const seconds = useSession((state) => Math.floor(state.seconds));
  const live = useSession((state) => state.phase === "recording");
  return (
    <View style={styles.hero}>
      <RecordState />
      <Text
        accessibilityRole="timer"
        maxFontSizeMultiplier={1.2}
        style={[styles.time, { color: live ? colors.ink : colors.secondary }]}
      >
        {clock(seconds)}
      </Text>
      <Wave />
    </View>
  );
}

const styles = StyleSheet.create({
  hero: { alignItems: "center", gap: 4, paddingTop: 8, paddingBottom: 12 },
  state: { flexDirection: "row", alignItems: "center", gap: 8 },
  stateText: { fontSize: 15, fontWeight: "600", fontVariant: ["tabular-nums"] },
  time: { fontSize: 68, lineHeight: 78, fontWeight: "300", letterSpacing: -2, fontVariant: ["tabular-nums"] },
});
