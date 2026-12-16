<script lang="ts">
  import { shortCount } from "../lib/assistant";
  import { t } from "../lib/l10n";
  import type { Totals } from "../lib/settings";

  let { totals }: { totals: Totals } = $props();
</script>

<p class="digits">
  <span>{t("%lld calls", totals.calls)}</span>
  {#if totals.tokens !== undefined}<span>{t("%@ tokens", shortCount(totals.tokens))}</span>{/if}
  {#if totals.cost !== undefined}<span>${totals.cost.toFixed(2)}</span>{/if}
</p>

<style>
  p {
    display: flex;
    flex: none;
    gap: 14px;
    color: var(--secondary);
    font-size: 12.5px;
  }
</style>
