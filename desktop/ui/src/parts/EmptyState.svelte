<script lang="ts">
  import type { IconNode } from "lucide";
  import Icon from "./Icon.svelte";
  import PillButton from "./PillButton.svelte";

  type Properties = {
    icon: IconNode;
    title: string;
    text: string;
    button?: { text: string; act: () => void };
  };
  let { icon, title, text, button }: Properties = $props();
</script>

<div>
  <span><Icon {icon} size={26} weight={1.4} /></span>
  <h2>{title}</h2>
  <p>{text}</p>
  {#if button}
    <PillButton text={button.text} look="filled" size="medium" act={button.act} />
  {/if}
</div>

<style>
  div {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    padding: 40px 0;
    text-align: center;
  }

  span {
    color: var(--secondary);
  }

  h2 {
    font-size: 15px;
    font-weight: 550;
  }

  p {
    max-width: 360px;
    color: var(--secondary);
    font-size: 13px;
  }
</style>
