<script lang="ts">
  import { TriangleAlert } from "lucide";
  import Icon from "./Icon.svelte";

  let { text, quiet = false }: { text: string; quiet?: boolean } = $props();
</script>

<p class:quiet role="alert">
  <span><Icon icon={TriangleAlert} size={14} weight={2.2} /></span>
  <span class="selectable">{text}</span>
</p>

<style>
  p {
    display: flex;
    align-items: flex-start;
    gap: 7px;
    color: var(--error);
    font-size: 12.5px;
  }

  .quiet .selectable {
    color: var(--secondary);
  }

  .quiet {
    color: var(--error);
  }

  .selectable {
    min-width: 0;
    overflow-wrap: anywhere;
  }
</style>
