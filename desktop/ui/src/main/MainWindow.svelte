<script lang="ts">
  import { onMount } from "svelte";
  import { slide } from "svelte/transition";
  import AssistantPanel from "../assistant/AssistantPanel.svelte";
  import ConnectPage from "../connect/ConnectPage.svelte";
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { lasting } from "../lib/motion";
  import { flag } from "../lib/read";
  import NoticeBanner from "../parts/NoticeBanner.svelte";
  import Page from "../parts/Page.svelte";
  import PeopleView from "../people/PeopleView.svelte";
  import SettingsView from "../settings/SettingsView.svelte";
  import DictionaryView from "./DictionaryView.svelte";
  import HomeView from "./HomeView.svelte";
  import MeetingDetail from "./MeetingDetail.svelte";
  import MeetingsPage from "./MeetingsPage.svelte";
  import { sectionTitle } from "./sections";
  import Sidebar from "./Sidebar.svelte";
  import TopBar from "./TopBar.svelte";
  import { workspace } from "./workspace.svelte";

  let bar = $state<TopBar>();

  onMount(() => workspace.follow());
  $effect(() => workspace.arrive(desktop.opened));
  $effect(() => {
    if (flag(desktop.opened["search"])) bar?.focusSearch();
  });

  function shortcuts(event: KeyboardEvent): void {
    if (!event.ctrlKey || event.altKey) return;
    const actions: Record<string, () => void> = {
      k: () => bar?.focusSearch(),
      f: () => bar?.focusSearch(),
      j: () => workspace.toggleAssistant(),
      n: () => tell("notes.new"),
      ",": () => workspace.openSettings("general"),
      ".": () => desktop.recording && tell("record.stop"),
    };
    const act = actions[event.key.toLowerCase()];
    if (!act) return;
    event.preventDefault();
    act();
  }
</script>

<svelte:head><title>Tácito</title></svelte:head>
<svelte:window onkeydown={shortcuts} />

<div class="window">
  <Sidebar />
  <div class="workspace">
    <TopBar bind:this={bar} />
    <div class="row">
      <main>
        {#if desktop.error}
          <div class="error" transition:slide={{ duration: lasting(180) }}>
            <NoticeBanner text={desktop.error} dismiss={() => tell("error.dismiss")} />
          </div>
        {/if}
        <div class="content">
          {#if workspace.section === "home"}
            <HomeView />
          {:else if workspace.section === "meetings"}
            {#if workspace.opened}<MeetingDetail />{:else}<MeetingsPage />{/if}
          {:else if workspace.section === "people"}
            <Page title={sectionTitle("people")} subtitle={t("Voices and profiles stay on this computer")}>
              <PeopleView />
            </Page>
          {:else if workspace.section === "dictionary"}
            <DictionaryView />
          {:else if workspace.section === "connect"}
            <ConnectPage />
          {:else}
            <SettingsView />
          {/if}
        </div>
      </main>
      {#if workspace.assistantOpen}<AssistantPanel />{/if}
    </div>
  </div>
</div>

<style>
  .window {
    display: flex;
    height: 100%;
    background: var(--sidebar);
  }

  .workspace {
    display: flex;
    min-width: 0;
    flex: 1;
    flex-direction: column;
    overflow: hidden;
    border: 1px solid var(--hairline);
    border-radius: 12px;
    margin: 10px 10px 10px 0;
    background: var(--card);
    box-shadow: 0 1px 6px rgb(0 0 0 / 4%);
  }

  .row {
    display: flex;
    min-height: 0;
    flex: 1;
  }

  main {
    display: flex;
    min-width: 0;
    flex: 1;
    flex-direction: column;
  }

  .content {
    min-height: 0;
    flex: 1;
  }

  .error {
    padding: 14px 28px 0;
  }
</style>
