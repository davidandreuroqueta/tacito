<script lang="ts">
  import { TriangleAlert } from "lucide";
  import Card from "../parts/Card.svelte";
  import Icon from "../parts/Icon.svelte";

  let { title, text }: { title: string; text: string } = $props();
</script>

<Card>
  <h2><Icon icon={TriangleAlert} size={14} weight={2.3} /><span>{title}</span></h2>
  <p class="selectable">{text}</p>
</Card>

<style>
  h2 {
    display: flex;
    align-items: center;
    gap: 7px;
    color: var(--error);
    font-size: 14px;
    font-weight: 600;
  }

  span {
    color: var(--ink);
  }

  p {
    padding-top: 6px;
    color: var(--error);
    font-size: 12.5px;
    overflow-wrap: anywhere;
  }
</style>
