<script lang="ts">
  import { SquarePen } from "lucide";
  import { t } from "../lib/l10n";
  import EmptyState from "../parts/EmptyState.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import { workspace } from "./workspace.svelte";

  let { edit }: { edit: () => void } = $props();
  const notes = $derived(workspace.panel.notes);
</script>

<div>
  {#if notes.trim()}
    <MarkdownLines markdown={notes} size={14.5} />
  {:else}
    <EmptyState
      icon={SquarePen}
      title={t("No notes for this meeting")}
      text={t("Your notes go in ink; the AI never changes them.")}
      button={{ text: t("Write notes"), act: edit }}
    />
  {/if}
</div>

<style>
  div {
    height: 100%;
    overflow-y: auto;
    padding: 24px max(40px, calc(50% - 410px));
  }

  div > :global(*) {
    padding-right: 0;
    padding-left: 0;
  }
</style>
