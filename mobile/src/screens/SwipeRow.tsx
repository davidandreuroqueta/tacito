import { useRef, useState, type ReactNode } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import ReanimatedSwipeable, { type SwipeableMethods } from "react-native-gesture-handler/ReanimatedSwipeable";
import { Icon, type IconName } from "@/ui/icon";
import { useColors, type Colors } from "@/ui/theme";

export type SwipeAction = { icon: IconName; label: string; tone: keyof Colors; onPress: () => void };

const WIDTH = 84;

export function SwipeRow({ actions, children }: { actions: SwipeAction[]; children: ReactNode }) {
  const colors = useColors();
  const row = useRef<SwipeableMethods>(null);
  const [open, setOpen] = useState(false);
  const buttons = () => (
    <View
      accessibilityElementsHidden={!open}
      importantForAccessibility={open ? "auto" : "no-hide-descendants"}
      style={[styles.actions, { width: WIDTH * actions.length }]}
    >
      {actions.map(({ icon, label, tone, onPress }) => (
        <Pressable
          key={label}
          accessibilityRole="button"
          accessibilityLabel={label}
          onPress={() => {
            row.current?.close();
            onPress();
          }}
          style={[styles.action, { backgroundColor: colors[tone] }]}
        >
          <Icon name={icon} color="#ffffff" size={20} />
          <Text numberOfLines={1} style={styles.label}>
            {label}
          </Text>
        </Pressable>
      ))}
    </View>
  );
  return (
    <ReanimatedSwipeable
      ref={row}
      friction={1.6}
      overshootFriction={8}
      rightThreshold={WIDTH / 2}
      renderRightActions={buttons}
      onSwipeableOpen={() => {
        setOpen(true);
      }}
      onSwipeableClose={() => {
        setOpen(false);
      }}
    >
      {children}
    </ReanimatedSwipeable>
  );
}

const styles = StyleSheet.create({
  actions: { flexDirection: "row" },
  action: { flex: 1, alignItems: "center", justifyContent: "center", gap: 4 },
  label: { color: "#ffffff", fontSize: 13, fontWeight: "600" },
});
