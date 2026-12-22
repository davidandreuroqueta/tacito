import { StyleSheet } from "react-native";
import Animated, { cubicBezier, useReducedMotion } from "react-native-reanimated";
import { useColors } from "@/ui/theme";

export function LiveDot({ live }: { live: boolean }) {
  const colors = useColors();
  const still = useReducedMotion();
  return (
    <Animated.View
      style={[
        styles.dot,
        { backgroundColor: live ? colors.pink : colors.secondary },
        live &&
          !still && {
            animationName: { from: { opacity: 1 }, to: { opacity: 0.3 } },
            animationDuration: 900,
            animationIterationCount: "infinite",
            animationDirection: "alternate",
            animationTimingFunction: cubicBezier(0.77, 0, 0.175, 1),
          },
      ]}
    />
  );
}

const styles = StyleSheet.create({ dot: { width: 10, height: 10, borderRadius: 5 } });
