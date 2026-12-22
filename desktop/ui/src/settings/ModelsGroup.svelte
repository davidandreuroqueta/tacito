<script lang="ts">
  import { List } from "lucide";
  import { t } from "../lib/l10n";
  import { type Model, ROLES, roleDetail, roleTitle } from "../lib/settings";
  import Menu from "../parts/Menu.svelte";
  import Field from "./Field.svelte";
  import Group from "./Group.svelte";
  import Row from "./Row.svelte";
  import { settings } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  let { model }: { model: Model } = $props();
  let perJob = $derived(ROLES.some((role) => model.chosen[role]));
  const current = $derived(model.effective["summary"]);
  const now = $derived(
    current ? t("Now: %@", current) : t("Choose a model: this provider has no default one"),
  );
  const note = $derived.by(() => {
    if (settings.listing) return t("Looking for models…");
    return settings.models?.error && t("I could not list them: %@", settings.models.error);
  });
  const choices = $derived([
    ...(settings.models?.names ?? []).map((name) => ({ text: name, act: () => choose("default", name) })),
    { text: t("Look for models"), act: () => void settings.listModels() },
  ]);

  function choose(role: string, name: string): void {
    void settings.set(`llm.models.${role}`, name || null);
  }
</script>

<Group
  title={t("Models")}
  footer={model.provider === "claude-code"
    ? t("With Claude Code, use haiku for the cheapest and fastest answers, sonnet or opus for better ones.")
    : undefined}
>
  <Row title={t("Model for everything")} subtitle={model.chosen["default"] ? undefined : now}>
    <div>
      <Field
        label={t("Model for everything")}
        text={current}
        value={model.chosen["default"] ?? ""}
        width={200}
        commit={(name) => choose("default", name)}
      />
      <Menu
        icon={List}
        help={t("Models that this provider offers")}
        {note}
        {choices}
        opened={() => !settings.models && void settings.listModels()}
      />
    </div>
  </Row>
  <ToggleRow title={t("A different model per job")} on={perJob} set={(on) => (perJob = on)} />
  {#if perJob}
    {#each ROLES as role (role)}
      <Row title={roleTitle(role)} subtitle={roleDetail(role)}>
        <Field
          label={roleTitle(role)}
          text={model.effective[role]}
          value={model.chosen[role] ?? ""}
          width={200}
          commit={(name) => choose(role, name)}
        />
      </Row>
    {/each}
  {/if}
</Group>

<style>
  div {
    display: flex;
    align-items: center;
    gap: 2px;
  }
</style>
