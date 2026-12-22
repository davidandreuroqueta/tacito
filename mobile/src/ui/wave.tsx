import { useEffect } from "react";
import { StyleSheet, View } from "react-native";
import Animated, {
  Easing,
  useAnimatedStyle,
  useReducedMotion,
  useSharedValue,
  withTiming,
  type SharedValue,
} from "react-native-reanimated";
import { LEVELS, TICK_MS } from "@/recording/session";
import { session } from "@/state/app";
import { useColors } from "@/ui/theme";

const HEIGHT = 88;
const SHORTEST = 4;
const THICKNESS = 3;
const STEP = 7;
const PLACES = Array.from({ length: LEVELS }, (_, place) => place);

function Bar({ place, levels }: { place: number; levels: SharedValue<number[]> }) {
  const colors = useColors();
  const style = useAnimatedStyle(() => {
    const level = levels.get()[place - LEVELS + levels.get().length];
    const height = Math.max(SHORTEST, (level ?? 0) * HEIGHT);
    return {
      height,
      top: (HEIGHT - height) / 2,
      backgroundColor: level === undefined ? colors.muted : colors.pink,
    };
  });
  return <Animated.View style={[styles.bar, { right: (LEVELS - 1 - place) * STEP }, style]} />;
}

export function Wave() {
  const still = useReducedMotion();
  const levels = useSharedValue<number[]>(session.current().levels);
  const shift = useSharedValue(0);
  useEffect(
    () =>
      session.subscribe(() => {
        const next = session.current().levels;
        const moved = next.length > 0 && !still;
        levels.set(next);
        shift.set(moved ? STEP : 0);
        if (moved) shift.set(withTiming(0, { duration: TICK_MS, easing: Easing.linear }));
      }),
    [levels, shift, still],
  );
  const sliding = useAnimatedStyle(() => ({ transform: [{ translateX: shift.get() }] }));
  return (
    <View accessible={false} style={styles.wave}>
      <Animated.View style={[styles.bars, sliding]}>
        {PLACES.map((place) => (
          <Bar key={place} place={place} levels={levels} />
        ))}
      </Animated.View>
    </View>
  );
}

const styles = StyleSheet.create({
  wave: { height: HEIGHT, overflow: "hidden", alignItems: "center" },
  bars: { height: HEIGHT, width: LEVELS * STEP },
  bar: { position: "absolute", width: THICKNESS, borderRadius: THICKNESS / 2 },
});
