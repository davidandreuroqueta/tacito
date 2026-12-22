import { ScrollView, type ScrollViewProps, StyleSheet } from "react-native";
import { GUTTER, READING, useColors } from "@/ui/theme";
import { useSides } from "@/ui/useSides";

export function Page(props: ScrollViewProps) {
  const colors = useColors();
  const { paddingLeft, paddingRight } = useSides();
  return (
    <ScrollView
      contentInsetAdjustmentBehavior="automatic"
      keyboardDismissMode="interactive"
      keyboardShouldPersistTaps="handled"
      style={{ backgroundColor: colors.background }}
      contentContainerStyle={[
        styles.content,
        { paddingLeft: GUTTER + paddingLeft, paddingRight: GUTTER + paddingRight },
      ]}
      {...props}
    />
  );
}

const styles = StyleSheet.create({
  content: { ...READING, paddingTop: 14, paddingBottom: 32, gap: 24 },
});
