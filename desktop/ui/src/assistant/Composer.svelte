<script lang="ts">
  import { ArrowUp, Crosshair, Inbox } from "lucide";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";
  import type { Chat } from "./chat.svelte";

  type Properties = { chat: Chat; meeting?: string | undefined; send: () => void };
  let { chat, meeting, send }: Properties = $props();

  function keys(event: KeyboardEvent): void {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return;
    event.preventDefault();
    send();
  }
</script>

<footer>
  {#if meeting}
    <button
      class="scope"
      title={t("Switch between this meeting and all meetings")}
      onclick={() => (chat.scoped = !chat.scoped)}
    >
      <Icon icon={chat.scoped ? Crosshair : Inbox} size={12} />
      <span class="ellipsis">{chat.scoped ? t("About: %@", meeting) : t("About: all meetings")}</span>
    </button>
  {/if}
  <label>
    <textarea
      rows="1"
      bind:value={chat.input}
      placeholder={t("Ask about your meetings…")}
      aria-label={t("Ask about your meetings…")}
      onkeydown={keys}></textarea>
    <button class="send" disabled={!chat.canSend} aria-label={t("Send")} onclick={send}>
      <Icon icon={ArrowUp} size={14} weight={2.8} />
    </button>
  </label>
</footer>

<style>
  footer {
    display: flex;
    flex: none;
    flex-direction: column;
    align-items: flex-start;
    gap: 8px;
    padding: 8px 12px 12px;
  }

  .scope {
    display: inline-flex;
    max-width: 100%;
    height: 22px;
    align-items: center;
    gap: 5px;
    padding: 0 8px;
    border-radius: 11px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 11.5px;
  }

  .scope:hover {
    color: var(--ink);
  }

  label {
    display: flex;
    width: 100%;
    align-items: flex-end;
    gap: 8px;
    padding: 5px 5px 5px 11px;
    border: 1px solid var(--hairline);
    border-radius: 18px;
    background: var(--card);
  }

  label:focus-within {
    border-color: color-mix(in srgb, var(--ink) 35%, transparent);
  }

  textarea {
    max-height: 110px;
    flex: 1;
    align-self: center;
    field-sizing: content;
    line-height: 17px;
    resize: none;
  }

  .send {
    display: inline-flex;
    width: 26px;
    height: 26px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--strong);
    color: var(--on-strong);
  }

  .send:disabled {
    opacity: 0.25;
  }
</style>
