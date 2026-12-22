import { StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { t } from "@/i18n/texts";
import { JUMP, type Playback } from "@/playback/playback";
import { useMoment } from "@/screens/usePlayback";
import { Icon, type IconName } from "@/ui/icon";
import { PressScale } from "@/ui/pressScale";
import { Scrubber } from "@/screens/Scrubber";
import { GUTTER, useColors } from "@/ui/theme";
import { useKeyboardShown } from "@/ui/useKeyboardShown";

function Jump({ icon, label, onPress }: { icon: IconName; label: string; onPress: () => void }) {
  const colors = useColors();
  return (
    <PressScale accessibilityLabel={label} onPress={onPress} style={styles.jump}>
      <Icon name={icon} color={colors.ink} size={28} />
    </PressScale>
  );
}

function Speed({ playback }: { playback: Playback }) {
  const colors = useColors();
  const rate = useMoment(playback, (moment) => moment.rate);
  return (
    <PressScale
      accessibilityLabel={t("speed")}
      accessibilityValue={{ text: `${rate}×` }}
      onPress={() => {
        playback.nextRate();
      }}
      style={styles.side}
    >
      <Text maxFontSizeMultiplier={1.3} style={[styles.speed, { color: colors.ink }]}>{`${rate}×`}</Text>
    </PressScale>
  );
}

export function PlayerBar({ playback, onPlay }: { playback: Playback; onPlay: () => void }) {
  const colors = useColors();
  const { bottom } = useSafeAreaInsets();
  const typing = useKeyboardShown();
  const playing = useMoment(playback, (moment) => moment.playing);
  if (typing) return null;
  return (
    <View style={[styles.bar, { paddingBottom: Math.max(bottom, 12), borderTopColor: colors.hairline }]}>
      <Scrubber playback={playback} />
      <View style={styles.buttons}>
        <Speed playback={playback} />
        <Jump
          icon="back10"
          label={t("back10")}
          onPress={() => {
            void playback.jump(-JUMP);
          }}
        />
        <PressScale
          accessibilityLabel={t(playing ? "pause" : "play")}
          onPress={() => {
            onPlay();
            void playback.toggle();
          }}
          style={[styles.play, { backgroundColor: colors.strong }]}
        >
          <Icon name={playing ? "pause" : "play"} color={colors.onStrong} size={24} />
        </PressScale>
        <Jump
          icon="forward10"
          label={t("forward10")}
          onPress={() => {
            void playback.jump(JUMP);
          }}
        />
        <View style={styles.side} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  bar: { paddingHorizontal: GUTTER, paddingTop: 4, borderTopWidth: StyleSheet.hairlineWidth },
  buttons: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  side: { width: 56, height: 44, justifyContent: "center" },
  speed: { fontSize: 17, fontWeight: "600", fontVariant: ["tabular-nums"] },
  jump: { width: 56, height: 56, alignItems: "center", justifyContent: "center" },
  play: { width: 56, height: 56, borderRadius: 28, alignItems: "center", justifyContent: "center" },
});
