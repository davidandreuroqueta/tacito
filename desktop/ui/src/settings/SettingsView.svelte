<script lang="ts">
  import { RECORD } from "../parts/shapes";
  import { AudioLines, Puzzle, Settings, ShieldCheck, Sparkles } from "lucide";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import NavigationItem from "../main/NavigationItem.svelte";
  import Dot from "../parts/Dot.svelte";
  import NoticeBanner from "../parts/NoticeBanner.svelte";
  import PluginDetail from "../plugins/PluginDetail.svelte";
  import PluginGallery from "../plugins/PluginGallery.svelte";
  import { plugins } from "../plugins/plugins.svelte";
  import AISettings from "./AISettings.svelte";
  import GeneralSettings from "./GeneralSettings.svelte";
  import { needsAttention } from "./checks";
  import PermissionsSettings from "./PermissionsSettings.svelte";
  import RecordingSettings from "./RecordingSettings.svelte";
  import { PAGES, type Page, pageTitle, settings } from "./settings.svelte";
  import TranscriptionSettings from "./TranscriptionSettings.svelte";

  const icons = {
    general: Settings,
    recording: RECORD,
    transcription: AudioLines,
    ai: Sparkles,
    plugins: Puzzle,
    permissions: ShieldCheck,
  };
  const missing = $derived(needsAttention(desktop.checks));

  void settings.load();
  void plugins.refresh();

  function go(page: Page): void {
    plugins.opened = undefined;
    settings.show(page);
  }
</script>

<div class="settings">
  <nav>
    <h2>{t("Settings")}</h2>
    {#each PAGES as page (page)}
      <NavigationItem
        text={pageTitle(page)}
        icon={icons[page]}
        selected={settings.page === page}
        act={() => go(page)}
      >
        {#if page === "permissions" && missing}<Dot color="var(--pink)" size={6} />{/if}
      </NavigationItem>
    {/each}
  </nav>
  <div class="scroll">
    <div class="page">
      {#if settings.error}
        <NoticeBanner text={settings.error} dismiss={() => (settings.error = "")} />
      {/if}
      {#if settings.page === "general"}
        <GeneralSettings />
      {:else if settings.page === "recording"}
        <RecordingSettings />
      {:else if settings.page === "transcription"}
        <TranscriptionSettings />
      {:else if settings.page === "ai"}
        <AISettings />
      {:else if settings.page === "permissions"}
        <PermissionsSettings />
      {:else if plugins.opened}
        <PluginDetail plugin={plugins.current} />
      {:else}
        <PluginGallery />
      {/if}
    </div>
  </div>
</div>

<style>
  .settings {
    display: flex;
    height: 100%;
  }

  nav {
    display: flex;
    width: 220px;
    flex: none;
    flex-direction: column;
    gap: 2px;
    padding: 0 10px;
    border-right: 1px solid var(--hairline);
  }

  h2 {
    padding: 22px 10px 12px;
    font-size: 15px;
    font-weight: 650;
  }

  .scroll {
    min-width: 0;
    flex: 1;
    overflow-y: scroll;
    padding-left: var(--gutter);
    background: color-mix(in srgb, var(--sidebar) 45%, var(--card));
  }

  .page {
    display: flex;
    max-width: 774px;
    flex-direction: column;
    gap: 22px;
    padding: 30px calc(36px - var(--gutter)) 40px;
    margin: 0 auto;
  }
</style>
