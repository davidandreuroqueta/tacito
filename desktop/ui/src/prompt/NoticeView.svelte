<script lang="ts">
  import { closeWindow, tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { type Fields, flag } from "../lib/read";
  import NoticeFrame from "./NoticeFrame.svelte";
  import PromptButton from "./PromptButton.svelte";

  let { notice }: { notice: Fields } = $props();
  const SHOWN_MS = 8000;
  let held = $state(false);

  $effect(() => {
    if (!notice["id"] || held) return;
    const close = setTimeout(closeWindow, SHOWN_MS);
    return () => clearTimeout(close);
  });

  function open(): void {
    tell("notice.answer", { id: notice["id"], action: "open" });
    closeWindow();
  }
</script>

<NoticeFrame {notice} bind:held>
  <footer>
    <PromptButton text={t("Close")} act={closeWindow} />
    {#if flag(notice["opens"])}<PromptButton text={t("Open")} act={open} />{/if}
  </footer>
</NoticeFrame>

<style>
  footer {
    display: flex;
    justify-content: flex-end;
    gap: 6px;
    padding-top: 8px;
  }
</style>
