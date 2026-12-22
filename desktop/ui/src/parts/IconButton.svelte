<script lang="ts">
  import type { IconNode } from "lucide";
  import Icon from "./Icon.svelte";

  type Properties = {
    icon: IconNode;
    help: string;
    size?: number;
    box?: number;
    pressed?: boolean | undefined;
    expanded?: boolean | undefined;
    filled?: boolean;
    disabled?: boolean;
    act: () => void;
  };
  let {
    icon,
    help,
    size = 16,
    box = 28,
    pressed,
    expanded,
    filled = false,
    disabled = false,
    act,
  }: Properties = $props();
</script>

<button
  type="button"
  onclick={act}
  {disabled}
  title={help}
  aria-label={help}
  aria-pressed={pressed}
  aria-haspopup={expanded === undefined ? undefined : "menu"}
  aria-expanded={expanded}
  style:--box="{box}px"
>
  <Icon {icon} {size} {filled} weight={1.9} />
</button>

<style>
  button {
    display: inline-flex;
    width: var(--box);
    height: var(--box);
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 9px;
    color: var(--secondary);
  }

  button:disabled {
    opacity: 0.45;
  }

  button:hover:not(:disabled) {
    background: rgb(var(--shade) / 7%);
    color: var(--ink);
  }
</style>
