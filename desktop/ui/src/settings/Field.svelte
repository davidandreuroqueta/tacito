<script lang="ts">
  type Properties = {
    text: string;
    value: string;
    width?: number;
    secret?: boolean;
    commit: (value: string) => void;
  };
  let { text, value, width = 240, secret = false, commit }: Properties = $props();
  let typed = $derived(value);

  function save(): void {
    const said = typed.trim();
    if (said !== value) commit(said);
    if (secret) typed = "";
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Enter") save();
    if (event.key === "Escape") typed = value;
  }
</script>

<input
  type={secret ? "password" : "text"}
  autocomplete="off"
  spellcheck="false"
  placeholder={text}
  aria-label={text}
  style:width="{width}px"
  bind:value={typed}
  onblur={save}
  onkeydown={keys}
/>

<style>
  input {
    height: 28px;
    padding: 0 9px;
    border: 1px solid transparent;
    border-radius: 7px;
    background: var(--chip);
    font-size: 13px;
  }

  input:focus {
    border-color: color-mix(in srgb, var(--ink) 30%, transparent);
  }
</style>
