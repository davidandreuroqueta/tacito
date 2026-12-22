<script lang="ts">
  import { Plus, RefreshCw } from "lucide";
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { flag } from "../lib/read";
  import { type Calendar, readCalendars } from "../lib/settings";
  import ConfirmButton from "../parts/ConfirmButton.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import CalendarForm from "./CalendarForm.svelte";
  import Group from "./Group.svelte";
  import Row from "./Row.svelte";
  import { settings } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  const calendars = $derived(readCalendars(desktop.raw["calendars"]));
  const used = $derived(flag(desktop.raw["uses_calendar"]));
  let adding = $state(false);

  function detail(calendar: Calendar): string {
    if (calendar.problem) return calendar.problem;
    if (calendar.kind === "link") return t("Private link, updated every few minutes");
    return calendar.address;
  }
</script>

<Group
  title={t("Calendars")}
  footer={t(
    "Tácito only reads your calendar: it names the meetings, prepares the brief and knows who attends.",
  )}
>
  <ToggleRow
    title={t("Use my calendar")}
    subtitle={t("Meeting title and participants")}
    on={used}
    set={(on) => void settings.set("use_calendar", on)}
  />
  {#if used}
    {#each calendars as calendar (calendar.id)}
      <Row title={calendar.name} subtitle={detail(calendar)}>
        <ConfirmButton
          text={t("Remove")}
          question={t("Remove?")}
          act={() => tell("calendar.remove", { id: calendar.id })}
        />
      </Row>
    {/each}
    {#if adding}
      <CalendarForm done={() => (adding = false)} />
    {:else}
      <div class="add">
        <PillButton text={t("Add a calendar")} icon={Plus} act={() => (adding = true)} />
        {#if calendars.length > 0}
          <IconButton
            icon={RefreshCw}
            size={14}
            help={t("Read the calendars now")}
            act={() => tell("calendar.refresh")}
          />
        {/if}
      </div>
    {/if}
  {/if}
</Group>

<style>
  .add {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 11px 14px;
  }
</style>
