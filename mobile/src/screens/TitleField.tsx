import { useState } from "react";
import { StyleSheet, TextInput } from "react-native";
import { t } from "@/i18n/texts";
import { library } from "@/state/app";
import { useMeeting } from "@/state/hooks";
import { useColors } from "@/ui/theme";

export function TitleField({ folder, fresh = false }: { folder: string; fresh?: boolean }) {
  const colors = useColors();
  const saved = useMeeting(folder)?.title ?? "";
  const [typed, setTyped] = useState<string>();
  return (
    <TextInput
      accessibilityLabel={t("title")}
      value={typed ?? saved}
      multiline
      scrollEnabled={false}
      submitBehavior="blurAndSubmit"
      selectTextOnFocus={fresh}
      selectionColor={colors.pink}
      onChangeText={setTyped}
      onEndEditing={() => {
        if (typed !== undefined) library.rename(folder, typed);
        setTyped(undefined);
      }}
      style={[styles.title, { color: colors.ink }]}
    />
  );
}

const styles = StyleSheet.create({
  title: { fontSize: 28, lineHeight: 34, fontWeight: "700", letterSpacing: -0.4, padding: 0 },
});
