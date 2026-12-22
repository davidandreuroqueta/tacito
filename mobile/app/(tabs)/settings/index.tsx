import Constants from "expo-constants";
import { useRouter } from "expo-router";
import { openBrowserAsync } from "expo-web-browser";
import { useState, useSyncExternalStore } from "react";
import { Alert, Switch } from "react-native";
import { megabytes, t } from "@/i18n/texts";
import { ModelCard } from "@/screens/ModelCard";
import { canSignIn, onAccountChange, signedInAs, signIn, signOut } from "@/sharepoint/account";
import { settings } from "@/state/app";
import { applyBackupChoice } from "@/state/backup";
import { useModel, useSettings } from "@/state/hooks";
import { removeModel } from "@/transcription/download";
import { MODEL } from "@/transcription/model";
import { Field } from "@/ui/field";
import { Page } from "@/ui/page";
import { Group, Row, Words } from "@/ui/parts";
import { IS_IOS } from "@/ui/platform";
import { useColors } from "@/ui/theme";

const PROJECT_PAGE = "https://github.com/davidandreuroqueta/tacito";
const PRIVACY_PAGE = `${PROJECT_PAGE}/blob/main/docs/privacy.md`;

function Transcriber() {
  const model = useModel();
  if (model.kind !== "ready") return <ModelCard />;
  return (
    <Group title={t("transcriber")} help={t("transcriberHelp")}>
      <Row first icon="check" title={t("transcriberReady")} />
      <Row
        icon="trash"
        tone="pinkText"
        title={t("deleteTranscriber", { size: megabytes(MODEL.bytes) })}
        end={null}
        onPress={removeModel}
      />
    </Group>
  );
}

function Choice({ title, on, onChange }: { title: string; on: boolean; onChange: (on: boolean) => void }) {
  const colors = useColors();
  return (
    <Row
      first
      title={title}
      end={
        <Switch
          accessibilityLabel={title}
          value={on}
          trackColor={{ true: colors.pink, false: colors.muted }}
          thumbColor="#ffffff"
          onValueChange={onChange}
        />
      }
    />
  );
}

function SharePoint() {
  const user = useSyncExternalStore(onAccountChange, signedInAs);
  const [typed, setTyped] = useState(settings.current().name);
  const enter = async (): Promise<void> => {
    try {
      await signIn();
    } catch (error) {
      Alert.alert(t("signIn"), error instanceof Error ? error.message : String(error));
    }
  };
  return (
    <>
      <Group title={t("account")}>
        <Row first icon="cloud" title={user || t("signedOut")} />
        <Row title={t(user ? "signOut" : "signIn")} onPress={() => void (user ? signOut() : enter())} />
      </Group>
      <Field
        label={t("yourName")}
        help={t("yourNameHelp")}
        value={typed}
        autoComplete="name"
        onChangeText={(text) => {
          setTyped(text);
          settings.change({ name: text.trim() });
        }}
      />
    </>
  );
}

export default function SettingsScreen() {
  const router = useRouter();
  const { shareAudio, backup } = useSettings();
  return (
    <Page>
      <Transcriber />
      <Group
        title={t("sendToComputer")}
        help={`${t("includeAudioHelp")} ${t(IS_IOS ? "openItThere" : "openItThereAndroid")}`}
      >
        <Choice
          title={t("includeAudio")}
          on={shareAudio}
          onChange={(on) => {
            settings.change({ shareAudio: on });
          }}
        />
      </Group>
      {canSignIn && <SharePoint />}
      {IS_IOS && (
        <Group title={t("backup")} help={t("backupHelp")}>
          <Choice
            title={t("backupMeetings")}
            on={backup}
            onChange={(on) => {
              settings.change({ backup: on });
              void applyBackupChoice();
            }}
          />
        </Group>
      )}
      <Group>
        <Row
          first
          icon="trash"
          title={t("deletedMeetings")}
          onPress={() => {
            router.push("/settings/deleted");
          }}
        />
      </Group>
      <Group title={t("privacy")} help={t("privacyDetail")}>
        <Row
          first
          icon="lock"
          title={t("privacyPolicy")}
          onPress={() => void openBrowserAsync(PRIVACY_PAGE)}
        />
        <Row icon="text" title={t("sourceCode")} onPress={() => void openBrowserAsync(PROJECT_PAGE)} />
      </Group>
      <Words as="detail">{t("version", { version: Constants.expoConfig?.version ?? "" })}</Words>
    </Page>
  );
}
