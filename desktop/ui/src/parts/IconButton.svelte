<script lang="ts">
  import type { IconNode } from "lucide";
  import Icon from "./Icon.svelte";

  type Properties = {
    icon: IconNode;
    help: string;
    size?: number;
    box?: number;
    pressed?: boolean | undefined;
    act: () => void;
  };
  let { icon, help, size = 16, box = 28, pressed, act }: Properties = $props();
</script>

<button onclick={act} title={help} aria-label={help} aria-pressed={pressed} style:--box="{box}px">
  <Icon {icon} {size} weight={1.9} />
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

  button:hover {
    background: rgb(var(--shade) / 7%);
    color: var(--ink);
  }
</style>
