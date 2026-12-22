<script lang="ts">
  import { t } from "../lib/l10n";
  import type { ConfigField } from "../lib/plugins";
  import PillButton from "../parts/PillButton.svelte";
  import Field from "../settings/Field.svelte";
  import Row from "../settings/Row.svelte";
  import { plugins } from "./plugins.svelte";

  let { plugin, field }: { plugin: string; field: ConfigField } = $props();
  let sure = $state(false);
  const saved = $derived(field.sensitive && field.set);

  function save(value: string | undefined): void {
    sure = false;
    if (value !== "") void plugins.configure(plugin, field.key, value);
  }

  function remove(): void {
    if (field.sensitive && !sure) sure = true;
    else save(undefined);
  }
</script>

<Row title={field.title} subtitle={field.description || undefined}>
  <div>
    <Field
      label={field.title}
      text={saved ? t("Saved") : ""}
      value={field.value}
      width={200}
      secret={field.sensitive}
      commit={save}
    />
    {#if field.set}
      <PillButton text={sure ? t("Delete?") : t("Delete")} look={sure ? "filled" : "outline"} act={remove} />
    {/if}
  </div>
</Row>

<style>
  div {
    display: flex;
    align-items: center;
    gap: 6px;
  }
</style>
