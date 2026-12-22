<script lang="ts">
  import { fitted } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import FinishedView from "./FinishedView.svelte";
  import NoticeView from "./NoticeView.svelte";
  import QuestionView from "./QuestionView.svelte";
</script>

<main {@attach fitted}>
  {#if desktop.opened["kind"] === "finished"}
    <FinishedView notice={desktop.opened} />
  {:else if desktop.opened["kind"] === "notice"}
    <NoticeView notice={desktop.opened} />
  {:else if desktop.question}
    <QuestionView question={desktop.question} />
  {/if}
</main>

<style>
  main {
    overflow: hidden;
    border: 1px solid var(--border);
    border-radius: calc(14px * var(--corners, 1));
    background: var(--background);
  }
</style>
