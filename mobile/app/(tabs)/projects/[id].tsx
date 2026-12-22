import { Stack, useLocalSearchParams, useRouter } from "expo-router";
import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import { MeetingList } from "@/screens/MeetingList";
import { useMeetings, useProjects } from "@/state/hooks";
import { Words } from "@/ui/parts";
import { GUTTER } from "@/ui/theme";

const NoMeetings = () => (
  <View style={styles.empty}>
    <Words as="detail">{t("noProjectMeetings")}</Words>
  </View>
);

export default function ProjectMeetings() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const router = useRouter();
  const name = useProjects().find((project) => project.id === id)?.name ?? "";
  const matches = useMeetings()
    .filter((meeting) => name && meeting.project === name && meeting.state !== "recording")
    .map((meeting) => ({ meeting }));
  return (
    <>
      <Stack.Screen options={{ title: name }} />
      <Stack.Toolbar placement="right">
        <Stack.Toolbar.Button
          onPress={() => {
            router.push({ pathname: "/project/[id]", params: { id } });
          }}
        >
          {t("edit")}
        </Stack.Toolbar.Button>
      </Stack.Toolbar>
      <MeetingList matches={matches} empty={NoMeetings} />
    </>
  );
}

const styles = StyleSheet.create({ empty: { paddingHorizontal: GUTTER, paddingTop: 24 } });
