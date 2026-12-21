<script lang="ts">
  import { AudioLines } from "lucide";
  import { closeWindow, tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { type Fields, flag, text } from "../lib/read";
  import Icon from "../parts/Icon.svelte";
  import PromptButton from "./PromptButton.svelte";

  let { notice }: { notice: Fields } = $props();
  const SHOWN_MS = 8000;
  let hovered = $state(false);
  let focused = $state(false);

  $effect(() => {
    if (!notice["id"] || hovered || focused) return;
    const close = setTimeout(closeWindow, SHOWN_MS);
    return () => clearTimeout(close);
  });

  function open(): void {
    tell("notice.open", { id: notice["id"] });
    closeWindow();
  }
</script>

<section
  role="status"
  onpointerenter={() => (hovered = true)}
  onpointerleave={() => (hovered = false)}
  onfocusin={() => (focused = true)}
  onfocusout={() => (focused = false)}
>
  <span><Icon icon={AudioLines} size={26} /></span>
  <div>
    <h1 class="ellipsis">{text(notice["title"])}</h1>
    <p class="selectable">{text(notice["body"])}</p>
    <footer>
      <PromptButton text={t("Close")} act={closeWindow} />
      {#if flag(notice["opens"])}<PromptButton text={t("Open")} act={open} />{/if}
    </footer>
  </div>
</section>

<style>
  section {
    display: flex;
    gap: 12px;
    padding: 16px 14px 14px;
  }

  span {
    flex: none;
    color: var(--pink);
  }

  div {
    min-width: 0;
    flex: 1;
  }

  h1 {
    font-size: 13px;
    font-weight: 650;
  }

  p {
    display: -webkit-box;
    overflow: hidden;
    padding-top: 3px;
    color: var(--secondary);
    font-size: 11.5px;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 3;
    line-clamp: 3;
  }

  footer {
    display: flex;
    justify-content: flex-end;
    gap: 6px;
    padding-top: 8px;
  }
</style>
