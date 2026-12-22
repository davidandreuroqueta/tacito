<script lang="ts">
  import { Folder } from "lucide";
  import ConnectHeader from "../connect/ConnectHeader.svelte";
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { flag, text } from "../lib/read";
  import PillButton from "../parts/PillButton.svelte";
  import Field from "./Field.svelte";
  import Group from "./Group.svelte";
  import Heading from "./Heading.svelte";
  import Row from "./Row.svelte";
  import Segments from "./Segments.svelte";
  import { pageTitle, settings } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  const values = $derived(settings.values);
  const login = $derived(desktop.raw["login_item"]);
</script>

<Heading title={pageTitle("general")} />
<ConnectHeader />
<Group title={t("You")}>
  <Row title={t("Your name")} subtitle={t("How your voice is labelled in transcripts")}>
    <Field label={t("Your name")} value={values?.me ?? ""} commit={(me) => void settings.set("me", me)} />
  </Row>
  <Row
    title={t("Language of summaries")}
    subtitle={t("Summaries, tasks, briefs and answers are written in it")}
  >
    <Segments
      text={t("Language of summaries")}
      width={180}
      value={values?.language ?? "en"}
      choices={[
        { value: "en", text: t("English") },
        { value: "es", text: t("Spanish") },
      ]}
      choose={(language) => void settings.set("language", language)}
    />
  </Row>
</Group>
<Group title={t("Follow-up email")}>
  <Row title={t("Your email")} subtitle={t("Left out of the recipients of the drafts")}>
    <Field
      label={t("Your email")}
      text={t("you@company.com")}
      value={values?.email ?? ""}
      commit={(email) => void settings.set("email.my_email", email || null)}
    />
  </Row>
  <Row title={t("Writing style")} subtitle={t("A short guide, or the path of a file with one")}>
    <Field
      label={t("Writing style")}
      text={t("Short sentences, no greetings")}
      value={values?.emailStyle ?? ""}
      commit={(style) => void settings.set("email.style", style || null)}
    />
  </Row>
</Group>
<Group title={t("App")}>
  <Row title={t("Meetings folder")} subtitle={text(desktop.raw["meetings_folder"])}>
    <PillButton text={t("Open")} icon={Folder} act={() => tell("open.meetings")} />
  </Row>
  <ToggleRow
    title={t("Open at login")}
    subtitle={t("So no meeting goes unnoticed")}
    on={flag(login)}
    disabled={typeof login !== "boolean"}
    set={() => tell("app.menu", { action: "login" })}
  />
  {#if desktop.windows}
    <ToggleRow
      title={t("Hide Tácito when you share the screen")}
      subtitle={t("The notes and the notices do not appear in what you share or record")}
      on={flag(desktop.preferences["hidden_when_sharing"])}
      set={(on) => tell("preferences.set", { hidden_when_sharing: on })}
    />
  {/if}
</Group>
