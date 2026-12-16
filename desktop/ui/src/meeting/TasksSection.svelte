<script lang="ts">
  import { taskKey } from "../lib/actions";
  import { tell } from "../lib/bridge";
  import { joined, shortDate } from "../lib/format";
  import { t } from "../lib/l10n";
  import { type MeetingSummary, type MeetingTask, openCount, pendingIds } from "../lib/summary";
  import Bars from "../parts/Bars.svelte";
  import Checkbox from "../parts/Checkbox.svelte";
  import LinkText from "../parts/LinkText.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";
  import type { MeetingPanel } from "./panel.svelte";
  import PlayAtButton from "./PlayAtButton.svelte";

  let { panel, summary }: { panel: MeetingPanel; summary: MeetingSummary } = $props();

  const sent = (task: MeetingTask) =>
    Object.entries(task.links).sort(([first], [second]) => first.localeCompare(second));
  const unsent = (task: MeetingTask) =>
    task.done ? [] : panel.taskActions.filter((action) => !task.links[action.plugin]);
  const isSending = (key: string, id: number) => panel.isBusy(key) || panel.isBusy(`${key}-${id}`);
</script>

<section>
  <SectionTitle
    title={t("Tasks")}
    meta={summary.tasks.length === 0 ? t("none") : t("%lld open", openCount(summary))}
  >
    {#each panel.taskActions as action (taskKey(action))}
      {@const ids = pendingIds(summary, action.plugin)}
      {#if ids.length > 0}
        {#if panel.isBusy(taskKey(action))}
          <Bars height={11} width={2} />
        {:else}
          <LinkText text={t("All to %@", action.label)} act={() => void panel.sendTasks(action, ids)} />
        {/if}
      {/if}
    {/each}
  </SectionTitle>
  <ul>
    {#each summary.tasks as task (task.id)}
      <li>
        <span class="box">
          <Checkbox
            checked={task.done}
            help={t("Task done")}
            disabled={panel.isBusy(`task-${task.id}`)}
            act={() => void panel.markTask(task.id, !task.done)}
          />
        </span>
        <div>
          <p class="selectable" class:done={task.done}>{task.text}</p>
          <p class="details">
            <span class="ellipsis">
              {joined([task.owner ?? t("No owner"), shortDate(task.due) ?? t("no date")])}
            </span>
            {#if task.at !== undefined}<PlayAtButton at={task.at} key="t{task.id}" {panel} />{/if}
            <span class="space"></span>
            {#each sent(task) as [plugin, link] (plugin)}
              {#if link.url}
                <LinkText text={link.ref} act={() => tell("open.url", { url: link.url })} />
              {:else}
                <b>{link.ref}</b>
              {/if}
            {/each}
            {#each unsent(task) as action (taskKey(action))}
              {#if isSending(taskKey(action), task.id)}
                <Bars height={11} width={2} />
              {:else}
                <LinkText
                  text={t("To %@", action.label)}
                  act={() => void panel.sendTasks(action, [task.id])}
                />
              {/if}
            {/each}
          </p>
        </div>
      </li>
    {/each}
  </ul>
</section>

<style>
  li {
    display: flex;
    gap: 9px;
    padding: 6px 0;
  }

  .box {
    padding-top: 1px;
  }

  div {
    flex: 1;
    min-width: 0;
  }

  .done {
    color: var(--secondary);
    text-decoration: line-through;
  }

  .details {
    display: flex;
    min-height: 22px;
    align-items: center;
    gap: 8px;
    padding-top: 3px;
    color: var(--secondary);
    font-size: 12px;
  }

  .space {
    flex: 1;
  }

  b {
    font-weight: 600;
  }
</style>
