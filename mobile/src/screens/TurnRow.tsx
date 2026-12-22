import { memo } from "react";
import { Pressable, StyleSheet, Text } from "react-native";
import Animated, { cubicBezier } from "react-native-reanimated";
import { clock } from "@/meetings/names";
import type { Turn } from "@/meetings/transcript";
import { IS_IOS } from "@/ui/platform";
import { Words } from "@/ui/parts";
import { GUTTER, useColors } from "@/ui/theme";

const EASE_OUT = cubicBezier(0.23, 1, 0.32, 1);

type TurnRowProps = { turn: Turn; now: boolean; onPlay: ((turn: Turn) => void) | undefined };

export const TurnRow = memo(function TurnRow({ turn, now, onPlay }: TurnRowProps) {
  const colors = useColors();
  return (
    <Pressable
      accessibilityRole={onPlay ? "button" : "text"}
      accessibilityState={{ selected: now }}
      disabled={!onPlay}
      onPress={() => onPlay?.(turn)}
    >
      <Animated.View
        style={[
          styles.turn,
          {
            backgroundColor: now ? colors.pinkSoft : colors.background,
            transitionProperty: "backgroundColor",
            transitionDuration: 200,
            transitionTimingFunction: EASE_OUT,
          },
        ]}
      >
        <Text style={[styles.time, { color: now ? colors.pinkText : colors.secondary }]}>
          {clock(turn.start)}
        </Text>
        <Words selectable={IS_IOS}>{turn.text}</Words>
      </Animated.View>
    </Pressable>
  );
});

const styles = StyleSheet.create({
  turn: {
    paddingVertical: 10,
    paddingHorizontal: 12,
    marginHorizontal: GUTTER - 12,
    borderRadius: 14,
    gap: 2,
  },
  time: { fontSize: 13, lineHeight: 18, fontWeight: "600", fontVariant: ["tabular-nums"] },
});
