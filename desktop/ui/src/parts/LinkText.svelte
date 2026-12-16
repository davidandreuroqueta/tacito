<script lang="ts">
  type Properties = { text: string; act: () => void; disabled?: boolean };
  let { text, act, disabled = false }: Properties = $props();
</script>

<button onclick={act} {disabled}>{text}</button>

<style>
  button {
    flex: none;
    color: var(--ink);
    font-size: 12.5px;
    font-weight: 600;
    text-decoration: underline;
    text-decoration-color: rgb(var(--shade) / 30%);
    text-underline-offset: 2px;
    white-space: nowrap;
  }

  button:hover {
    text-decoration-color: currentcolor;
  }

  button:disabled {
    opacity: 0.45;
  }
</style>
