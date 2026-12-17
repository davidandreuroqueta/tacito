<script lang="ts">
  import type { Brief } from "../lib/before";
  import { tell } from "../lib/bridge";
  import { joined, shortDate } from "../lib/format";
  import { t } from "../lib/l10n";
  import LinkText from "../parts/LinkText.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";

  let { brief }: { brief: Brief } = $props();
  const last = $derived(brief.previous[0]);
</script>

{#if brief.markdown}
  <section>
    <SectionTitle title={t("Brief")} meta={brief.ai ? t("made by the AI") : t("no AI")} />
    <MarkdownLines markdown={brief.markdown} size={13} color="var(--secondary)" />
    {#if brief.warning}<p class="note">{brief.warning}</p>{/if}
  </section>
{/if}
{#if brief.openTasks.length > 0}
  <section>
    <SectionTitle title={t("Open tasks")} meta={t("%lld with these people", brief.openTasks.length)} />
    {#each brief.openTasks.slice(0, 8) as task, index (index)}
      <div>
        <p class="selectable">{task.text}</p>
        <p class="detail ellipsis">
          {joined([task.owner && t("From %@", task.owner), shortDate(task.date), task.title])}
        </p>
      </div>
    {/each}
  </section>
{/if}
{#if last}
  <section>
    <SectionTitle title={t("Last time")} meta={shortDate(last.date) ?? last.date}>
      <LinkText text={t("Open")} act={() => tell("open.meeting", { folder: last.folder })} />
    </SectionTitle>
    {#each brief.previous.slice(0, 3) as meeting (meeting.folder)}
      <p class="previous ellipsis">{joined([`• ${meeting.title}`, shortDate(meeting.date)])}</p>
    {/each}
  </section>
{:else}
  <p class="none">{t("First meeting with these people: there is no history to tell.")}</p>
{/if}

<style>
  div {
    padding: 5px 0;
  }

  .detail {
    padding-top: 1px;
    color: var(--secondary);
    font-size: 12px;
  }

  .note {
    padding-top: 6px;
    color: var(--secondary);
    font-size: 12px;
  }

  .previous {
    padding: 2px 0;
    color: var(--secondary);
    font-size: 13px;
  }

  .none {
    color: var(--secondary);
    font-size: 12.5px;
  }
</style>
