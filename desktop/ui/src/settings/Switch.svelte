<script lang="ts">
  type Properties = { on: boolean; text: string; disabled?: boolean; set: (on: boolean) => void };
  let { on, text, disabled = false, set }: Properties = $props();
</script>

<button role="switch" aria-checked={on} aria-label={text} {disabled} onclick={() => set(!on)}><i></i></button>

<style>
  button {
    width: 32px;
    height: 18px;
    flex: none;
    padding: 2px;
    border-radius: 9px;
    background: color-mix(in srgb, var(--secondary) 28%, transparent);
    transition: background 0.15s ease-out;
  }

  i {
    display: block;
    width: 14px;
    height: 14px;
    border-radius: 50%;
    background: #ffffff;
    box-shadow: 0 1px 2px rgb(0 0 0 / 22%);
    transition: transform 0.15s ease-out;
  }

  button[aria-checked="true"] {
    background: var(--green-dot);
  }

  button[aria-checked="true"] i {
    transform: translateX(14px);
  }

  button:disabled {
    opacity: 0.45;
  }
</style>
