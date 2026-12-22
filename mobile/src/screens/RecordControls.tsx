import * as Haptics from "expo-haptics";
import { StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { t } from "@/i18n/texts";
import type { Phase } from "@/recording/session";
import { session } from "@/state/app";
import { useSession } from "@/state/hooks";
import { RoundButton } from "@/ui/roundButton";
import { useColors } from "@/ui/theme";

function Toggle({ phase, size }: { phase: Phase; size: number }) {
  const paused = phase === "paused";
  return (
    <RoundButton
      icon={paused ? "record" : "pause"}
      label={t(paused ? "resume" : "pause")}
      size={size}
      back={paused ? "pinkSoft" : "chip"}
      ink={paused ? "pinkText" : "ink"}
      disabled={phase === "closing" || phase === "interrupted"}
      onPress={() => {
        void Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
        if (paused) session.resume();
        else session.pause();
      }}
    />
  );
}

export function RecordControls({ onMark, typing }: { onMark: () => void; typing: boolean }) {
  const colors = useColors();
  const { bottom } = useSafeAreaInsets();
  const phase = useSession((state) => state.phase);
  const closing = phase === "closing";

  const finish = async (): Promise<void> => {
    void Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
    await session.finish(t("interruptedWarning"));
  };

  const paddingBottom = typing ? 8 : Math.max(bottom, 16);
  return (
    <View style={[styles.controls, { paddingBottom, borderTopColor: colors.hairline }]}>
      <RoundButton
        icon="flag"
        label={t("mark")}
        size={typing ? 40 : 56}
        disabled={closing}
        onPress={() => {
          void Haptics.selectionAsync();
          onMark();
        }}
      />
      <Toggle phase={phase} size={typing ? 40 : 76} />
      <RoundButton
        icon="stop"
        label={t(closing ? "saving" : "finish")}
        size={typing ? 40 : 56}
        back="strong"
        ink="onStrong"
        disabled={closing}
        onPress={() => void finish()}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  controls: {
    flexDirection: "row",
    alignItems: "flex-end",
    justifyContent: "space-evenly",
    paddingTop: 12,
    borderTopWidth: StyleSheet.hairlineWidth,
  },
});
