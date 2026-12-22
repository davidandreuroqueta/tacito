import * as Haptics from "expo-haptics";
import { useEffect, useState } from "react";
import { StyleSheet, TextInput, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, {
  Easing,
  useAnimatedProps,
  useAnimatedStyle,
  useSharedValue,
  withTiming,
  type SharedValue,
} from "react-native-reanimated";
import { scheduleOnRN, scheduleOnUI } from "react-native-worklets";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { JUMP, type Playback } from "@/playback/playback";
import { useMoment } from "@/screens/usePlayback";
import { useColors } from "@/ui/theme";

const TRACK = 6;
const TOUCH = 36;
const GROWN = 1.8;
const UPDATE_MS = 250;
const HOLD_MS = 150;

const LiveText = Animated.createAnimatedComponent(TextInput);

type TimeProps = { seconds: SharedValue<number>; total?: number };

function Time({ seconds, total }: TimeProps) {
  const colors = useColors();
  const animatedProps = useAnimatedProps(() => {
    const text = total === undefined ? clock(seconds.get()) : `-${clock(total - seconds.get())}`;
    return { text, defaultValue: text };
  });
  return (
    <LiveText
      editable={false}
      pointerEvents="none"
      maxFontSizeMultiplier={1.3}
      style={[styles.time, { color: colors.secondary, textAlign: total === undefined ? "left" : "right" }]}
      animatedProps={animatedProps}
    />
  );
}

export function Scrubber({ playback }: { playback: Playback }) {
  const colors = useColors();
  const total = useMoment(playback, (moment) => moment.total);
  const spoken = useMoment(playback, (moment) => Math.floor(moment.seconds));
  const [width, setWidth] = useState(0);
  const seconds = useSharedValue(playback.current().seconds);
  const held = useSharedValue(false);
  const grown = useSharedValue(1);

  useEffect(() => {
    const follow = (next: number): void => {
      "worklet";
      if (!held.get()) seconds.set(withTiming(next, { duration: UPDATE_MS, easing: Easing.linear }));
    };
    return playback.subscribe(() => {
      scheduleOnUI(follow, playback.current().seconds);
    });
  }, [held, playback, seconds]);

  const land = (at: number): void => {
    void Haptics.selectionAsync();
    void playback.seek(at).then(() => {
      held.set(false);
    });
  };

  const moveTo = (x: number): void => {
    "worklet";
    seconds.set(Math.min(1, Math.max(0, x / Math.max(1, width))) * total);
  };

  const drag = Gesture.Pan()
    .minDistance(0)
    .onBegin((event) => {
      held.set(true);
      grown.set(withTiming(GROWN, { duration: HOLD_MS }));
      moveTo(event.x);
    })
    .onUpdate((event) => {
      moveTo(event.x);
    })
    .onFinalize(() => {
      grown.set(withTiming(1, { duration: HOLD_MS }));
      scheduleOnRN(land, seconds.get());
    });

  const track = useAnimatedStyle(() => ({ transform: [{ scaleY: grown.get() }] }));
  const fill = useAnimatedStyle(() => ({ width: total > 0 ? (seconds.get() / total) * width : 0 }));

  return (
    <View>
      <GestureDetector gesture={drag}>
        <View
          accessible
          accessibilityRole="adjustable"
          accessibilityLabel={t("position")}
          accessibilityValue={{ text: `${clock(spoken)} / ${clock(total)}` }}
          accessibilityActions={[{ name: "increment" }, { name: "decrement" }]}
          onAccessibilityAction={({ nativeEvent }) => {
            void playback.jump(nativeEvent.actionName === "increment" ? JUMP : -JUMP);
          }}
          onLayout={({ nativeEvent }) => {
            setWidth(nativeEvent.layout.width);
          }}
          style={styles.touch}
        >
          <Animated.View style={[styles.track, { backgroundColor: colors.muted }, track]}>
            <Animated.View style={[styles.fill, { backgroundColor: colors.pink }, fill]} />
          </Animated.View>
        </View>
      </GestureDetector>
      <View style={styles.times} accessibilityElementsHidden importantForAccessibility="no-hide-descendants">
        <Time seconds={seconds} />
        <Time seconds={seconds} total={total} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  touch: { height: TOUCH, justifyContent: "center" },
  track: { height: TRACK, borderRadius: TRACK / 2, overflow: "hidden" },
  fill: { position: "absolute", left: 0, top: 0, bottom: 0 },
  times: { flexDirection: "row", justifyContent: "space-between", marginTop: -6 },
  time: { fontSize: 13, minWidth: 72, padding: 0, fontVariant: ["tabular-nums"] },
});
