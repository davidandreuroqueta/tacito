<script lang="ts">
  type Properties = { text: string; selected: boolean; act: () => void };
  let { text, selected, act }: Properties = $props();
</script>

<button class:selected aria-pressed={selected} onclick={act}>{text}</button>

<style>
  button {
    height: 24px;
    flex: none;
    padding: 0 9px;
    border: 1px solid var(--border);
    border-radius: 12px;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 550;
    white-space: nowrap;
  }

  button:hover:not(.selected) {
    color: var(--ink);
  }

  .selected {
    border-color: transparent;
    background: var(--strong);
    color: var(--on-strong);
    font-weight: 650;
  }
</style>
