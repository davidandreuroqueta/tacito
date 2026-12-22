<script lang="ts">
  import { ArrowDown, ChevronLeft, Folder, Globe, Pause, ShieldCheck, Trash2 } from "lucide";
  import { tell } from "../lib/bridge";
  import { joined } from "../lib/format";
  import { t } from "../lib/l10n";
  import { type Plugin, eventText, readmeBody, scopeText, version } from "../lib/plugins";
  import Icon from "../parts/Icon.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import NoticeBanner from "../parts/NoticeBanner.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import Group from "../settings/Group.svelte";
  import { pageTitle } from "../settings/settings.svelte";
  import ConfigRow from "./ConfigRow.svelte";
  import PluginApproval from "./PluginApproval.svelte";
  import PluginBadge from "./PluginBadge.svelte";
  import PluginRemoval from "./PluginRemoval.svelte";
  import { plugins } from "./plugins.svelte";
  import PluginStatus from "./PluginStatus.svelte";
  import PluginTile from "./PluginTile.svelte";
  import { eventIcon, scopeIcon } from "./symbols";

  let { plugin }: { plugin: Plugin | undefined } = $props();
  const display = $derived(plugin?.display);
  const installed = $derived(plugin?.installed);
  const busy = $derived(plugin !== undefined && plugins.busy.includes(plugin.name));
  const readme = $derived(readmeBody(display?.readme));
</script>

<button class="back" onclick={() => plugins.close()}>
  <Icon icon={ChevronLeft} size={15} />
  {pageTitle("plugins")}
</button>
{#if plugins.changeError}
  <NoticeBanner text={plugins.changeError} dismiss={() => (plugins.changeError = "")} />
{/if}
{#if plugin && display}
  <header>
    <PluginTile {display} size={64} />
    <div>
      <h1>{display.name} <PluginBadge {display} /></h1>
      <p>{joined([version(plugin), display.author, display.category])}</p>
      <PluginStatus {plugin} />
      <p class="actions">
        {#if !installed}
          <PillButton
            text={t("Install")}
            icon={ArrowDown}
            look="filled"
            {busy}
            act={() => plugins.install(plugin.name)}
          />
        {:else}
          {#if installed.status === "enabled"}
            <PillButton text={t("Turn off")} icon={Pause} {busy} act={() => plugins.disable(plugin.name)} />
          {:else}
            <PillButton
              text={t("Review and turn on")}
              icon={ShieldCheck}
              look="filled"
              act={() => (plugins.reviewing = plugin.name)}
            />
          {/if}
          {#if display.bundled || display.modified}
            <PillButton
              text={t("Uninstall")}
              icon={Trash2}
              {busy}
              act={() => (plugins.removing = plugin.name)}
            />
          {/if}
          {#if !display.bundled && display.folder}
            <PillButton
              text={t("Show in the file manager")}
              icon={Folder}
              act={() => plugins.openFolder(display.folder ?? "")}
            />
          {/if}
        {/if}
        {#if display.homepage}
          <PillButton
            text={t("Website")}
            icon={Globe}
            act={() => tell("open.url", { url: display.homepage })}
          />
        {/if}
      </p>
    </div>
  </header>
  {#if installed && plugins.removing === plugin.name}<PluginRemoval {plugin} />{/if}
  {#if installed && plugins.reviewing === plugin.name}
    <PluginApproval name={plugin.name} {installed} />
  {/if}
  {#if installed?.lastError}
    <Problem text={t("Last error (%@): %@", installed.lastError.event, installed.lastError.error)} />
  {/if}
  {#if plugin.description}<p class="about selectable">{plugin.description}</p>{/if}
  {#if plugin.scopes.length > 0}
    <Group
      title={t("What it can see")}
      footer={t("A plugin runs as your user, without a sandbox. Install only what you trust.")}
    >
      {#each plugin.scopes as scope (scope)}
        <p class="line"><span><Icon icon={scopeIcon(scope)} size={15} /></span> {scopeText(scope)}</p>
      {/each}
    </Group>
  {/if}
  {#if plugin.events.length > 0}
    <Group title={t("When it acts")}>
      {#each plugin.events as event (event)}
        <p class="line"><span><Icon icon={eventIcon(event)} size={15} /></span> {eventText(event)}</p>
      {/each}
    </Group>
  {/if}
  {#if installed && installed.fields.length > 0}
    <Group title={t("Configuration")}>
      {#each installed.fields as field (field.key)}<ConfigRow plugin={plugin.name} {field} />{/each}
    </Group>
  {/if}
  {#if readme}
    <Group title={t("How it works")}>
      <div class="readme"><MarkdownLines markdown={readme} size={13} /></div>
    </Group>
  {/if}
{/if}

<style>
  .back {
    display: inline-flex;
    align-items: center;
    align-self: flex-start;
    gap: 4px;
    color: var(--secondary);
    font-size: 13px;
  }

  .back:hover {
    color: var(--ink);
  }

  header {
    display: flex;
    gap: 16px;
  }

  h1 {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 22px;
    font-weight: 550;
    letter-spacing: -0.042em;
  }

  header p {
    padding: 6px 0;
    color: var(--secondary);
    font-size: 12.5px;
  }

  header .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    padding: 10px 0 0;
    color: var(--ink);
  }

  .about {
    font-size: 14px;
  }

  .line {
    --inset: 44px;

    display: flex;
    align-items: center;
    gap: 13px;
    padding: 10px 14px;
    font-size: 13.5px;
  }

  .line span {
    color: var(--secondary);
  }

  .readme {
    padding: 14px;
  }
</style>
