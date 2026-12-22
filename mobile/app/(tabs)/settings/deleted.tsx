import { Stack } from "expo-router";
import { Alert } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { library } from "@/state/app";
import { deleteMeeting } from "@/state/deleteMeeting";
import { useDeleted } from "@/state/hooks";
import { Page } from "@/ui/page";
import { Group, Row, Words } from "@/ui/parts";

function daysLeft(meeting: Meeting): string {
  const n = library.daysLeft(meeting);
  return n > 1 ? t("daysLeft", { n }) : t("lastDay");
}

async function deleteEach(meetings: Meeting[]): Promise<void> {
  for (const { folder } of meetings) await deleteMeeting(folder);
}

function confirmAll(meetings: Meeting[]): void {
  Alert.alert(t("deleteAllSure"), t("deleteForGood"), [
    { text: t("cancel"), style: "cancel" },
    { text: t("deleteAll"), style: "destructive", onPress: () => void deleteEach(meetings) },
  ]);
}

function choose(meeting: Meeting): void {
  Alert.alert(meeting.title, t("recoverOrDelete"), [
    {
      text: t("recover"),
      onPress: () => {
        library.recover(meeting.folder);
      },
    },
    { text: t("deleteNow"), style: "destructive", onPress: () => void deleteMeeting(meeting.folder) },
    { text: t("cancel"), style: "cancel" },
  ]);
}

export default function Deleted() {
  const meetings = useDeleted();
  return (
    <>
      <Stack.Screen options={{ title: t("deletedMeetings") }} />
      <Stack.Toolbar placement="right">
        <Stack.Toolbar.Button
          hidden={meetings.length === 0}
          onPress={() => {
            confirmAll(meetings);
          }}
        >
          {t("deleteAll")}
        </Stack.Toolbar.Button>
      </Stack.Toolbar>
      <Page>
        {meetings.length > 0 ? (
          <Group help={t("deletedHelp")}>
            {meetings.map((meeting, index) => (
              <Row
                key={meeting.folder}
                first={index === 0}
                title={meeting.title}
                detail={daysLeft(meeting)}
                onPress={() => {
                  choose(meeting);
                }}
              />
            ))}
          </Group>
        ) : (
          <Words as="detail">{t("noDeleted")}</Words>
        )}
      </Page>
    </>
  );
}
