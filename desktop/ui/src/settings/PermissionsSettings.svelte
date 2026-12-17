<script lang="ts">
  import { CircleHelp, CircleX } from "lucide";
  import { call, reason } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { flag } from "../lib/read";
  import { DONE } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import { readChecks } from "./checks";
  import Group from "./Group.svelte";
  import Heading from "./Heading.svelte";
  import { pageTitle, settings } from "./settings.svelte";

  const checks = $derived(readChecks(desktop.checks));
  const looks = $derived({
    allowed: { text: t("Ready"), icon: DONE, color: "var(--green)" },
    denied: { text: t("Not available"), icon: CircleX, color: "var(--error)" },
    undecided: { text: t("Pending"), icon: CircleHelp, color: "var(--secondary)" },
    disabled: { text: t("Disabled"), icon: undefined, color: "var(--secondary)" },
  });
  let problem = $state("");

  async function setUp(): Promise<void> {
    problem = "";
    await call("pipeline.setup").catch((failure: unknown) => (problem = reason(failure)));
    await settings.load();
  }
</script>

<Heading
  title={pageTitle("permissions")}
  subtitle={t("What Tácito needs from the system. Everything stays on this computer.")}
/>
{#if problem}<Problem text={problem} />{/if}
<Group>
  {#each checks as check (check.id)}
    {@const look = looks[check.state]}
    <div class="check">
      <span class="icon"><Icon icon={check.icon} size={17} weight={1.7} /></span>
      <p>
        {check.name}
        <small class="selectable" class:note={check.note}>{check.note ?? check.purpose}</small>
      </p>
      <span class="state" style:color={look.color}>
        {#if look.icon}<Icon icon={look.icon} size={14} />{/if}
        {look.text}
      </span>
      {#if check.id === "pipeline" && check.state !== "allowed"}
        <PillButton
          text={flag(desktop.raw["setting_up"]) ? t("Preparing…") : t("Set it up")}
          look="filled"
          busy={flag(desktop.raw["setting_up"])}
          act={() => void setUp()}
        />
      {:else if check.id === "calendar" && check.state !== "allowed"}
        <PillButton text={t("Open Settings")} act={() => settings.show("recording")} />
      {/if}
    </div>
  {/each}
</Group>

<style>
  .check {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 14px;
  }

  .icon {
    color: var(--secondary);
  }

  p {
    min-width: 0;
    flex: 1;
    font-size: 13px;
  }

  small {
    display: block;
    padding-top: 2px;
    color: var(--secondary);
    font-size: 12px;
    overflow-wrap: anywhere;
  }

  .note {
    color: var(--warning);
  }

  .state {
    display: inline-flex;
    flex: none;
    align-items: center;
    gap: 5px;
    font-size: 12px;
  }
</style>
