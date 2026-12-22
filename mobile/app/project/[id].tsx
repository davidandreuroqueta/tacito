import { getStringAsync } from "expo-clipboard";
import { randomUUID } from "expo-crypto";
import { Stack, useLocalSearchParams, useRouter } from "expo-router";
import { useState } from "react";
import { Alert } from "react-native";
import { t } from "@/i18n/texts";
import { isFolderLink } from "@/projects/projects";
import { canSignIn } from "@/sharepoint/account";
import { library, projects } from "@/state/app";
import { useProjects } from "@/state/hooks";
import { Field } from "@/ui/field";
import { Page } from "@/ui/page";
import { Button } from "@/ui/parts";

function useDraft(id: string) {
  const saved = useProjects().find((project) => project.id === id);
  const [name, setName] = useState(saved?.name ?? "");
  const [link, setLink] = useState(saved?.link ?? "");
  const wrongLink = link.trim() !== "" && !isFolderLink(link);
  const save = (): void => {
    const kept = saved?.link === link.trim() ? saved : { id: saved?.id ?? randomUUID() };
    projects.save({ ...kept, name: name.trim(), link: link.trim() });
    if (saved) library.renameProject(saved.name, name.trim());
  };
  return { saved, name, setName, link, setLink, wrongLink, save };
}

type FolderLinkProps = { link: string; setLink: (link: string) => void; wrongLink: boolean };

function FolderLink({ link, setLink, wrongLink }: FolderLinkProps) {
  return (
    <>
      <Field
        label={t("folderLink")}
        placeholder={t("folderLinkExample")}
        help={t("folderLinkHelp")}
        error={wrongLink ? t("folderLinkWrong") : undefined}
        value={link}
        onChangeText={setLink}
        autoCapitalize="none"
        autoCorrect={false}
        inputMode="url"
      />
      <Button icon="copy" label={t("paste")} onPress={() => void getStringAsync().then(setLink)} />
    </>
  );
}

export default function ProjectEditor() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const router = useRouter();
  const { saved, name, setName, link, setLink, wrongLink, save } = useDraft(id);

  const remove = (): void => {
    Alert.alert(t("deleteProject"), t("deleteProjectDetail"), [
      { text: t("cancel"), style: "cancel" },
      {
        text: t("delete"),
        style: "destructive",
        onPress: () => {
          projects.remove(id);
          router.back();
        },
      },
    ]);
  };

  return (
    <Page automaticallyAdjustKeyboardInsets>
      <Stack.Screen options={{ title: saved?.name ?? t("newProject") }} />
      <Field
        label={t("projectName")}
        placeholder={t("projectNameExample")}
        value={name}
        onChangeText={setName}
        autoFocus={!saved}
      />
      {canSignIn && <FolderLink link={link} setLink={setLink} wrongLink={wrongLink} />}
      <Button
        kind="strong"
        label={t("save")}
        disabled={!name.trim() || wrongLink}
        onPress={() => {
          save();
          router.back();
        }}
      />
      {saved && <Button kind="danger" icon="trash" label={t("deleteProject")} onPress={remove} />}
    </Page>
  );
}
