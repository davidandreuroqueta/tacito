<script lang="ts">
  import { CircleX, MessageSquare, Search } from "lucide";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import { workspace } from "./workspace.svelte";

  let field = $state<HTMLInputElement>();

  export function focusSearch(): void {
    field?.focus();
    field?.select();
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Enter") void workspace.search();
    if (event.key === "Escape") field?.blur();
  }
</script>

<header>
  <label>
    <Icon icon={Search} size={15} weight={2} />
    <input
      bind:this={field}
      bind:value={workspace.query}
      placeholder={t("Search meetings, people, phrases…")}
      aria-label={t("Search")}
      onkeydown={keys}
    />
    {#if workspace.query}
      <button onclick={() => workspace.clearSearch()} aria-label={t("Clear the search")}>
        <Icon icon={CircleX} size={14} />
      </button>
    {:else}
      <kbd>{t("Ctrl K")}</kbd>
    {/if}
  </label>
  <span class="toggle" class:open={workspace.assistantOpen}>
    <IconButton
      icon={MessageSquare}
      size={17}
      box={30}
      filled={workspace.assistantOpen}
      pressed={workspace.assistantOpen}
      help={t("Ask Tácito (Ctrl+J)")}
      act={() => workspace.toggleAssistant()}
    />
  </span>
</header>

<style>
  header {
    display: grid;
    height: 52px;
    flex: none;
    align-items: center;
    gap: 12px;
    padding: 0 16px;
    border-bottom: 1px solid var(--hairline);
    grid-template-columns: 30px minmax(0, 1fr) 30px;
  }

  label {
    display: flex;
    width: 100%;
    max-width: 560px;
    height: 34px;
    align-items: center;
    gap: 8px;
    padding: 0 6px 0 12px;
    border-radius: 10px;
    background: var(--chip);
    color: var(--secondary);
    grid-column: 2;
    margin-right: 42px;
    justify-self: center;
  }

  label:focus-within {
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--ink) 35%, transparent);
  }

  input {
    flex: 1;
    color: var(--ink);
  }

  label button {
    padding: 4px;
  }

  kbd {
    display: inline-flex;
    height: 20px;
    align-items: center;
    padding: 0 6px;
    border: 1px solid var(--hairline);
    border-radius: 5px;
    background: var(--card);
    font: inherit;
    font-size: 11px;
    font-weight: 550;
  }

  .open :global(button) {
    color: var(--ink);
  }
</style>
