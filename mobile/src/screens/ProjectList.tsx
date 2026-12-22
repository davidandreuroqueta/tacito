import { useRouter } from "expo-router";
import { t } from "@/i18n/texts";
import type { Project } from "@/projects/projects";
import { useProjects } from "@/state/hooks";
import { Icon } from "@/ui/icon";
import { Group, Row } from "@/ui/parts";
import { useColors } from "@/ui/theme";

type ProjectListProps = {
  selected: string;
  onSelect: (project: Project | undefined) => void;
  optional?: boolean;
};

export function ProjectList({ selected, onSelect, optional }: ProjectListProps) {
  const router = useRouter();
  const colors = useColors();
  const projects = useProjects();
  const mark = (chosen: boolean) => (chosen ? <Icon name="check" color={colors.pinkText} size={20} /> : null);
  return (
    <Group title={optional ? undefined : t("chooseProject")}>
      {optional && (
        <Row
          first
          title={t("noProject")}
          end={mark(!selected)}
          onPress={() => {
            onSelect(undefined);
          }}
        />
      )}
      {projects.map((project, index) => (
        <Row
          key={project.id}
          first={!optional && index === 0}
          title={project.name}
          end={mark(project.name === selected)}
          onPress={() => {
            onSelect(project);
          }}
        />
      ))}
      <Row
        icon="add"
        first={!optional && projects.length === 0}
        title={t("newProject")}
        onPress={() => {
          router.push({ pathname: "/project/[id]", params: { id: "new" } });
        }}
      />
    </Group>
  );
}
