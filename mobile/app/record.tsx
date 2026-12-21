import * as Haptics from "expo-haptics";
import { useRouter } from "expo-router";
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useState } from "react";
import { t, type TextKey } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { NotesEditor } from "@/screens/NotesEditor";
import type { Phase } from "@/recording/session";
import { library, session } from "@/state/app";
import { useMeeting, useSession } from "@/state/hooks";
import { Button, Chip, IconButton, layout, Notice, Words } from "@/ui/parts";
import { GUTTER, useColors } from "@/ui/theme";
import { useKeyboardShown } from "@/ui/useKeyboardShown";
import { Wave } from "@/ui/wave";

const STATE_TEXT: Partial<Record<Phase, TextKey>> = {
  recording: "recordingNow",
  paused: "paused",
  interrupted: "paused",
  closing: "saving",
};

function Time() {
  const colors = useColors();
  const phase = useSession((state) => state.phase);
  const seconds = useSession((state) => Math.floor(state.seconds));
  const live = phase === "recording";
  const ink = live ? colors.pinkText : colors.secondary;
  const state = STATE_TEXT[phase];
  return (
    <View style={[styles.time, { backgroundColor: live ? colors.pinkSoft : colors.chip }]}>
      <View style={[styles.dot, { backgroundColor: live ? colors.pink : colors.secondary }]} />
      <Text style={[styles.timeText, { color: ink }]}>{`${state ? t(state) : ""} ${clock(seconds)}`}</Text>
    </View>
  );
}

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

function Controls() {
  const router = useRouter();
  const colors = useColors();
  const { bottom } = useSafeAreaInsets();
  const typing = useKeyboardShown();
  const phase = useSession((state) => state.phase);
  const paused = phase === "paused";

  const finish = async (): Promise<void> => {
    void Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
    const folder = await session.finish(t("interruptedWarning"));
    router.replace({ pathname: "/meeting/[folder]", params: { folder } });
  };

  return (
    <View
      style={[
        styles.controls,
        { paddingBottom: typing ? 12 : Math.max(bottom, 16), borderTopColor: colors.hairline },
      ]}
    >
      {!typing && <Wave />}
      <View style={layout.across}>
        <Button
          grow
          icon={paused ? "record" : "pause"}
          label={t(paused ? "resume" : "pause")}
          disabled={phase === "closing" || phase === "interrupted"}
          onPress={() => {
            if (paused) session.resume();
            else session.pause();
          }}
        />
        <Button
          grow
          kind="strong"
          icon="stop"
          label={t("finish")}
          busy={phase === "closing"}
          onPress={() => void finish()}
        />
      </View>
    </View>
  );
}

function Title({ folder }: { folder: string }) {
  const colors = useColors();
  const [title, setTitle] = useState(() => library.meeting(folder)?.title ?? "");
  return (
    <TextInput
      accessibilityLabel={t("title")}
      value={title}
      multiline
      scrollEnabled={false}
      submitBehavior="blurAndSubmit"
      selectTextOnFocus
      selectionColor={colors.pink}
      onChangeText={(text) => {
        setTitle(text);
        library.rename(folder, text);
      }}
      style={[styles.title, { color: colors.ink }]}
    />
  );
}

export default function Record() {
  const colors = useColors();
  const router = useRouter();
  const { top } = useSafeAreaInsets();
  const [folder] = useState(() => session.current().folder);
  const meeting = useMeeting(folder);
  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === "ios" ? "padding" : "height"}
      style={[layout.fill, { backgroundColor: colors.background, paddingTop: top }]}
    >
      <View style={styles.bar}>
        <IconButton
          name="back"
          label={t("back")}
          onPress={() => {
            router.back();
          }}
        />
        <Time />
        <View style={styles.balance} />
      </View>
      <ScrollView
        style={layout.fill}
        contentContainerStyle={styles.content}
        keyboardDismissMode="interactive"
        keyboardShouldPersistTaps="handled"
      >
        <Trouble />
        <Title folder={folder} />
        <View style={layout.chips}>
          <Chip
            next
            icon="folder"
            label={meeting?.project || t("noProject")}
            onPress={() => {
              router.push({ pathname: "/meeting/project", params: { folder } });
            }}
          />
        </View>
        <Words as="detail">{t("tellPeople")}</Words>
        <NotesEditor folder={folder} now={() => Math.floor(session.current().seconds)} />
      </ScrollView>
      <Controls />
    </KeyboardAvoidingView>
  );
}

const styles = StyleSheet.create({
  bar: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", paddingHorizontal: 8 },
  balance: { width: 44 },
  time: {
    flexDirection: "row",
    alignItems: "center",
    gap: 8,
    height: 36,
    paddingHorizontal: 14,
    borderRadius: 18,
  },
  dot: { width: 8, height: 8, borderRadius: 4 },
  timeText: { fontSize: 16, fontWeight: "600", fontVariant: ["tabular-nums"] },
  content: { paddingHorizontal: GUTTER, paddingTop: 12, paddingBottom: 24, gap: 12 },
  title: { fontSize: 28, lineHeight: 34, fontWeight: "700", letterSpacing: -0.4, padding: 0 },
  controls: {
    paddingHorizontal: GUTTER,
    paddingTop: 12,
    gap: 12,
    borderTopWidth: StyleSheet.hairlineWidth,
  },
});
