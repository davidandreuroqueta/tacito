<script lang="ts">
  import { AudioLines, Calendar, ChevronRight, Clock, Ellipsis, SquarePen, Video } from "lucide";
  import { tell } from "../lib/bridge";
  import { rove } from "../lib/keys";
  import { t } from "../lib/l10n";
  import AfterView from "../notes/AfterView.svelte";
  import AvatarStack from "../parts/AvatarStack.svelte";
  import Icon from "../parts/Icon.svelte";
  import Menu from "../parts/Menu.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import MeetingNotes from "./MeetingNotes.svelte";
  import NoSummary from "./NoSummary.svelte";
  import { sectionTitle } from "./sections";
  import TranscriptTab from "./TranscriptTab.svelte";
  import { type Tab, workspace } from "./workspace.svelte";

  const header = $derived(workspace.header);
  const folder = $derived(workspace.opened);
  const tabs: Tab[] = ["notes", "summary", "transcript"];
  const titles = $derived({ notes: t("My notes"), summary: t("Overview"), transcript: t("Transcript") });

  const edit = () => tell("notes.edit", { folder });
  const voices = () => tell("window.show", { window: "voices", arguments: { folder } });
  const choices = $derived([
    { text: t("Edit notes"), act: edit },
    ...(workspace.voices ? [{ text: t("Voices: listen and name who is speaking"), act: voices }] : []),
    { text: t("Show in the file manager"), act: () => tell("open.folder", { folder }) },
  ]);
</script>

<div class="detail">
  <nav>
    <button onclick={() => workspace.close()}>{sectionTitle("meetings")}</button>
    <Icon icon={ChevronRight} size={13} weight={2.2} />
    <b class="ellipsis">{header.title}</b>
    <Menu icon={Ellipsis} help={t("More")} {choices} />
  </nav>
  <header>
    <h1 class="selectable">{header.title}</h1>
    <p class="chips">
      {#if header.when}
        <span><Icon icon={Calendar} size={13} weight={1.9} /> <i class="digits">{header.when}</i></span>
      {/if}
      {#if header.participants.length > 0}
        <span title={header.participants.join(", ")}>
          <AvatarStack names={header.participants} size={16} />
          {t("%lld participants", header.participants.length)}
        </span>
      {/if}
      {#if header.minutes !== undefined}
        <span><Icon icon={Clock} size={13} weight={1.9} /> {t("%lld min", header.minutes)}</span>
      {/if}
      {#if header.app}<span><Icon icon={Video} size={14} weight={1.9} /> {header.app}</span>{/if}
    </p>
    <p class="actions">
      <PillButton text={t("Edit notes")} icon={SquarePen} size="medium" act={edit} />
      {#if workspace.voices}
        <PillButton text={t("Voices")} icon={AudioLines} size="medium" act={voices} />
      {/if}
    </p>
    <div class="tabs" role="tablist" aria-label={header.title}>
      {#each tabs as tab (tab)}
        <button
          role="tab"
          id="meeting-tab-{tab}"
          aria-controls="meeting-panel"
          aria-selected={workspace.tab === tab}
          tabindex={workspace.tab === tab ? 0 : -1}
          onkeydown={rove}
          onclick={() => (workspace.tab = tab)}
        >
          {titles[tab]}
        </button>
      {/each}
    </div>
  </header>
  <div class="content" id="meeting-panel" role="tabpanel" aria-labelledby="meeting-tab-{workspace.tab}">
    {#if workspace.tab === "notes"}
      <MeetingNotes {edit} />
    {:else if workspace.tab === "transcript"}
      <TranscriptTab />
    {:else if workspace.panel.hasSummary}
      <div class="summary"><AfterView panel={workspace.panel} /></div>
    {:else}
      <NoSummary transcribed={header.transcribed} />
    {/if}
  </div>
</div>

<style>
  .detail {
    display: flex;
    height: 100%;
    flex-direction: column;
  }

  nav {
    display: flex;
    height: 44px;
    flex: none;
    align-items: center;
    gap: 8px;
    padding: 0 18px 0 24px;
    border-bottom: 1px solid var(--hairline);
    color: var(--secondary);
    font-size: 13px;
  }

  nav button:hover {
    color: var(--ink);
  }

  nav b {
    flex: 1;
    color: var(--ink);
    font-weight: 550;
  }

  header {
    flex: none;
    border-bottom: 1px solid var(--hairline);
  }

  header > * {
    max-width: 900px;
    padding-right: 40px;
    padding-left: 40px;
    margin: 0 auto;
  }

  h1 {
    padding-top: 26px;
    font-size: 28px;
    font-weight: 550;
    letter-spacing: -0.042em;
  }

  .chips,
  .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    padding-top: 14px;
  }

  .chips > span {
    display: inline-flex;
    height: 28px;
    align-items: center;
    gap: 6px;
    padding: 0 10px;
    border-radius: 14px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 12.5px;
    white-space: nowrap;
  }

  .chips i {
    font-style: normal;
  }

  .tabs {
    display: flex;
    gap: 22px;
    padding-top: 22px;
  }

  .tabs button {
    padding-bottom: 9px;
    border-bottom: 2px solid transparent;
    color: var(--secondary);
  }

  .tabs button:hover {
    color: var(--ink);
  }

  .tabs button[aria-selected="true"] {
    border-color: var(--ink);
    color: var(--ink);
    font-weight: 550;
  }

  .content {
    min-height: 0;
    flex: 1;
  }

  .summary {
    height: 100%;
    max-width: 848px;
    margin: 0 auto;
  }
</style>
