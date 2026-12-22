import type { ComponentType } from "react";
import { SectionList, StyleSheet } from "react-native";
import { dayTitle } from "@/i18n/texts";
import type { Match } from "@/meetings/search";
import { MeetingRow } from "@/screens/MeetingRow";
import { Words } from "@/ui/parts";
import { GUTTER, READING, useColors } from "@/ui/theme";
import { useSides } from "@/ui/useSides";

type Day = { title: string; data: Match[] };

function byDay(matches: Match[]): Day[] {
  const days: Day[] = [];
  for (const match of matches) {
    const title = dayTitle(match.meeting.start);
    const last = days.at(-1);
    if (last?.title === title) last.data.push(match);
    else days.push({ title, data: [match] });
  }
  return days;
}

type MeetingListProps = { matches: Match[]; header?: ComponentType; empty: ComponentType };

export function MeetingList({ matches, header, empty }: MeetingListProps) {
  const colors = useColors();
  const sides = useSides();
  return (
    <SectionList
      contentInsetAdjustmentBehavior="automatic"
      keyboardDismissMode="on-drag"
      keyboardShouldPersistTaps="handled"
      style={{ backgroundColor: colors.background }}
      contentContainerStyle={[styles.list, sides]}
      sections={byDay(matches)}
      keyExtractor={({ meeting }) => meeting.folder}
      stickySectionHeadersEnabled={false}
      ListHeaderComponent={header}
      ListEmptyComponent={empty}
      renderSectionHeader={({ section }) => (
        <Words as="section" style={styles.day} accessibilityRole="header">
          {section.title}
        </Words>
      )}
      renderItem={({ item }) => <MeetingRow match={item} />}
    />
  );
}

const styles = StyleSheet.create({
  list: { ...READING, paddingBottom: 32 },
  day: { paddingHorizontal: GUTTER, paddingTop: 20, paddingBottom: 4 },
});
