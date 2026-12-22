import { useRouter } from "expo-router";
import { ScrollView, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { megabytes, t, type TextKey } from "@/i18n/texts";
import { settings } from "@/state/app";
import { useModel } from "@/state/hooks";
import { downloadModel } from "@/transcription/download";
import { MODEL } from "@/transcription/model";
import { Icon, type IconName } from "@/ui/icon";
import { Button, Words } from "@/ui/parts";
import { GUTTER, useColors } from "@/ui/theme";
import { useSides } from "@/ui/useSides";

const PROMISES: { icon: IconName; title: TextKey; detail: TextKey }[] = [
  { icon: "record", title: "promiseRecord", detail: "promiseRecordDetail" },
  { icon: "text", title: "promiseText", detail: "promiseTextDetail" },
  { icon: "lock", title: "promisePrivate", detail: "promisePrivateDetail" },
  { icon: "people", title: "promisePeople", detail: "promisePeopleDetail" },
];

export default function Welcome() {
  const router = useRouter();
  const colors = useColors();
  const { bottom } = useSafeAreaInsets();
  const sides = useSides();
  const missing = useModel().kind === "missing";
  const leave = (): void => {
    settings.change({ welcomed: true });
    router.back();
  };
  return (
    <View
      style={[
        styles.sheet,
        sides,
        { backgroundColor: colors.background, paddingBottom: Math.max(bottom, 16) },
      ]}
    >
      <ScrollView contentContainerStyle={styles.content}>
        <Words as="display" accessibilityRole="header">
          {t("welcome")}
        </Words>
        {PROMISES.map(({ icon, title, detail }) => (
          <View key={title} style={styles.promise}>
            <Icon name={icon} color={colors.pink} size={28} />
            <View style={styles.text}>
              <Words as="strong">{t(title)}</Words>
              <Words as="detail">{t(detail)}</Words>
            </View>
          </View>
        ))}
      </ScrollView>
      <View style={styles.actions}>
        {missing && (
          <Button
            kind="strong"
            label={t("welcomeDownload", { size: megabytes(MODEL.bytes) })}
            onPress={() => {
              void downloadModel();
              leave();
            }}
          />
        )}
        <Button
          kind={missing ? "outline" : "strong"}
          label={t(missing ? "later" : "start")}
          onPress={leave}
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  sheet: { flex: 1 },
  content: { paddingHorizontal: GUTTER + 8, paddingTop: 48, paddingBottom: 24, gap: 26 },
  promise: { flexDirection: "row", gap: 18 },
  text: { flex: 1, gap: 2 },
  actions: { paddingHorizontal: GUTTER, gap: 10 },
});
