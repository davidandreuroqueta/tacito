<script lang="ts">
  import { Trash2 } from "lucide";
  import { t } from "../lib/l10n";
  import { type Plugin, removalText } from "../lib/plugins";
  import PillButton from "../parts/PillButton.svelte";
  import { plugins } from "./plugins.svelte";

  let { plugin }: { plugin: Plugin } = $props();
</script>

<section aria-label={t("Uninstall %@?", plugin.display.name)}>
  <h2>{t("Uninstall %@?", plugin.display.name)}</h2>
  <p>{removalText(plugin)}</p>
  <footer>
    <PillButton text={t("Cancel")} act={() => (plugins.removing = undefined)} />
    <PillButton
      text={t("Uninstall")}
      icon={Trash2}
      look="filled"
      act={() => plugins.uninstall(plugin.name)}
    />
  </footer>
</section>

<style>
  section {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 15px;
    border: 1px solid var(--hairline);
    border-radius: 14px;
    background: var(--card);
  }

  h2 {
    font-size: 14px;
    font-weight: 550;
  }

  p {
    color: var(--secondary);
    font-size: 12.5px;
  }

  footer {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
  }
</style>
