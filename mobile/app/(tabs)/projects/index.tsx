import { Stack, useRouter } from "expo-router";
import { View } from "react-native";
import { t } from "@/i18n/texts";
import { isFolderLink, type Project } from "@/projects/projects";
import { useMeetings, useProjects } from "@/state/hooks";
import { Page } from "@/ui/page";
import { Button, Group, Row, Words } from "@/ui/parts";
import { TOOLBAR } from "@/ui/toolbarIcons";

function useDetail(): (project: Project) => string {
  const meetings = useMeetings();
  return (project) => {
    const count = meetings.filter((meeting) => meeting.project === project.name).length;
    const counted = count === 1 ? t("oneMeeting") : t("meetingsCount", { n: count });
    return isFolderLink(project.link) ? `${counted} · ${t("folderLinked")}` : counted;
  };
}

export default function ProjectsScreen() {
  const router = useRouter();
  const projects = useProjects();
  const detail = useDetail();
  const add = (): void => {
    router.push({ pathname: "/project/[id]", params: { id: "new" } });
  };
  return (
    <>
      <Stack.Toolbar placement="right">
        <Stack.Toolbar.Button icon={TOOLBAR.add} accessibilityLabel={t("newProject")} onPress={add} />
      </Stack.Toolbar>
      <Page>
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
                  router.push({ pathname: "/projects/[id]", params: { id: project.id } });
                }}
              />
            ))}
          </Group>
        ) : (
          <>
            <View style={{ gap: 6 }}>
              <Words as="heading">{t("noProjects")}</Words>
              <Words as="detail">{t("noProjectsDetail")}</Words>
            </View>
            <Button icon="add" label={t("newProject")} onPress={add} />
          </>
        )}
      </Page>
    </>
  );
}
