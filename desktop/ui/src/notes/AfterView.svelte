<script lang="ts">
  import { tick } from "svelte";
  import { tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { smooth } from "../lib/motion";
  import { openCount } from "../lib/summary";
  import { templateTitle } from "../lib/templates";
  import CardRow from "../meeting/CardRow.svelte";
  import EmailSection from "../meeting/EmailSection.svelte";
  import type { Jump, MeetingPanel } from "../meeting/panel.svelte";
  import SendSection from "../meeting/SendSection.svelte";
  import SummarySection from "../meeting/SummarySection.svelte";
  import TasksSection from "../meeting/TasksSection.svelte";
  import LinkText from "../parts/LinkText.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import Pill from "../parts/Pill.svelte";
  import Problem from "../parts/Problem.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";

  let { panel }: { panel: MeetingPanel } = $props();
  const summary = $derived(panel.summary);
  const anchors: Partial<Record<Jump, HTMLElement>> = $state({});
  const jumps: Jump[] = ["summary", "tasks", "email"];
  let shown = false;

  function title(jump: Jump): string {
    const count = openCount(summary);
    if (jump === "tasks" && count > 0) return t("Tasks %lld", count);
    return { summary: t("Summary"), tasks: t("Tasks"), email: t("Email") }[jump];
  }

  $effect(() => {
    const anchor = panel.jump ? anchors[panel.jump] : undefined;
    if (!anchor) return;
    const behavior = shown ? smooth() : "instant";
    shown = true;
    void tick().then(() => anchor.scrollIntoView({ behavior, block: "start" }));
  });
</script>

<div class="view">
  {#if summary}
    <nav>
      {#each jumps as jump (jump)}
        <Pill
          text={title(jump)}
          selected={(panel.jump ?? "summary") === jump}
          act={() => {
            panel.jump = undefined;
            void tick().then(() => (panel.jump = jump));
          }}
        />
      {/each}
      <span class="space"></span>
      {#if summary.template}
        <span class="template ellipsis">{t("Template: %@", templateTitle(summary.template))}</span>
      {/if}
    </nav>
  {/if}
  <div class="scroll">
    {#if panel.error}<Problem text={panel.error} />{/if}
    {#if summary}
      <SendSection {panel} />
      <div bind:this={anchors.summary}><SummarySection {panel} {summary} /></div>
      {#if panel.processedCards.length > 0}<CardRow cards={panel.processedCards} />{/if}
      <div bind:this={anchors.tasks}><TasksSection {panel} {summary} /></div>
      <div bind:this={anchors.email}><EmailSection {panel} /></div>
    {:else}
      <section>
        <SectionTitle title={t("Summary")} meta={t("made from your notes and the transcript")} />
        <MarkdownLines markdown={panel.summaryMarkdown ?? ""} />
      </section>
      <SendSection {panel} />
      <p class="links">
        {#if panel.hasTranscript}
          <LinkText text={t("Open transcript")} act={() => tell("open.meeting", { folder: panel.folder })} />
        {/if}
        <LinkText text={t("Open folder")} act={() => tell("open.folder", { folder: panel.folder })} />
      </p>
    {/if}
  </div>
</div>

<style>
  .view {
    display: flex;
    height: 100%;
    flex-direction: column;
  }

  nav {
    display: flex;
    align-items: center;
    gap: 6px;
    padding: 10px 14px 8px;
    border-bottom: 1px solid var(--border);
  }

  .space {
    flex: 1;
  }

  .template {
    color: var(--secondary);
    font-size: 12px;
  }

  .scroll {
    position: relative;
    display: flex;
    min-height: 0;
    flex: 1;
    flex-direction: column;
    gap: 22px;
    overflow-y: scroll;
    padding: 14px calc(14px - var(--gutter)) 18px 14px;
  }

  .scroll > :global(*) {
    flex: none;
  }

  .links {
    display: flex;
    gap: 16px;
  }
</style>
