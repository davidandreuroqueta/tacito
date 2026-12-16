<script lang="ts">
  import { tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import type { MeetingSummary, SummarySection } from "../lib/summary";
  import LinkText from "../parts/LinkText.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";
  import type { MeetingPanel } from "./panel.svelte";
  import PlayAtButton from "./PlayAtButton.svelte";

  let {
    panel,
    summary,
    links = true,
  }: { panel: MeetingPanel; summary: MeetingSummary; links?: boolean } = $props();

  function follows(section: SummarySection, index: number): boolean {
    return index > 0 && section.points[index]?.byHand === false && section.points[index - 1]?.byHand === true;
  }
</script>

<section>
  <SectionTitle title={t("Summary")} meta={t("made from your notes and the transcript")} />
  <p class="legend">
    <span><i class="mine"></i>{t("Your notes")}</span>
    <span><i></i>{t("Added by the AI")}</span>
  </p>
  {#each summary.sections as section, position (position)}
    <h3 class="label">{section.title}</h3>
    {#each section.points as point, index (index)}
      <div class="point" class:mine={point.byHand} class:sub={follows(section, index)}>
        <p class="selectable">{point.text}</p>
        {#if point.at !== undefined}
          <PlayAtButton at={point.at} key="p{point.at}·{point.text}" {panel} />
        {/if}
      </div>
    {/each}
  {/each}
  {#if summary.untouchedGoals.length > 0}
    <h3 class="label untouched">{t("UNTOUCHED GOALS")}</h3>
    {#each summary.untouchedGoals as goal (goal)}
      <p class="goal">{goal}</p>
    {/each}
  {/if}
  {#if links}
    <p class="links">
      {#if panel.hasTranscript}
        <LinkText text={t("Open transcript")} act={() => tell("open.meeting", { folder: panel.folder })} />
      {/if}
      <LinkText text={t("Open folder")} act={() => tell("open.folder", { folder: panel.folder })} />
    </p>
  {/if}
</section>

<style>
  .legend {
    display: flex;
    gap: 14px;
    padding-bottom: 6px;
    color: var(--secondary);
    font-size: 12px;
  }

  .legend span {
    display: inline-flex;
    align-items: center;
    gap: 5px;
  }

  i {
    width: 9px;
    height: 9px;
    border-radius: 3px;
    background: var(--secondary);
  }

  i.mine {
    background: var(--ink);
  }

  h3 {
    padding: 10px 0 3px;
  }

  .untouched {
    padding-top: 12px;
    color: var(--pink-text);
  }

  .point {
    display: flex;
    align-items: baseline;
    gap: 4px;
    padding: 4.5px 0;
    color: var(--secondary);
  }

  .point p {
    flex: 1;
    min-width: 0;
    overflow-wrap: anywhere;
  }

  .point.mine {
    color: var(--ink);
    font-weight: 550;
  }

  .point.sub {
    padding-left: 14px;
  }

  .goal {
    position: relative;
    padding: 3px 0 3px 13px;
  }

  .goal::before {
    position: absolute;
    top: calc(3px + 0.65em - 2.5px);
    left: 0;
    width: 5px;
    height: 5px;
    border-radius: 50%;
    background: var(--pink);
    content: "";
  }

  .links {
    display: flex;
    gap: 16px;
    padding-top: 14px;
  }
</style>
