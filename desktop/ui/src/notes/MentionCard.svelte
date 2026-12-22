<script lang="ts">
  import { X } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import type { Mention } from "../lib/live";
  import Card from "../parts/Card.svelte";
  import IconButton from "../parts/IconButton.svelte";

  let { mention, close }: { mention: Mention; close: () => void } = $props();
</script>

<Card>
  <header role="status">
    <i></i>
    <h2>{mention.reason === "question" ? t("You were asked") : t("You were mentioned")}</h2>
    <span class="digits">{t("min %@", duration(mention.at))}</span>
    <div><IconButton icon={X} help={t("Remove")} act={close} /></div>
  </header>
  <p class="selectable">{t("“%@”", mention.text)}</p>
</Card>

<style>
  header {
    display: flex;
    height: 18px;
    align-items: center;
    gap: 8px;
  }

  i {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--pink);
  }

  h2 {
    font-size: 14px;
    font-weight: 650;
  }

  span {
    flex: 1;
    color: var(--secondary);
    font-size: 12px;
  }

  p {
    padding-top: 6px;
    overflow-wrap: anywhere;
  }
</style>
