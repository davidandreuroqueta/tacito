<script lang="ts">
  import { ArrowRight } from "lucide";
  import { fly } from "svelte/transition";
  import { type Client, clientTitle } from "../lib/clients";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";
  import ClientIcon from "./ClientIcon.svelte";

  let { clients, act }: { clients: Client[]; act: () => void } = $props();
  const TURN_MS = 2200;
  const moves = !matchMedia("(prefers-reduced-motion: reduce)").matches;
  let index = $state(0);
  let hovering = $state(false);
  const client = $derived(clients[index % clients.length]);

  $effect(() => {
    if (!moves || hovering) return;
    const turn = setInterval(() => (index += 1), TURN_MS);
    return () => clearInterval(turn);
  });
</script>

<button
  aria-label={t("Connect your meetings to your AI")}
  onclick={act}
  onmouseenter={() => (hovering = true)}
  onmouseleave={() => (hovering = false)}
>
  <span class="lead">{t("Connect your meetings to")}</span>
  <span class="slot">
    {#if client}
      {#key client.id}
        <span
          class="client"
          in:fly={{ y: 14, duration: moves ? 320 : 0 }}
          out:fly={{ y: -14, duration: moves ? 220 : 0 }}
        >
          <ClientIcon id={client.id} size={18} />
          {clientTitle(client)}
        </span>
      {/key}
    {/if}
  </span>
  <Icon icon={ArrowRight} size={15} weight={2.8} />
</button>

<style>
  button {
    display: inline-flex;
    height: 42px;
    align-items: center;
    gap: 8px;
    padding: 0 14px 0 18px;
    border: 1px solid rgb(255 255 255 / 8%);
    border-radius: 21px;
    background: #16161d;
    box-shadow: 0 4px 16px rgb(22 22 29 / 16%);
    color: #ffffff;
    font-weight: 650;
    overflow: hidden;
    transition:
      box-shadow 0.16s ease-out,
      transform 0.16s ease-out;
  }

  button:hover {
    box-shadow: 0 6px 24px rgb(22 22 29 / 28%);
    transform: scale(1.015);
  }

  .lead {
    color: rgb(255 255 255 / 78%);
    white-space: nowrap;
  }

  .slot {
    display: grid;
  }

  .client {
    display: inline-flex;
    height: 26px;
    align-items: center;
    justify-self: start;
    gap: 6px;
    padding: 0 9px;
    border-radius: 13px;
    background: rgb(255 255 255 / 14%);
    grid-area: 1 / 1;
    white-space: nowrap;
  }
</style>
