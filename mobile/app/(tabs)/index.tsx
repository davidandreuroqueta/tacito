import { SectionList, StyleSheet, View } from "react-native";
import { dayTitle, greeting, longDay, t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { MeetingRow } from "@/screens/MeetingRow";
import { RecordButton } from "@/screens/RecordButton";
import { useMeetings, useSettings } from "@/state/hooks";
import { Words } from "@/ui/parts";
import { useTabPageTop } from "@/ui/insets";
import { GUTTER, useColors } from "@/ui/theme";

type Day = { title: string; data: Meeting[] };

function byDay(meetings: Meeting[]): Day[] {
  const days: Day[] = [];
  for (const meeting of meetings) {
    const title = dayTitle(meeting.start);
    const last = days.at(-1);
    if (last?.title === title) last.data.push(meeting);
    else days.push({ title, data: [meeting] });
  }
  return days;
}

function Header() {
  const { name } = useSettings();
  const paddingTop = useTabPageTop();
  return (
    <View style={[styles.header, { paddingTop }]}>
      <View>
        <Words as="display">{greeting(name)}</Words>
        <Words as="detail">{longDay(new Date())}</Words>
      </View>
      <RecordButton />
    </View>
  );
}

function Empty() {
  return (
    <View style={styles.empty}>
      <Words as="heading">{t("noMeetings")}</Words>
      <Words as="detail">{t("noMeetingsDetail")}</Words>
    </View>
  );
}

export default function Meetings() {
  const colors = useColors();
  const meetings = useMeetings().filter((meeting) => meeting.state !== "recording");
  return (
    <SectionList
      contentInsetAdjustmentBehavior="automatic"
      style={{ backgroundColor: colors.background }}
      contentContainerStyle={styles.list}
      sections={byDay(meetings)}
      keyExtractor={(meeting) => meeting.folder}
      stickySectionHeadersEnabled={false}
      ListHeaderComponent={Header}
      ListEmptyComponent={Empty}
      renderSectionHeader={({ section }) => (
        <Words as="section" style={styles.day}>
          {section.title}
        </Words>
      )}
      renderItem={({ item }) => <MeetingRow meeting={item} />}
    />
  );
}

const styles = StyleSheet.create({
  list: { paddingBottom: 32 },
  header: { paddingHorizontal: GUTTER, paddingBottom: 8, gap: 20 },
  day: { paddingHorizontal: GUTTER, paddingTop: 20, paddingBottom: 4 },
  empty: { paddingHorizontal: GUTTER, paddingTop: 32, gap: 6 },
});
