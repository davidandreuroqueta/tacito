import { useLocalSearchParams, useRouter } from "expo-router";
import { ScrollView } from "react-native";
import { ProjectList } from "@/screens/ProjectList";
import { library } from "@/state/app";
import { useMeeting } from "@/state/hooks";
import { layout } from "@/ui/parts";

export default function ChooseProject() {
  const { folder } = useLocalSearchParams<{ folder: string }>();
  const router = useRouter();
  const meeting = useMeeting(folder);
  return (
    <ScrollView
      contentInsetAdjustmentBehavior="automatic"
      contentContainerStyle={[layout.page, { paddingTop: 16 }]}
    >
      <ProjectList
        optional
        selected={meeting?.project ?? ""}
        onSelect={(project) => {
          library.moveToProject(folder, project?.name ?? "");
          router.back();
        }}
      />
    </ScrollView>
  );
}
