<script lang="ts">
  import { Check } from "lucide";
  import Icon from "./Icon.svelte";

  type Properties = { checked: boolean; help: string; disabled?: boolean; act: () => void };
  let { checked, help, disabled = false, act }: Properties = $props();
</script>

<button role="checkbox" aria-checked={checked} aria-label={help} {disabled} class:checked onclick={act}>
  {#if checked}<Icon icon={Check} size={11} weight={4} />{/if}
</button>

<style>
  button {
    display: inline-flex;
    width: 16px;
    height: 16px;
    flex: none;
    align-items: center;
    justify-content: center;
    border: 1.3px solid color-mix(in srgb, var(--secondary) 55%, transparent);
    border-radius: 4.5px;
    background: var(--card);
    color: var(--on-strong);
  }

  .checked {
    border-color: var(--strong);
    background: var(--strong);
  }

  button:disabled {
    opacity: 0.4;
  }
</style>
