<script lang="ts">
  import { Check, Copy } from "lucide";
  import { onMount, untrack } from "svelte";
  import { type Client, clientTitle, instruction } from "../lib/clients";
  import { Clipboard } from "../lib/clipboard.svelte";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import ClientIcon from "./ClientIcon.svelte";

  type Properties = { clients: Client[]; first?: string; done: () => void };
  let { clients, first = "claude-code", done }: Properties = $props();
  let chosen = $state(untrack(() => first));
  const clipboard = new Clipboard();
  let dialog = $state<HTMLDialogElement>();
  const client = $derived(clients.find((client) => client.id === chosen));
  const tools = $derived([
    { name: "search_meetings", purpose: t("search meetings") },
    { name: "transcript", purpose: t("read a transcript") },
    { name: "open_tasks", purpose: t("see open tasks") },
    { name: "person", purpose: t("meetings with someone") },
  ]);

  onMount(() => dialog?.showModal());
</script>

<dialog bind:this={dialog} onclose={done} aria-label={t("Connect Tácito to your AI")}>
  <header>
    <h1>{t("Connect Tácito to your AI")}</h1>
    <p>
      {t(
        "Tácito is an MCP server on this computer. Your AI asks it about your meetings and cannot change anything.",
      )}
    </p>
  </header>
  <div class="chips">
    {#each clients as one (one.id)}
      <button
        aria-pressed={one.id === chosen}
        onclick={() => {
          chosen = one.id;
          clipboard.forget();
        }}
      >
        <ClientIcon id={one.id} size={18} />
        <span class="ellipsis">{clientTitle(one)}</span>
      </button>
    {/each}
  </div>
  {#if client}
    <section>
      <div class="step">
        <p class="selectable">{instruction(client)}</p>
        <button class="copy" onclick={() => void clipboard.copy(client.snippet)}>
          <Icon icon={clipboard.copied ? Check : Copy} size={14} weight={2.4} />
          {clipboard.copied ? t("Copied") : t("Copy")}
        </button>
      </div>
      {#if clipboard.error}<Problem text={clipboard.error} />{/if}
      <pre class="selectable" class:short={client.runs}>{client.snippet}</pre>
    </section>
  {/if}
  <section>
    <h2 class="label">{t("WHAT YOUR AI CAN DO")}</h2>
    <ul>
      {#each tools as tool (tool.name)}<li><code>{tool.name}</code> {tool.purpose}</li>{/each}
    </ul>
  </section>
  <footer>
    <p>{t("What your AI reads goes to its provider, as in any chat.")}</p>
    <PillButton text={t("Done")} act={done} />
  </footer>
</dialog>

<style>
  dialog {
    width: 540px;
    padding: 22px;
    border: 0;
    border-radius: 14px;
    background: var(--background);
    box-shadow: 0 18px 60px rgb(0 0 0 / 30%);
    color: var(--ink);
  }

  dialog[open] {
    display: flex;
    flex-direction: column;
    gap: 16px;
  }

  dialog::backdrop {
    background: rgb(0 0 0 / 22%);
  }

  h1 {
    font-size: 19px;
    font-weight: 740;
  }

  header p {
    padding-top: 4px;
    color: var(--secondary);
    font-size: 12.5px;
  }

  .chips {
    display: grid;
    gap: 6px;
    grid-template-columns: repeat(3, 1fr);
  }

  .chips button {
    display: flex;
    min-width: 0;
    height: 30px;
    align-items: center;
    justify-content: center;
    gap: 6px;
    padding: 0 10px;
    border: 1px solid var(--border);
    border-radius: 15px;
    background: var(--card);
    font-size: 12px;
    font-weight: 550;
  }

  .chips button[aria-pressed="true"] {
    border-color: transparent;
    background: var(--strong);
    color: var(--on-strong);
  }

  section {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }

  .step {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    font-size: 12.5px;
    font-weight: 550;
  }

  .copy {
    display: inline-flex;
    height: 28px;
    flex: none;
    align-items: center;
    gap: 6px;
    padding: 0 11px;
    border-radius: 14px;
    background: var(--strong);
    color: var(--on-strong);
    font-size: 12px;
    font-weight: 650;
  }

  pre,
  code {
    font-family: ui-monospace, "SF Mono", "Cascadia Mono", "DejaVu Sans Mono", monospace;
    letter-spacing: 0;
  }

  pre {
    height: 168px;
    overflow-y: auto;
    padding: 12px 14px;
    border: 1px solid var(--border);
    border-radius: 12px;
    margin: 0;
    background: var(--card);
    font-size: 11.5px;
    line-height: 1.4;
    overflow-wrap: anywhere;
    white-space: pre-wrap;
  }

  .short {
    height: 76px;
  }

  ul {
    display: grid;
    gap: 6px;
    grid-template-columns: 1fr 1fr;
  }

  li {
    color: var(--secondary);
    font-size: 11px;
    white-space: nowrap;
  }

  code {
    display: inline-block;
    padding: 2px 6px;
    border-radius: 5px;
    margin-right: 3px;
    background: var(--muted);
    color: var(--ink);
    font-weight: 550;
  }

  footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    color: var(--secondary);
    font-size: 11px;
  }
</style>
