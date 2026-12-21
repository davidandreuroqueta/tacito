import { Stack, useLocalSearchParams, useRouter } from "expo-router";
import { useState } from "react";
import { Alert, KeyboardAvoidingView, Platform, ScrollView, StyleSheet, TextInput, View } from "react-native";
import { dateAndTime, duration, t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { retryMeeting } from "@/recording/retry";
import { NotesEditor } from "@/screens/NotesEditor";
import { PlayerBar } from "@/screens/PlayerBar";
import { SendBar } from "@/screens/SendBar";
import { TranscriptTab } from "@/screens/TranscriptTab";
import { usePlayer } from "@/screens/usePlayer";
import { library } from "@/state/app";
import { useMeeting } from "@/state/hooks";
import { Chip, IconButton, layout, Notice, Words } from "@/ui/parts";
import { GUTTER, useColors } from "@/ui/theme";
import { UnderlineTabs } from "@/ui/underlineTabs";

type Tab = "transcript" | "notes";

function Heading({ meeting }: { meeting: Meeting }) {
  const colors = useColors();
  const router = useRouter();
  const [title, setTitle] = useState(meeting.title);
  const sent = meeting.sharePoint?.state === "sent" && meeting.sharePoint.detail;
  return (
    <View style={styles.heading}>
      <TextInput
        accessibilityLabel={t("title")}
        value={title}
        multiline
        scrollEnabled={false}
        submitBehavior="blurAndSubmit"
        selectionColor={colors.pink}
        onChangeText={setTitle}
        onEndEditing={() => {
          library.rename(meeting.folder, title);
        }}
        style={[styles.title, { color: colors.ink }]}
      />
      <View style={layout.chips}>
        <Chip icon="calendar" label={dateAndTime(meeting.start)} />
        <Chip icon="clock" label={duration(meeting.seconds)} />
        <Chip
          next
          icon="folder"
          label={meeting.project || t("noProject")}
          onPress={() => {
            router.push({ pathname: "/meeting/project", params: { folder: meeting.folder } });
          }}
        />
      </View>
      {sent && (
        <Words as="detail" tone="green">
          {t("sentAs", { path: sent })}
        </Words>
      )}
    </View>
  );
}

function Detail({ meeting }: { meeting: Meeting }) {
  const [tab, setTab] = useState<Tab>("transcript");
  const player = usePlayer(meeting.folder, meeting.hasAudio);
  return (
    <>
      <Heading meeting={meeting} />
      {meeting.warnings.map((warning) => (
        <Notice key={warning} icon="warning" title={warning} />
      ))}
      {player && <PlayerBar player={player} />}
      <UnderlineTabs
        selected={tab}
        onSelect={setTab}
        tabs={[
          { key: "transcript", label: t("transcript") },
          { key: "notes", label: t("myNotes") },
        ]}
      />
      {tab === "notes" ? (
        <NotesEditor folder={meeting.folder} now={() => Math.floor(player?.seconds ?? 0)} />
      ) : (
        <TranscriptTab meeting={meeting} player={player} onRetry={() => void retryMeeting(meeting.folder)} />
      )}
    </>
  );
}

export default function MeetingScreen() {
  const { folder } = useLocalSearchParams<{ folder: string }>();
  const router = useRouter();
  const colors = useColors();
  const meeting = useMeeting(folder);

  const remove = (): void => {
    Alert.alert(t("deleteMeetingSure"), t("deleteMeetingDetail"), [
      { text: t("cancel"), style: "cancel" },
      {
        text: t("delete"),
        style: "destructive",
        onPress: () => {
          router.back();
          library.remove(folder);
        },
      },
    ]);
  };

  return (
    <KeyboardAvoidingView
      behavior={Platform.OS === "ios" ? "padding" : "height"}
      style={[layout.fill, { backgroundColor: colors.background }]}
    >
      <Stack.Screen
        options={{
          headerRight: () => <IconButton name="trash" label={t("deleteMeeting")} onPress={remove} />,
        }}
      />
      <ScrollView
        contentContainerStyle={styles.content}
        contentInsetAdjustmentBehavior="automatic"
        keyboardDismissMode="interactive"
        keyboardShouldPersistTaps="handled"
      >
        {meeting && <Detail meeting={meeting} />}
      </ScrollView>
      {meeting && <SendBar meeting={meeting} />}
    </KeyboardAvoidingView>
  );
}

const styles = StyleSheet.create({
  content: { paddingHorizontal: GUTTER, paddingTop: 4, paddingBottom: 32, gap: 20 },
  heading: { gap: 12 },
  title: { fontSize: 28, lineHeight: 34, fontWeight: "700", letterSpacing: -0.4, padding: 0 },
});
