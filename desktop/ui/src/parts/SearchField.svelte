<script lang="ts">
  import { CircleX, Search } from "lucide";
  import { t } from "../lib/l10n";
  import Icon from "./Icon.svelte";

  type Properties = { text: string; value: string; send?: () => void };
  let { text, value = $bindable(), send = () => undefined }: Properties = $props();

  function clear(): void {
    value = "";
    send();
  }
</script>

<label>
  <Icon icon={Search} size={15} weight={2.1} />
  <input
    type="text"
    bind:value
    placeholder={text}
    aria-label={text}
    onkeydown={(event) => event.key === "Enter" && send()}
  />
  {#if value}
    <button onclick={clear} aria-label={t("Clear the search")}><Icon icon={CircleX} size={15} /></button>
  {/if}
</label>

<style>
  label {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 36px;
    padding: 0 12px;
    border-radius: 12px;
    background: var(--card);
    box-shadow: inset 0 0 0 1px var(--border);
    color: var(--secondary);
  }

  label:focus-within {
    box-shadow: inset 0 0 0 1.5px var(--ink);
  }

  input {
    flex: 1;
    color: var(--ink);
    font-weight: 500;
  }

  button {
    opacity: 0.7;
  }
</style>
