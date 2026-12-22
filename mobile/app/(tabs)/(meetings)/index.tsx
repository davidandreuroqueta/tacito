import { Stack, useRouter } from "expo-router";
import { useMemo, useState } from "react";
import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import { Search } from "@/meetings/search";
import { pickAudio } from "@/recording/importAudio";
import { MeetingList } from "@/screens/MeetingList";
import { RecordButton } from "@/screens/RecordButton";
import { library } from "@/state/app";
import { useMeetings } from "@/state/hooks";
import { TOOLBAR } from "@/ui/toolbarIcons";
import { Words } from "@/ui/parts";
import { HAS_ACCESSORY } from "@/ui/platform";
import { GUTTER } from "@/ui/theme";

const search = new Search(library);

const RecordHeader = () => (
  <View style={styles.header}>
    <RecordButton />
  </View>
);

const NoMeetings = () => (
  <View style={styles.empty}>
    <Words as="heading">{t("noMeetings")}</Words>
    <Words as="detail">{t("noMeetingsDetail")}</Words>
  </View>
);

const NothingFound = () => (
  <View style={styles.empty}>
    <Words as="heading">{t("nothingFound")}</Words>
    <Words as="detail">{t("nothingFoundDetail")}</Words>
  </View>
);

export default function Meetings() {
  const [typed, setTyped] = useState("");
  const router = useRouter();
  const all = useMeetings();
  const add = async (): Promise<void> => {
    if (await pickAudio()) router.push("/import");
  };
  const matches = useMemo(
    () =>
      search.find(
        typed,
        all.filter((meeting) => meeting.state !== "recording"),
      ),
    [all, typed],
  );
  return (
    <>
      <Stack.SearchBar
        placeholder={t("searchMeetings")}
        hideWhenScrolling={false}
        onChangeText={({ nativeEvent }) => {
          setTyped(nativeEvent.text);
        }}
        onCancelButtonPress={() => {
          setTyped("");
        }}
      />
      <Stack.Toolbar placement="right">
        <Stack.Toolbar.Button
          icon={TOOLBAR.importAudio}
          accessibilityLabel={t("importAudio")}
          onPress={() => void add()}
        />
      </Stack.Toolbar>
      <MeetingList
        matches={matches}
        empty={typed.trim() ? NothingFound : NoMeetings}
        {...(!HAS_ACCESSORY && !typed && { header: RecordHeader })}
      />
    </>
  );
}

const styles = StyleSheet.create({
  header: { paddingHorizontal: GUTTER, paddingVertical: 8 },
  empty: { paddingHorizontal: GUTTER, paddingTop: 32, gap: 6 },
});
