<script lang="ts">
  import { MessageSquareText } from "lucide";
  import { joined, shortDate } from "../lib/format";
  import { t } from "../lib/l10n";
  import type { Meeting } from "../lib/meetings";
  import AvatarStack from "../parts/AvatarStack.svelte";
  import Icon from "../parts/Icon.svelte";
  import { workspace } from "./workspace.svelte";

  let { meeting, dated = false }: { meeting: Meeting; dated?: boolean } = $props();

  const when = $derived((dated && shortDate(meeting.date)) || meeting.date.slice(11, 16));
  const facts = $derived(
    joined([
      meeting.app,
      meeting.minutes !== undefined && t("%lld min", meeting.minutes),
      meeting.participants.length > 0 && t("%lld people", meeting.participants.length),
    ]),
  );
</script>

<button onclick={() => void workspace.open(meeting.folder)}>
  <span class="icon"><Icon icon={MessageSquareText} size={16} weight={1.7} /></span>
  <span class="text">
    <span class="title ellipsis">{meeting.title}</span>
    {#if meeting.snippet}
      <span class="snippet">{meeting.snippet}</span>
    {:else}
      <span class="facts ellipsis">{facts}</span>
    {/if}
  </span>
  {#if meeting.participants.length > 0}<AvatarStack names={meeting.participants} />{/if}
  <span class="when digits">{when}</span>
</button>

<style>
  button {
    display: flex;
    width: 100%;
    align-items: center;
    gap: 14px;
    padding: 9px 12px;
    border-radius: 10px;
    text-align: left;
  }

  button:hover {
    background: var(--chip);
  }

  .icon {
    display: flex;
    width: 30px;
    height: 30px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 8px;
    background: var(--chip);
    color: var(--secondary);
  }

  .text {
    display: flex;
    min-width: 0;
    flex: 1;
    flex-direction: column;
    gap: 3px;
  }

  .title {
    font-size: 14px;
    font-weight: 500;
  }

  .facts,
  .snippet,
  .when {
    color: var(--secondary);
    font-size: 12.5px;
  }

  .snippet {
    display: -webkit-box;
    overflow: hidden;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 2;
    line-clamp: 2;
  }

  .when {
    min-width: 52px;
    flex: none;
    text-align: right;
  }
</style>
