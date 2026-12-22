<script lang="ts">
  import { desktop } from "../lib/desktop.svelte";
  import { clock, dayKey, longDay } from "../lib/format";
  import { t } from "../lib/l10n";
  import { type Upcoming, greeting, readUpcoming } from "../lib/meetings";
  import { flag, rows } from "../lib/read";
  import AvatarStack from "../parts/AvatarStack.svelte";
  import Page from "../parts/Page.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import SectionHeading from "../parts/SectionHeading.svelte";
  import MeetingRow from "./MeetingRow.svelte";
  import Suggestions from "./Suggestions.svelte";
  import { workspace } from "./workspace.svelte";

  const LATEST = 8;
  let now = $state.raw(new Date());
  const upcoming = $derived(readUpcoming(desktop.upcoming).filter((event) => event.end > now));
  const readsCalendar = $derived(
    flag(desktop.raw["uses_calendar"]) && rows(desktop.raw["calendars"]).length > 0,
  );

  $effect(() => {
    const minute = setInterval(() => (now = new Date()), 60_000);
    return () => clearInterval(minute);
  });

  function isLive(event: Upcoming): boolean {
    return event.start <= now && event.end > now;
  }

  function people(event: Upcoming): string {
    if (event.participants.length > 0) return event.participants.slice(0, 3).join(", ");
    return t("%lld min", Math.round((event.end.getTime() - event.start.getTime()) / 60_000));
  }
</script>

<Page gap={30}>
  <header>
    <h1>{greeting(desktop.me, now)}</h1>
    <p>{longDay(now)}</p>
  </header>
  <Suggestions />
  <section>
    <SectionHeading title={t("Upcoming")} />
    {#each upcoming as event, index (index)}
      <div class="event">
        <span class="time">
          <b class="digits">{clock(event.start)}</b>
          <small>{dayKey(event.start) > dayKey(now) ? t("Tomorrow") : t("Today")}</small>
        </span>
        <i class:live={isLive(event)}></i>
        <span class="text">
          <b class="ellipsis">{event.title}</b>
          <small class="ellipsis">{people(event)}</small>
        </span>
        {#if isLive(event)}<em>{t("Now")}</em>{/if}
        {#if event.participants.length > 0}<AvatarStack names={event.participants} />{/if}
      </div>
    {:else}
      {#if readsCalendar}
        <p class="none">{t("Nothing else in your calendar today or tomorrow.")}</p>
      {:else}
        <p class="none">{t("Tácito reads no calendar yet, so your next meetings do not appear here.")}</p>
        <PillButton text={t("Add a calendar")} act={() => workspace.openSettings("recording")} />
      {/if}
    {/each}
  </section>
  <section>
    <SectionHeading title={t("Latest")} />
    {#each workspace.recent.slice(0, LATEST) as meeting (meeting.folder)}
      <MeetingRow {meeting} dated />
    {:else}
      <p class="none">{t("No meetings yet. I will ask you when the first one starts.")}</p>
    {/each}
    {#if workspace.recent.length > 0}
      <button onclick={() => workspace.go("meetings")}>{t("All meetings")}</button>
    {/if}
  </section>
</Page>

<style>
  header {
    padding-top: 4px;
  }

  h1 {
    font-size: 30px;
    font-weight: 550;
    letter-spacing: -0.042em;
  }

  header p {
    padding-top: 6px;
    color: var(--secondary);
    font-size: 14px;
  }

  .event {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 8px 12px;
  }

  section > :global(header) {
    padding-bottom: 8px;
  }

  .event b {
    display: block;
    font-weight: 550;
  }

  small {
    display: block;
    color: var(--secondary);
  }

  .time {
    width: 70px;
    flex: none;
    font-size: 13px;
  }

  .time small {
    padding-top: 1px;
    font-size: 11.5px;
  }

  .text {
    min-width: 0;
    flex: 1;
    font-size: 14px;
  }

  .text small {
    padding-top: 3px;
    font-size: 12.5px;
  }

  i {
    width: 2px;
    height: 30px;
    flex: none;
    background: var(--hairline);
  }

  .live {
    background: var(--pink);
  }

  em {
    display: inline-flex;
    height: 22px;
    flex: none;
    align-items: center;
    padding: 0 8px;
    border-radius: 11px;
    background: var(--soft);
    color: var(--pink-text);
    font-size: 11.5px;
    font-style: normal;
    font-weight: 650;
  }

  .none {
    padding: 6px 0;
    color: var(--secondary);
    font-size: 13px;
  }

  .none + :global(button) {
    margin-top: 4px;
  }

  section button {
    padding: 12px 12px 4px;
    font-size: 13px;
    font-weight: 550;
  }
</style>
