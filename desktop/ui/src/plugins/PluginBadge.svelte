<script lang="ts">
  import { type Display, originText } from "../lib/plugins";

  let { display }: { display: Display } = $props();
</script>

<span class:bundled={display.bundled} class:modified={display.modified}>{originText(display)}</span>

<style>
  span {
    display: inline-flex;
    height: 18px;
    flex: none;
    align-items: center;
    padding: 0 7px;
    border-radius: 9px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 10.5px;
    font-weight: 550;
  }

  .bundled {
    color: var(--ink);
  }

  .modified {
    color: var(--pink-text);
  }
</style>
