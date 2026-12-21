import { useLocalSearchParams, useRouter } from "expo-router";
import { useState, useSyncExternalStore } from "react";
import { ScrollView } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { isFolderLink, type Project } from "@/projects/projects";
import { ProjectList } from "@/screens/ProjectList";
import { accessToken, canSignIn, onAccountChange, signedInAs, signIn } from "@/sharepoint/account";
import { Graph } from "@/sharepoint/graph";
import { destinationOf, pathOf } from "@/sharepoint/markdown";
import { sendToSharePoint } from "@/sharepoint/send";
import { shareMarkdown } from "@/sharing/share";
import { library, projects, settings } from "@/state/app";
import { useMeeting, useProjects, useSettings } from "@/state/hooks";
import { Field } from "@/ui/field";
import { Button, Group, layout, Notice, Row } from "@/ui/parts";

const graph = new Graph((url, init) => fetch(url, init), accessToken);

function Name() {
  const [typed, setTyped] = useState(settings.current().name);
  return (
    <Field
      label={t("yourName")}
      help={t("needsName")}
      value={typed}
      onChangeText={setTyped}
      onEndEditing={() => {
        settings.change({ name: typed.trim() });
      }}
    />
  );
}

function SendButton({ meeting, project, person }: { meeting: Meeting; project: Project; person: string }) {
  const router = useRouter();
  const user = useSyncExternalStore(onAccountChange, signedInAs);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");

  const send = async (): Promise<void> => {
    setSending(true);
    setError("");
    try {
      if (!user && !(await signIn())) return;
      await sendToSharePoint({ library, projects, graph, person }, meeting.folder, project);
      router.back();
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : String(failure));
    } finally {
      setSending(false);
    }
  };

  const again = meeting.sharePoint?.state === "sent" ? "sendAgain" : "send";
  return (
    <>
      {error && <Notice icon="warning" title={t("sendFailed")} detail={error} />}
      <Button
        kind="strong"
        icon="cloud"
        busy={sending}
        label={t(sending ? "sending" : user ? again : "signInAndSend")}
        onPress={() => void send()}
      />
    </>
  );
}

function Action({ meeting, project, person }: { meeting: Meeting; project: Project; person: string }) {
  const router = useRouter();
  if (!canSignIn) {
    return (
      <Notice icon="cloud" title={t("notConnected")} detail={t("notConnectedDetail")}>
        <Button kind="strong" label={t("shareFile")} onPress={() => void shareMarkdown(meeting)} />
      </Notice>
    );
  }
  if (!isFolderLink(project.link)) {
    return (
      <Notice icon="folder" title={t("needsLink")}>
        <Button
          label={t("addFolder")}
          onPress={() => {
            router.push({ pathname: "/project/[id]", params: { id: project.id } });
          }}
        />
      </Notice>
    );
  }
  return <SendButton meeting={meeting} project={project} person={person} />;
}

export default function SendToSharePoint() {
  const { folder } = useLocalSearchParams<{ folder: string }>();
  const meeting = useMeeting(folder);
  const { name } = useSettings();
  const project = useProjects().find((one) => one.name === meeting?.project);
  if (!meeting) return null;
  const path = project && name ? `${project.name}/${pathOf(destinationOf(meeting, name))}` : undefined;
  return (
    <ScrollView
      contentInsetAdjustmentBehavior="automatic"
      automaticallyAdjustKeyboardInsets
      contentContainerStyle={[layout.page, { paddingTop: 16 }]}
      keyboardShouldPersistTaps="handled"
    >
      <ProjectList
        selected={meeting.project}
        onSelect={(chosen) => {
          library.moveToProject(folder, chosen?.name ?? "");
        }}
      />
      {!name && <Name />}
      {path && (
        <Group>
          <Row first icon="folder" title={t("willBeSaved")} detail={path} />
          <Row icon="text" title={t("whatGoes")} detail={t("whatGoesDetail")} />
          <Row icon="people" title={t("whoReads")} detail={t("whoReadsDetail")} />
        </Group>
      )}
      {project && name && <Action meeting={meeting} project={project} person={name} />}
    </ScrollView>
  );
}
