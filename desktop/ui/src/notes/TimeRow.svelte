<script lang="ts">
  import { type Timing, progress, remainingText } from "../lib/before";
  import { clock } from "../lib/format";
  import { t } from "../lib/l10n";
  import ProgressBar from "../parts/ProgressBar.svelte";
  import type { Notebook } from "./notebook.svelte";

  let { notebook, timing }: { notebook: Notebook; timing: Timing } = $props();
  const panel = $derived(notebook.panel);
</script>

<div>
  <p>
    <span class="ellipsis">
      <b>{remainingText(timing, panel.now)}</b><span class="end">
        {t(" · ends at %@", clock(timing.end))}
      </span>
    </span>
    {#if panel.goalsNotice}
      <button title={t("See today's goals")} onclick={() => notebook.show("before")}>
        <i></i>{t("%lld untouched goals", panel.pendingGoals.length)}
      </button>
    {/if}
  </p>
  <ProgressBar value={progress(timing, panel.now)} />
</div>

<style>
  div {
    padding-right: 2px;
  }

  p {
    display: flex;
    min-height: 22px;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding-bottom: 8px;
    box-sizing: content-box;
    font-size: 12.5px;
  }

  b {
    font-weight: 600;
  }

  .end {
    color: var(--secondary);
    white-space: pre;
  }

  button {
    display: inline-flex;
    height: 22px;
    flex: none;
    align-items: center;
    gap: 5px;
    padding: 0 9px 0 8px;
    border-radius: 11px;
    background: var(--soft);
    color: var(--pink-text);
    font-size: 12px;
    font-weight: 600;
  }

  i {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--pink);
  }
</style>
