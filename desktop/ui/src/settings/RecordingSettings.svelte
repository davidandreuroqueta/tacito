<script lang="ts">
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { flag } from "../lib/read";
  import CalendarsGroup from "./CalendarsGroup.svelte";
  import Group from "./Group.svelte";
  import Heading from "./Heading.svelte";
  import { pageTitle } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  const on = (key: string) => flag(desktop.preferences[key]);
  const set = (key: string) => (value: boolean) => tell("preferences.set", { [key]: value });
</script>

<Heading title={pageTitle("recording")} subtitle={t("Tácito never records unless you press Record.")} />
<Group title={t("When recording")}>
  <ToggleRow
    title={t("Also record the screen")}
    subtitle={desktop.recordsScreen
      ? t("Video of the screen where the meeting is")
      : t("The screen cannot be recorded here. Permissions says why.")}
    on={desktop.recordsScreen && on("with_screen")}
    disabled={!desktop.recordsScreen}
    set={set("with_screen")}
  />
  <ToggleRow
    title={t("Open the notes")}
    subtitle={desktop.shortcut
      ? t("Also with %@, recording or not", desktop.shortcut)
      : t("The notes panel appears when you press Record")}
    on={on("open_notes")}
    set={set("open_notes")}
  />
  <ToggleRow
    title={t("Background transcription")}
    subtitle={t("Every minute while recording, so Live answers sooner")}
    on={on("background_transcription")}
    set={set("background_transcription")}
  />
  <ToggleRow
    title={t("Show live transcript")}
    subtitle={t("Transcript tab in the panel while recording")}
    on={on("show_live_transcript")}
    set={set("show_live_transcript")}
  />
</Group>
<CalendarsGroup />
