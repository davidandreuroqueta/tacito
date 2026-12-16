<script lang="ts">
  import { FileText, Link } from "lucide";
  import type { Client } from "../lib/clients";
  import type { Connection } from "../lib/connections";
  import { t } from "../lib/l10n";
  import { relative } from "../lib/meetings";
  import Dot from "../parts/Dot.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import ClientIcon from "./ClientIcon.svelte";

  type Properties = { client: Client; connection?: Connection | undefined; act: () => void };
  let { client, connection, act }: Properties = $props();
  const state = $derived(connection?.state ?? "unknown");
  const ready = $derived(state === "connected" || state === "configured");
  const last = $derived(connection?.last ? relative(connection.last, new Date()) : "");
  const status = $derived(
    {
      connected: t("Connected · last used %@", last),
      configured: t("Set up, not used yet"),
      missing: t("Not connected"),
      unknown: t("I cannot tell if it is set up"),
    }[state],
  );
  const faint = "color-mix(in srgb, var(--secondary) 40%, transparent)";
  const color = $derived(
    { connected: "var(--green-dot)", configured: "var(--orange)", missing: faint, unknown: faint }[state],
  );
</script>

<article>
  <header>
    <ClientIcon id={client.id} size={32} />
    <div>
      <h3>{client.name}</h3>
      <p><Dot {color} /> <span class="ellipsis">{status}</span></p>
    </div>
  </header>
  <footer>
    {#if connection && state === "connected"}
      <span>{t("%lld sessions · %lld questions", connection.sessions, connection.questions)}</span>
    {/if}
    <PillButton
      text={ready ? t("How to") : t("Connect")}
      icon={ready ? FileText : Link}
      look={state === "missing" ? "filled" : "outline"}
      {act}
    />
  </footer>
</article>

<style>
  article {
    display: flex;
    height: 124px;
    flex-direction: column;
    justify-content: space-between;
    padding: 13px;
    border: 1px solid var(--hairline);
    border-radius: 14px;
    background: var(--card);
  }

  header {
    display: flex;
    align-items: center;
    gap: 10px;
  }

  h3 {
    font-size: 14px;
    font-weight: 500;
  }

  p {
    display: flex;
    align-items: center;
    gap: 5px;
    padding-top: 2px;
    color: var(--secondary);
    font-size: 12px;
  }

  footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    color: var(--secondary);
    font-size: 12px;
  }

  footer > :global(:only-child) {
    margin-left: auto;
  }

  footer > :global(button) {
    color: var(--ink);
  }

  footer > :global(button.filled) {
    color: var(--on-strong);
  }
</style>
