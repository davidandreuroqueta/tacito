import { SegmentedControl } from "@expo/ui/community/segmented-control";
import { useCallback, useEffect, useMemo, useState } from "react";
import { FlatList, StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import type { Turn } from "@/meetings/transcript";
import { MeetingHeading } from "@/screens/MeetingHeading";
import { NotesEditor } from "@/screens/NotesEditor";
import { PlayerBar } from "@/screens/PlayerBar";
import { SummaryTab } from "@/screens/SummaryTab";
import { TurnRow } from "@/screens/TurnRow";
import { Unfinished } from "@/screens/Unfinished";
import { useFollowing } from "@/screens/useFollowing";
import { useNotes } from "@/screens/useNotes";
import { useTitleInBar } from "@/screens/useTitleInBar";
import { usePlayback, useTurnNow } from "@/screens/usePlayback";
import { library } from "@/state/app";
import { Words } from "@/ui/parts";
import { GUTTER, READING } from "@/ui/theme";

const TABS = ["summary", "transcript", "myNotes"] as const;
const SUMMARY = 0;
const TRANSCRIPT = 1;
const NO_TURNS: Turn[] = [];

function useTurns(meeting: Meeting): Turn[] {
  return useMemo(
    () => (meeting.state === "transcribed" ? library.turns(meeting.folder) : NO_TURNS),
    [meeting],
  );
}

function Body({ meeting, tab, turns }: { meeting: Meeting; tab: number; turns: Turn[] }) {
  if (meeting.state !== "transcribed") return <Unfinished meeting={meeting} />;
  if (turns.length === 0) return <Words as="detail">{t("emptyTranscript")}</Words>;
  return tab === SUMMARY ? <SummaryTab meeting={meeting} /> : null;
}

export function MeetingPage({ meeting, at }: { meeting: Meeting; at: number | undefined }) {
  const turns = useTurns(meeting);
  const playback = usePlayback(meeting);
  const now = useTurnNow(playback, turns);
  const { list, follow, stopFollowing, onLayout, onScrollToIndexFailed } = useFollowing(now);
  const notes = useNotes(meeting.folder, () => Math.floor(playback?.current().seconds ?? 0));
  const onScroll = useTitleInBar(meeting.title);
  const [tab, setTab] = useState<number>(at === undefined ? SUMMARY : TRANSCRIPT);

  useEffect(() => {
    if (at !== undefined) void playback?.seek(at);
  }, [at, playback]);

  const playFrom = useCallback(
    (turn: Turn): void => {
      follow();
      void playback?.playFrom(turn.start);
    },
    [follow, playback],
  );

  const reading = tab === TRANSCRIPT && turns.length > 0;
  return (
    <>
      <FlatList
        ref={list}
        data={reading ? turns : NO_TURNS}
        extraData={now}
        keyExtractor={(turn, index) => `${turn.start}-${index}`}
        renderItem={({ item, index }) => (
          <TurnRow turn={item} now={index === now} onPlay={playback && playFrom} />
        )}
        ListHeaderComponent={
          <View style={styles.header}>
            <MeetingHeading meeting={meeting} />
            <SegmentedControl
              values={TABS.map((name) => t(name))}
              selectedIndex={tab}
              onChange={({ nativeEvent }) => {
                setTab(nativeEvent.selectedSegmentIndex);
              }}
            />
            {tab > TRANSCRIPT ? (
              <NotesEditor notes={notes} />
            ) : (
              <Body meeting={meeting} tab={tab} turns={turns} />
            )}
          </View>
        }
        ListFooterComponent={
          reading ? (
            <Words as="detail" style={styles.footer}>
              {t("voicesLater")}
            </Words>
          ) : undefined
        }
        onScroll={onScroll}
        scrollEventThrottle={32}
        onScrollBeginDrag={stopFollowing}
        onLayout={onLayout}
        onScrollToIndexFailed={onScrollToIndexFailed}
        contentInsetAdjustmentBehavior="automatic"
        keyboardDismissMode="interactive"
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={styles.content}
      />
      {playback && <PlayerBar playback={playback} onPlay={follow} />}
    </>
  );
}

const styles = StyleSheet.create({
  content: { ...READING, paddingTop: 4, paddingBottom: 32 },
  header: { paddingHorizontal: GUTTER, paddingBottom: 12, gap: 20 },
  footer: { paddingHorizontal: GUTTER, paddingTop: 16 },
});
