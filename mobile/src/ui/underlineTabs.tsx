import { Pressable, StyleSheet, View } from "react-native";
import { Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

type UnderlineTabsProps<Key extends string> = {
  tabs: { key: Key; label: string }[];
  selected: Key;
  onSelect: (key: Key) => void;
};

export function UnderlineTabs<Key extends string>({ tabs, selected, onSelect }: UnderlineTabsProps<Key>) {
  const colors = useColors();
  return (
    <View accessibilityRole="tablist" style={[styles.tabs, { borderBottomColor: colors.hairline }]}>
      {tabs.map(({ key, label }) => {
        const active = key === selected;
        return (
          <Pressable
            key={key}
            accessibilityRole="tab"
            accessibilityState={{ selected: active }}
            onPress={() => {
              onSelect(key);
            }}
            style={[styles.tab, { borderBottomColor: active ? colors.ink : "transparent" }]}
          >
            <Words as="strong" tone={active ? "ink" : "secondary"}>
              {label}
            </Words>
          </Pressable>
        );
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  tabs: { flexDirection: "row", gap: 24, borderBottomWidth: 1 },
  tab: { minHeight: 44, justifyContent: "center", borderBottomWidth: 2, marginBottom: -1 },
});
