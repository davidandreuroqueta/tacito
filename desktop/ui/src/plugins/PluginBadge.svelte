<script lang="ts">
  import { t } from "../lib/l10n";

  let { bundled }: { bundled: boolean } = $props();
</script>

<span class:bundled>{bundled ? t("From Tácito") : t("Custom")}</span>

<style>
  span {
    display: inline-flex;
    height: 18px;
    flex: none;
    align-items: center;
    padding: 0 7px;
    border-radius: 9px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 10.5px;
    font-weight: 500;
  }

  .bundled {
    color: var(--ink);
  }
</style>
