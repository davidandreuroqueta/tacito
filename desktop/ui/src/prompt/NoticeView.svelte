<script lang="ts">
  import { closeWindow, tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { type Fields, flag } from "../lib/read";
  import NoticeFrame from "./NoticeFrame.svelte";
  import PromptButton from "./PromptButton.svelte";

  let { notice }: { notice: Fields } = $props();
  const SHOWN_MS = 8000;

  $effect(() => {
    if (!notice["id"]) return;
    const close = setTimeout(closeWindow, SHOWN_MS);
    return () => clearTimeout(close);
  });

  function open(): void {
    tell("notice.answer", { id: notice["id"], action: "open" });
    closeWindow();
  }
</script>

<NoticeFrame {notice}>
  {#if flag(notice["opens"])}
    <footer><PromptButton text={t("Open")} act={open} /></footer>
  {/if}
</NoticeFrame>

<style>
  footer {
    display: flex;
    justify-content: flex-end;
    padding-top: 8px;
  }
</style>
