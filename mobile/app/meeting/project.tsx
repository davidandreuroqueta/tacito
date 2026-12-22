import { useLocalSearchParams, useRouter } from "expo-router";
import { ProjectList } from "@/screens/ProjectList";
import { library } from "@/state/app";
import { useMeeting } from "@/state/hooks";
import { Page } from "@/ui/page";

export default function ChooseProject() {
  const { folder } = useLocalSearchParams<{ folder: string }>();
  const router = useRouter();
  const meeting = useMeeting(folder);
  return (
    <Page>
      <ProjectList
        optional
        selected={meeting?.project ?? ""}
        onSelect={(project) => {
          library.moveToProject(folder, project?.name ?? "");
          router.back();
        }}
      />
    </Page>
  );
}
