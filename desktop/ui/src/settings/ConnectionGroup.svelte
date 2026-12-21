<script lang="ts">
  import { Zap } from "lucide";
  import { t } from "../lib/l10n";
  import type { Model } from "../lib/settings";
  import { DONE, WARNING } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Field from "./Field.svelte";
  import Group from "./Group.svelte";
  import Row from "./Row.svelte";
  import { settings } from "./settings.svelte";

  let { model }: { model: Model } = $props();
  const anthropic = $derived(model.provider === "anthropic");
  const endpoint = $derived(anthropic ? model.anthropic : model.compatible);
  const provider = $derived(anthropic ? "anthropic" : "openai-compatible");
  const address = $derived(anthropic ? "llm.anthropic.base_url" : "llm.openai_compatible.base_url");
  const key = $derived.by(() => {
    if (endpoint.hasKey) return t("Saved in the password store of the system");
    return endpoint.needsKey
      ? t("Needed. It is kept in the password store of the system, never in a file")
      : t("Optional for local servers");
  });
  const trial = $derived.by(() => {
    if (!settings.trial) return t("Sends a tiny message to the model and measures the answer");
    return settings.trial.works
      ? t("It works · answered in %@ s", settings.trial.seconds.toFixed(1))
      : t("It does not work: %@", settings.trial.detail);
  });
</script>

<Group title={t("Connection")}>
  {#if model.provider === "claude-code"}
    <Row
      title={model.claude.found ? t("Claude Code found") : t("Claude Code not found")}
      subtitle={model.claude.path ??
        t("Install Claude Code and sign in; Tácito looks for the claude command.")}
    >
      <span class:found={model.claude.found}>
        <Icon icon={model.claude.found ? DONE : WARNING} size={16} weight={2.2} />
      </span>
    </Row>
  {:else}
    <Row title={t("Server address")} subtitle={t("The base URL of the API")}>
      <Field
        label={t("Server address")}
        text={t("https://…")}
        value={endpoint.url}
        width={280}
        commit={(url) => void settings.setServer(address, url)}
      />
    </Row>
    <Row title={t("API key")} subtitle={key}>
      <div>
        <Field
          label={t("API key")}
          text={endpoint.hasKey ? "••••••••" : t("Paste the key")}
          value=""
          width={200}
          secret
          commit={(secret) => void settings.setSecret(provider, secret)}
        />
        {#if endpoint.hasKey}
          <PillButton
            text={t("Remove")}
            busy={settings.saving.has(`secret-${provider}`)}
            act={() => void settings.setSecret(provider, undefined)}
          />
        {/if}
      </div>
    </Row>
  {/if}
  <Row title={t("Try the connection")} subtitle={trial}>
    <PillButton text={t("Try")} icon={Zap} busy={settings.trying} act={() => void settings.tryModel()} />
  </Row>
</Group>

<style>
  div {
    display: flex;
    align-items: center;
    gap: 6px;
  }

  span {
    color: var(--orange);
  }

  .found {
    color: var(--green-dot);
  }
</style>
