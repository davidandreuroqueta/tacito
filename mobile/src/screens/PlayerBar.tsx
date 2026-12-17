import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import type { Player } from "@/screens/usePlayer";
import { IconButton, layout, Progress, Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

export function PlayerBar({ player }: { player: Player }) {
  const colors = useColors();
  return (
    <View style={[styles.bar, { backgroundColor: colors.chip }]}>
      <IconButton
        name={player.playing ? "pause" : "play"}
        label={t(player.playing ? "pause" : "play")}
        onPress={player.toggle}
      />
      <View style={layout.fill}>
        <Progress share={player.total > 0 ? player.seconds / player.total : 0} />
      </View>
      <Words as="detail" style={styles.time}>
        {`${clock(player.seconds)} / ${clock(player.total)}`}
      </Words>
    </View>
  );
}

const styles = StyleSheet.create({
  bar: {
    flexDirection: "row",
    alignItems: "center",
    gap: 8,
    paddingRight: 16,
    minHeight: 52,
    borderRadius: 26,
  },
  time: { fontVariant: ["tabular-nums"] },
});
