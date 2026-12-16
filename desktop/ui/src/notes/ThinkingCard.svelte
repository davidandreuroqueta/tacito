<script lang="ts">
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { modeTitle } from "../lib/live";
  import Bars from "../parts/Bars.svelte";
  import Card from "../parts/Card.svelte";
  import Skeleton from "../parts/Skeleton.svelte";
  import type { Asking } from "./notebook.svelte";

  let { asking, seconds }: { asking: Asking; seconds: number } = $props();
</script>

<Card>
  <header>
    <h2>{asking.question ? t("“%@”", asking.question) : modeTitle(asking.mode)}</h2>
    <span class="digits">{t("up to %@", duration(seconds))}</span>
  </header>
  <p role="status"><Bars height={11} width={2} />{t("Thinking…")}</p>
  <Skeleton widths={[92, 78, 55]} />
  <footer>{t("Usually takes less than 30 s")}</footer>
</Card>

<style>
  header {
    display: flex;
    align-items: baseline;
    gap: 8px;
  }

  h2 {
    font-size: 14px;
    font-weight: 600;
  }

  span {
    flex: none;
    color: var(--secondary);
    font-size: 12px;
  }

  p {
    display: flex;
    align-items: center;
    gap: 9px;
    padding-top: 10px;
    font-size: 13px;
    font-weight: 600;
  }

  footer {
    padding-top: 8px;
    border-top: 1px solid var(--border);
    margin-top: 14px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
