import { useRouter } from "expo-router";
import { useState } from "react";
import { Pressable, StyleSheet, Text } from "react-native";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { beginRecording } from "@/recording/begin";
import { useSession } from "@/state/hooks";
import { Icon } from "@/ui/icon";
import { useColors } from "@/ui/theme";

export function RecordButton() {
  const colors = useColors();
  const router = useRouter();
  const [starting, setStarting] = useState(false);
  const recording = useSession((state) => state.phase !== "idle");
  const seconds = useSession((state) => Math.floor(state.seconds));

  const press = async (): Promise<void> => {
    setStarting(true);
    if (await beginRecording()) router.push("/record");
    setStarting(false);
  };

  const back = recording ? colors.pinkSoft : colors.strong;
  const ink = recording ? colors.pinkText : colors.onStrong;
  return (
    <Pressable
      accessibilityRole="button"
      disabled={starting}
      android_ripple={{ color: "#ffffff33", foreground: true }}
      onPress={() => void press()}
      style={[styles.button, { backgroundColor: back }]}
    >
      <Icon name="record" color={ink} size={22} />
      <Text style={[styles.label, { color: ink }]}>
        {recording ? `${t("recordingNow")} ${clock(seconds)}` : t("record")}
      </Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  button: {
    minHeight: 56,
    borderRadius: 28,
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    gap: 10,
    overflow: "hidden",
  },
  label: { fontSize: 18, fontWeight: "600", fontVariant: ["tabular-nums"] },
});
