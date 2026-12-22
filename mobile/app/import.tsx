import { useRouter } from "expo-router";
import { useEffect, useRef } from "react";
import { ActivityIndicator, StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import { addAudio } from "@/recording/importAudio";
import { takeIncoming } from "@/recording/incoming";
import { Words } from "@/ui/parts";
import { tellFailure } from "@/ui/tellFailure";
import { useColors } from "@/ui/theme";

export default function Import() {
  const colors = useColors();
  const router = useRouter();
  const started = useRef(false);

  useEffect(() => {
    if (started.current) return;
    started.current = true;
    const bringIn = async (): Promise<void> => {
      const audio = takeIncoming();
      if (!audio) {
        router.dismissTo("/");
        return;
      }
      try {
        const folder = await addAudio(audio);
        router.replace({ pathname: "/meeting/[folder]", params: { folder } });
      } catch (error) {
        tellFailure("importFailed", "importFailedDetail", error);
        router.dismissTo("/");
      }
    };
    void bringIn();
  }, [router]);

  return (
    <View style={[styles.page, { backgroundColor: colors.background }]}>
      <ActivityIndicator color={colors.pink} />
      <Words as="detail">{t("importing")}</Words>
    </View>
  );
}

const styles = StyleSheet.create({
  page: { flex: 1, alignItems: "center", justifyContent: "center", gap: 14 },
});
