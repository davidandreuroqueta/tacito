import { useRouter } from "expo-router";
import { ScrollView, View } from "react-native";
import { t } from "@/i18n/texts";
import { isFolderLink, type Project } from "@/projects/projects";
import { useMeetings, useProjects } from "@/state/hooks";
import { useTabPageTop } from "@/ui/insets";
import { Button, Group, layout, Row, Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

function useDetail(): (project: Project) => string {
  const meetings = useMeetings();
  return (project) => {
    const count = meetings.filter((meeting) => meeting.project === project.name).length;
    const linked = t(isFolderLink(project.link) ? "folderLinked" : "folderNotLinked");
    if (count === 0) return linked;
    return `${count === 1 ? t("oneMeeting") : t("meetingsCount", { n: count })} · ${linked}`;
  };
}

export default function ProjectsScreen() {
  const colors = useColors();
  const router = useRouter();
  const projects = useProjects();
  const detail = useDetail();
  const paddingTop = useTabPageTop();
  const open = (id: string): void => {
    router.push({ pathname: "/project/[id]", params: { id } });
  };
  return (
    <ScrollView
      contentInsetAdjustmentBehavior="automatic"
      style={{ backgroundColor: colors.background }}
      contentContainerStyle={[layout.page, { paddingTop }]}
    >
      <Words as="display">{t("projects")}</Words>
      {projects.length > 0 ? (
        <Group>
          {projects.map((project, index) => (
            <Row
              key={project.id}
              icon="folder"
              first={index === 0}
              title={project.name}
              detail={detail(project)}
              onPress={() => {
                open(project.id);
              }}
            />
          ))}
        </Group>
      ) : (
        <View>
          <Words as="heading">{t("noProjects")}</Words>
          <Words as="detail">{t("noProjectsDetail")}</Words>
        </View>
      )}
      <Button
        icon="add"
        label={t("newProject")}
        onPress={() => {
          open("new");
        }}
      />
    </ScrollView>
  );
}
