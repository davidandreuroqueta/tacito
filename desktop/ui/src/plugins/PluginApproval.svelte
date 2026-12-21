<script lang="ts">
  import { Check, ShieldCheck } from "lucide";
  import { t } from "../lib/l10n";
  import type { Installed } from "../lib/plugins";
  import { WARNING } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import { plugins } from "./plugins.svelte";

  let { name, installed }: { name: string; installed: Installed } = $props();
</script>

<section>
  <h2><Icon icon={ShieldCheck} size={17} /> {t("Before enabling, this is what it will do")}</h2>
  <dl class="selectable">
    {#each installed.approval as line, index (index)}
      <dt>{line.title}</dt>
      <dd class:code={line.isCode}>{line.detail}</dd>
    {/each}
  </dl>
  <div class="warning">
    <Icon icon={WARNING} size={13} weight={2.4} />
    <p>
      {t("This plugin runs as your user and can do whatever you can. Tácito does not isolate it.")}
      <small>{t("The approval covers every file of the plugin. If one changes, it asks you again.")}</small>
    </p>
  </div>
  <footer>
    <PillButton text={t("Cancel")} act={() => (plugins.reviewing = undefined)} />
    <PillButton
      text={t("Enable")}
      icon={Check}
      look="filled"
      act={() => plugins.enable(name, installed.hash)}
    />
  </footer>
</section>

<style>
  section {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 15px;
    border: 1px solid var(--hairline);
    border-radius: 14px;
    background: var(--card);
  }

  h2 {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 14px;
    font-weight: 550;
  }

  dl {
    padding: 12px;
    border-radius: 10px;
    background: var(--chip);
    font-size: 12px;
  }

  dt {
    color: var(--secondary);
  }

  dd {
    padding-top: 3px;
    overflow-wrap: anywhere;
    white-space: pre-wrap;
  }

  .code {
    font-family: ui-monospace, "SF Mono", "Cascadia Mono", "DejaVu Sans Mono", monospace;
    letter-spacing: 0;
  }

  dd + dt {
    padding-top: 10px;
  }

  .warning {
    display: flex;
    gap: 7px;
    color: var(--pink-text);
    font-size: 12.5px;
    font-weight: 550;
  }

  small {
    display: block;
    padding-top: 3px;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 400;
  }

  footer {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
  }
</style>
