import { useRouter } from "expo-router";
import { useState } from "react";
import { Alert, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { sendToComputer } from "@/sharing/share";
import { Button } from "@/ui/parts";
import { GUTTER, useColors } from "@/ui/theme";
import { useKeyboardShown } from "@/ui/useKeyboardShown";

export function SendBar({ meeting }: { meeting: Meeting }) {
  const router = useRouter();
  const colors = useColors();
  const { bottom } = useSafeAreaInsets();
  const typing = useKeyboardShown();
  const [preparing, setPreparing] = useState(false);

  const computer = async (): Promise<void> => {
    setPreparing(true);
    try {
      await sendToComputer(meeting);
    } catch (error) {
      Alert.alert(t("sendFailed"), error instanceof Error ? error.message : String(error));
    } finally {
      setPreparing(false);
    }
  };

  if (typing) return null;
  return (
    <View style={[styles.bar, { paddingBottom: Math.max(bottom, 16), borderTopColor: colors.hairline }]}>
      <Button
        grow
        kind="strong"
        icon="computer"
        label={t(meeting.hasText ? "toComputer" : "toComputerOnly")}
        disabled={!meeting.hasAudio && !meeting.hasText}
        busy={preparing}
        onPress={() => void computer()}
      />
      {meeting.hasText && (
        <Button
          grow
          icon="cloud"
          label={t("sharePoint")}
          onPress={() => {
            router.push({ pathname: "/send/[folder]", params: { folder: meeting.folder } });
          }}
        />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  bar: {
    flexDirection: "row",
    gap: 10,
    paddingHorizontal: GUTTER,
    paddingTop: 12,
    borderTopWidth: StyleSheet.hairlineWidth,
  },
});
