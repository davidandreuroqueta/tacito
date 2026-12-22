import { useState, type ReactNode } from "react";
import { Pressable, type PressableProps, type StyleProp, type ViewStyle } from "react-native";
import Animated, { cubicBezier } from "react-native-reanimated";

const EASE_OUT = cubicBezier(0.23, 1, 0.32, 1);

type PressScaleProps = Omit<PressableProps, "style" | "children"> & {
  style?: StyleProp<ViewStyle>;
  children: ReactNode;
};

export function PressScale({ style, children, ...rest }: PressScaleProps) {
  const [held, setHeld] = useState(false);
  return (
    <Pressable
      accessibilityRole="button"
      pressRetentionOffset={16}
      {...rest}
      onPressIn={() => {
        setHeld(true);
      }}
      onPressOut={() => {
        setHeld(false);
      }}
    >
      <Animated.View
        style={[
          style,
          {
            transform: [{ scale: held ? 0.95 : 1 }],
            transitionProperty: "transform",
            transitionDuration: 130,
            transitionTimingFunction: EASE_OUT,
          },
        ]}
      >
        {children}
      </Animated.View>
    </Pressable>
  );
}
