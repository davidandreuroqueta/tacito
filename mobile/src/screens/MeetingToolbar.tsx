import { Stack, useRouter } from "expo-router";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { throwAway } from "@/screens/throwAway";
import { canSignIn } from "@/sharepoint/account";
import { offerAudio, offerComputer, offerCopy, offerMarkdown, offerText } from "@/sharing/offer";
import { TOOLBAR } from "@/ui/toolbarIcons";

export function MeetingToolbar({ meeting }: { meeting: Meeting }) {
  const router = useRouter();
  const { folder, hasAudio, hasText } = meeting;
  return (
    <Stack.Toolbar placement="right">
      <Stack.Toolbar.Menu
        icon={TOOLBAR.share}
        accessibilityLabel={t("share")}
        disabled={!hasAudio && !hasText}
      >
        <Stack.Toolbar.MenuAction icon={TOOLBAR.computer} onPress={() => void offerComputer(meeting)}>
          {t("sendToComputer")}
        </Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction
          icon={TOOLBAR.sharePoint}
          hidden={!canSignIn || !hasText}
          onPress={() => {
            router.push({ pathname: "/send/[folder]", params: { folder } });
          }}
        >
          {t("sendToSharePoint")}
        </Stack.Toolbar.MenuAction>
        <Stack.Toolbar.Menu inline title="">
          <Stack.Toolbar.MenuAction
            icon={TOOLBAR.copy}
            hidden={!hasText}
            onPress={() => void offerCopy(meeting)}
          >
            {t("copy")}
          </Stack.Toolbar.MenuAction>
          <Stack.Toolbar.MenuAction
            icon={TOOLBAR.text}
            hidden={!hasText}
            onPress={() => void offerText(meeting)}
          >
            {t("shareText")}
          </Stack.Toolbar.MenuAction>
          <Stack.Toolbar.MenuAction
            icon={TOOLBAR.file}
            hidden={!hasText}
            onPress={() => void offerMarkdown(meeting)}
          >
            {t("shareMarkdown")}
          </Stack.Toolbar.MenuAction>
          <Stack.Toolbar.MenuAction
            icon={TOOLBAR.audio}
            hidden={!hasAudio}
            onPress={() => void offerAudio(meeting)}
          >
            {t("shareAudio")}
          </Stack.Toolbar.MenuAction>
        </Stack.Toolbar.Menu>
      </Stack.Toolbar.Menu>
      <Stack.Toolbar.Menu icon={TOOLBAR.more} accessibilityLabel={t("more")}>
        <Stack.Toolbar.MenuAction
          icon={TOOLBAR.project}
          onPress={() => {
            router.push({ pathname: "/meeting/project", params: { folder } });
          }}
        >
          {t("moveToProject")}
        </Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction
          destructive
          icon={TOOLBAR.delete}
          onPress={() => {
            router.back();
            throwAway(folder);
          }}
        >
          {t("deleteMeeting")}
        </Stack.Toolbar.MenuAction>
      </Stack.Toolbar.Menu>
    </Stack.Toolbar>
  );
}
