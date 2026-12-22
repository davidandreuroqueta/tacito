import { StyleSheet, Text, View } from "react-native";
import { Icon, type IconName } from "@/ui/icon";
import { PressScale } from "@/ui/pressScale";
import { useColors, type Colors } from "@/ui/theme";

type RoundButtonProps = {
  icon: IconName;
  label: string;
  onPress: () => void;
  size?: number;
  back?: keyof Colors;
  ink?: keyof Colors;
  disabled?: boolean;
};

export function RoundButton({ icon, label, onPress, size = 56, ...look }: RoundButtonProps) {
  const colors = useColors();
  const { back = "chip", ink = "ink", disabled = false } = look;
  const circle = { width: size, height: size, borderRadius: size / 2, backgroundColor: colors[back] };
  return (
    <PressScale
      accessibilityLabel={label}
      accessibilityState={{ disabled }}
      disabled={disabled}
      onPress={onPress}
      style={[styles.button, { opacity: disabled ? 0.4 : 1 }]}
    >
      <View style={[styles.circle, circle]}>
        <Icon name={icon} color={colors[ink]} size={size * 0.42} />
      </View>
      <Text numberOfLines={1} maxFontSizeMultiplier={1.4} style={[styles.label, { color: colors.secondary }]}>
        {label}
      </Text>
    </PressScale>
  );
}

const styles = StyleSheet.create({
  button: { alignItems: "center", gap: 6, minWidth: 84 },
  circle: { alignItems: "center", justifyContent: "center" },
  label: { fontSize: 13, fontWeight: "500" },
});
