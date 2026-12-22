import { Redirect, useRouter } from "expo-router";
import { useEffect, useState } from "react";
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { t } from "@/i18n/texts";
import { NotesEditor } from "@/screens/NotesEditor";
import { RecordControls } from "@/screens/RecordControls";
import { TitleField } from "@/screens/TitleField";
import { RecordHero, RecordState } from "@/screens/RecordHero";
import { useNotes } from "@/screens/useNotes";
import { session } from "@/state/app";
import { useMeeting, useSession } from "@/state/hooks";
import { Button, Chip, IconButton, layout, Notice, Words } from "@/ui/parts";
import { GUTTER, READING, useColors } from "@/ui/theme";
import { useKeyboardShown } from "@/ui/useKeyboardShown";
import { useSides } from "@/ui/useSides";

function Trouble() {
  const phase = useSession((state) => state.phase);
  const silent = useSession((state) => state.silent);
  if (phase === "interrupted") {
    return (
      <Notice icon="call" title={t("interrupted")} detail={t("interruptedDetail")}>
        <Button
          kind="strong"
          label={t("keepRecording")}
          onPress={() => {
            session.resume();
          }}
        />
      </Notice>
    );
  }
  if (phase === "recording" && silent) {
    return <Notice icon="silent" title={t("silent")} detail={t("silentDetail")} />;
  }
  return null;
}

function Recording({ folder }: { folder: string }) {
  const colors = useColors();
  const router = useRouter();
  const typing = useKeyboardShown();
  const { top } = useSafeAreaInsets();
  const sides = useSides();
  const project = useMeeting(folder)?.project;
  const over = useSession((state) => state.phase === "idle");
  useEffect(() => {
    if (over) router.replace({ pathname: "/meeting/[folder]", params: { folder } });
  }, [folder, over, router]);
  const notes = useNotes(folder, () => Math.floor(session.current().seconds));
  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === "ios" ? "padding" : "height"}
      style={[layout.fill, sides, { backgroundColor: colors.background, paddingTop: top }]}
    >
      <View style={styles.bar}>
        <IconButton
          name="hide"
          label={t("hideRecording")}
          onPress={() => {
            router.back();
          }}
        />
        {typing && <RecordState compact />}
        <Chip
          next
          icon="folder"
          label={project || t("noProject")}
          onPress={() => {
            router.push({ pathname: "/meeting/project", params: { folder } });
          }}
        />
      </View>
      {!typing && <RecordHero />}
      <ScrollView
        style={layout.fill}
        contentContainerStyle={styles.content}
        keyboardDismissMode="interactive"
        keyboardShouldPersistTaps="handled"
      >
        <Trouble />
        <TitleField folder={folder} fresh />
        <Words as="detail">{t("tellPeople")}</Words>
        <NotesEditor notes={notes} />
      </ScrollView>
      <RecordControls onMark={notes.mark} typing={typing} />
    </KeyboardAvoidingView>
  );
}

export default function Record() {
  const [folder] = useState(() => session.current().folder);
  return folder ? <Recording folder={folder} /> : <Redirect href="/" />;
}

const styles = StyleSheet.create({
  bar: {
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "space-between",
    gap: 8,
    paddingLeft: 8,
    paddingRight: GUTTER,
    minHeight: 48,
  },
  content: { ...READING, paddingHorizontal: GUTTER, paddingTop: 12, paddingBottom: 24, gap: 12 },
});
