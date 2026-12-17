<script lang="ts">
  import { t } from "../lib/l10n";
  import { PRESETS, roleTitle } from "../lib/settings";
  import ConnectionGroup from "./ConnectionGroup.svelte";
  import Group from "./Group.svelte";
  import Heading from "./Heading.svelte";
  import ModelsGroup from "./ModelsGroup.svelte";
  import PresetCard from "./PresetCard.svelte";
  import Row from "./Row.svelte";
  import { pageTitle, settings } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";
  import Totals from "./Totals.svelte";

  const values = $derived(settings.values);
  const usage = $derived(settings.usage);
  const subscription = $derived(values?.model.provider === "claude-code");

  void settings.readUsage();
</script>

<Heading
  title={pageTitle("ai")}
  subtitle={t(
    "Tácito uses a language model for summaries, tasks, the follow-up email, the live panel and Ask Tácito. Recording, transcribing and searching never use it.",
  )}
/>
<section>
  <h2>{t("Where it runs")}</h2>
  <div>
    {#each PRESETS as preset (preset.id)}<PresetCard {preset} />{/each}
  </div>
</section>
{#if values}
  <ConnectionGroup model={values.model} />
  <ModelsGroup model={values.model} />
{/if}
<Group
  title={t("When Tácito calls the model")}
  footer={t("Only text is sent: the transcript, your notes and your question. Never the audio.")}
>
  <ToggleRow
    title={t("Summary after every meeting")}
    subtitle={t("Off: the meeting is transcribed and indexed, but nothing is sent to a model")}
    on={values?.summary ?? true}
    set={(on) => void settings.set("summary.enabled", on)}
  />
  <ToggleRow
    title={t("Sections, tasks and email")}
    subtitle={t("The Overview tab; one more call per meeting")}
    on={values?.structured ?? true}
    set={(on) => void settings.set("summary.structured", on)}
  />
</Group>
<Group
  title={t("Usage in the last 30 days")}
  footer={subscription
    ? t(
        "With Claude Code it counts against your subscription limits; the cost is what the same calls would cost on the API.",
      )
    : t("Counted on this computer, from what each provider reports. Prompts and answers are not stored.")}
>
  {#if usage && usage.total.calls > 0}
    <Row title={t("Total")}><Totals totals={usage.total} /></Row>
    {#each usage.roles as { role, totals } (role)}
      <Row title={roleTitle(role)}><Totals {totals} /></Row>
    {/each}
  {:else}
    <Row title={t("No calls yet")} subtitle={t("They appear here as Tácito uses the model")} />
  {/if}
</Group>

<style>
  h2 {
    padding: 0 0 8px 4px;
    color: var(--secondary);
    font-size: 13px;
    font-weight: 550;
  }

  section div {
    display: grid;
    gap: 10px;
    grid-template-columns: 1fr 1fr;
  }
</style>
