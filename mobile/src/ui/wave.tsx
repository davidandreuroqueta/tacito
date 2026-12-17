import { StyleSheet, View } from "react-native";
import { LEVELS } from "@/recording/session";
import { useSession } from "@/state/hooks";
import { useColors } from "@/ui/theme";

const HEIGHT = 64;
const SHORTEST = 4;
const PLACES = Array.from({ length: LEVELS }, (_, place) => place);

export function Wave() {
  const colors = useColors();
  const levels = useSession((state) => state.levels);
  const missing = LEVELS - levels.length;
  return (
    <View accessible={false} style={styles.wave}>
      {PLACES.map((place) => {
        const level = levels[place - missing];
        const height = Math.max(SHORTEST, (level ?? 0) * HEIGHT);
        const backgroundColor = level === undefined ? colors.muted : colors.pink;
        return <View key={place} style={[styles.bar, { height, backgroundColor }]} />;
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  wave: { height: HEIGHT, flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  bar: { width: 3, borderRadius: 2 },
});
