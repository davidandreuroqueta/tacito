<script lang="ts">
  import { ArrowDown, BookOpen, Folder, Hammer } from "lucide";
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import type { Plugin } from "../lib/plugins";
  import Icon from "../parts/Icon.svelte";
  import NoticeBanner from "../parts/NoticeBanner.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Heading from "../settings/Heading.svelte";
  import Segments from "../settings/Segments.svelte";
  import { pageTitle } from "../settings/settings.svelte";
  import PluginBadge from "./PluginBadge.svelte";
  import { plugins } from "./plugins.svelte";
  import PluginStatus from "./PluginStatus.svelte";
  import PluginTile from "./PluginTile.svelte";

  type Filter = "all" | "installed" | "bundled" | "custom";
  const GUIDE = "https://github.com/davidandreuroqueta/tacito/blob/main/docs/plugins.md";
  const keeps: Record<Filter, (plugin: Plugin) => boolean> = {
    all: () => true,
    installed: (plugin) => plugin.installed !== undefined,
    bundled: (plugin) => plugin.display.bundled,
    custom: (plugin) => !plugin.display.bundled,
  };
  let filter = $state<Filter>("all");
  const shown = $derived(plugins.all.filter(keeps[filter]));
  const folder = $derived(String(desktop.raw["plugins_folder"] ?? ""));
  const filters = $derived([
    { value: "all" as const, text: t("All") },
    { value: "installed" as const, text: t("Installed") },
    { value: "bundled" as const, text: t("From Tácito") },
    { value: "custom" as const, text: t("Custom") },
  ]);
  const problems = $derived([plugins.readError, plugins.catalogError, plugins.changeError].filter(Boolean));

  void plugins.readCatalog();

  function dismiss(): void {
    plugins.readError = "";
    plugins.catalogError = "";
    plugins.changeError = "";
  }
</script>

<Heading
  title={pageTitle("plugins")}
  subtitle={t(
    "Plugins extend Tácito: they send tasks, write notes or show cards while you record. Nothing runs until you approve it.",
  )}
/>
{#each problems as problem (problem)}<NoticeBanner text={problem} {dismiss} />{/each}
{#if !plugins.hasKit}
  <p class="broken">{t("The MCP SDK is missing: set up the pipeline again in Settings › Permissions")}</p>
{/if}
<Segments
  text={pageTitle("plugins")}
  width={420}
  value={filter}
  choices={filters}
  choose={(chosen) => (filter = chosen)}
/>
<div class="grid">
  {#each shown as plugin (plugin.name)}
    <article>
      <button class="open" aria-label={plugin.display.name} onclick={() => (plugins.opened = plugin.name)}
      ></button>
      <header>
        <PluginTile display={plugin.display} />
        <div>
          <h3>
            <span class="ellipsis">{plugin.display.name}</span>
            <PluginBadge bundled={plugin.display.bundled} />
          </h3>
          <p>{plugin.display.summary}</p>
        </div>
      </header>
      <footer>
        <PluginStatus {plugin} />
        {#if !plugin.installed}
          <PillButton
            text={t("Install")}
            icon={ArrowDown}
            look="filled"
            busy={plugins.busy.includes(plugin.name)}
            act={() => plugins.install(plugin.name)}
          />
        {/if}
      </footer>
    </article>
  {/each}
  {#if filter === "all" || filter === "custom"}
    <article class="own">
      <header>
        <span class="hammer"><Icon icon={Hammer} size={19} weight={1.6} /></span>
        <h3>{t("Make your own")}</h3>
      </header>
      <p>
        {t(
          "A folder with a plugin.json in %@: an MCP server or a command, and the events it listens to.",
          folder,
        )}
      </p>
      <footer>
        <PillButton text={t("Open the folder")} icon={Folder} act={() => tell("open.plugins")} />
        <PillButton text={t("Guide")} icon={BookOpen} act={() => tell("open.url", { url: GUIDE })} />
      </footer>
    </article>
  {/if}
</div>
{#each plugins.broken as broken (broken.folder)}
  <p class="broken selectable">
    {t("Invalid plugin %@: %@", broken.folder.split(/[\\/]/).at(-1) ?? "", broken.error)}
  </p>
{/each}

<style>
  .grid {
    display: grid;
    gap: 12px;
    grid-template-columns: 1fr 1fr;
  }

  article {
    position: relative;
    display: flex;
    min-width: 0;
    min-height: 128px;
    flex-direction: column;
    gap: 10px;
    padding: 13px;
    border: 1px solid var(--hairline);
    border-radius: 14px;
    background: var(--card);
  }

  article:not(.own):hover {
    border-color: color-mix(in srgb, var(--ink) 25%, transparent);
  }

  .open {
    position: absolute;
    border-radius: 14px;
    inset: 0;
  }

  header {
    display: flex;
    align-items: flex-start;
    gap: 12px;
  }

  header div {
    min-width: 0;
  }

  h3 {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 14px;
    font-weight: 550;
  }

  p {
    color: var(--secondary);
    font-size: 12.5px;
  }

  header p {
    display: -webkit-box;
    overflow: hidden;
    padding-top: 4px;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 2;
    line-clamp: 2;
  }

  footer {
    display: flex;
    min-height: 16px;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
  }

  footer :global(button) {
    position: relative;
  }

  .own {
    border-style: dashed;
    background: color-mix(in srgb, var(--card) 60%, transparent);
  }

  .own header {
    align-items: center;
    gap: 10px;
  }

  .own footer {
    justify-content: flex-start;
  }

  .hammer {
    display: flex;
    width: 44px;
    height: 44px;
    align-items: center;
    justify-content: center;
    border: 1px dashed var(--hairline);
    border-radius: 10px;
    color: var(--secondary);
  }

  .broken {
    color: var(--pink-text);
    font-size: 12px;
  }
</style>
