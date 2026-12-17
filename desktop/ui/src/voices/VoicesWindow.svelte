<script lang="ts">
  import { closeWindow, fitted } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { text } from "../lib/read";
  import NoticeBanner from "../parts/NoticeBanner.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Spinner from "../parts/Spinner.svelte";
  import Group from "../settings/Group.svelte";
  import { naming } from "./naming.svelte";
  import VoiceRow from "./VoiceRow.svelte";

  $effect(() => naming.follow());
  $effect(() => {
    const folder = text(desktop.opened["folder"]);
    if (folder) void naming.load(folder);
  });

  function close(): void {
    if (naming.playing) naming.stop();
    closeWindow();
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Escape") close();
    if (event.key === "Enter" && event.target instanceof HTMLInputElement) void naming.store();
  }
</script>

<svelte:window onkeydown={keys} />

<main {@attach fitted}>
  <header>
    <h1>{t("Voices")}</h1>
    <p class="ellipsis">{naming.title}</p>
  </header>
  {#if naming.error}
    <NoticeBanner text={naming.error} dismiss={() => (naming.error = "")} />
  {/if}
  {#if naming.voices.length > 0}
    <div class="voices">
      <Group
        footer={t(
          "Listen to each voice with ▶ and type who it is. When you save, Tácito learns these voices and recognizes them on its own in future meetings (everything stays on this computer).",
        )}
      >
        {#each naming.voices as voice (voice.id)}<VoiceRow {voice} />{/each}
      </Group>
    </div>
  {/if}
  <footer>
    <p>{naming.status}</p>
    {#if naming.saving}<Spinner size={14} />{/if}
    <PillButton text={t("Close")} act={close} />
    <PillButton
      text={t("Save names")}
      look="filled"
      disabled={!naming.canSave}
      act={() => void naming.store()}
    />
  </footer>
</main>

<style>
  main {
    display: flex;
    min-height: 260px;
    max-height: 100vh;
    flex-direction: column;
    gap: 14px;
    padding: 18px 20px 16px;
    background: var(--background);
  }

  h1 {
    font-size: 15px;
    font-weight: 650;
  }

  header p {
    padding-top: 4px;
    color: var(--secondary);
    font-size: 12px;
  }

  .voices {
    min-height: 0;
    flex: 1;
    overflow-y: auto;
  }

  footer {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: auto;
  }

  footer p {
    flex: 1;
    color: var(--secondary);
    font-size: 11px;
  }
</style>
