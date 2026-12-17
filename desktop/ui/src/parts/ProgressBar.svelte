<script lang="ts">
  import { t } from "../lib/l10n";

  let { value }: { value: number } = $props();
  const percentage = $derived(Math.round(Math.min(1, Math.max(0, value)) * 100));
</script>

<div
  role="progressbar"
  aria-label={t("Event time")}
  aria-valuenow={percentage}
  aria-valuemin="0"
  aria-valuemax="100"
>
  <span style:width="{percentage}%"></span>
</div>

<style>
  div {
    height: 3px;
    overflow: hidden;
    border-radius: 2px;
    background: rgb(var(--shade) / 9%);
  }

  span {
    display: block;
    height: 100%;
    border-radius: 2px;
    background: linear-gradient(to right, var(--pink), var(--pulse-to));
  }
</style>
