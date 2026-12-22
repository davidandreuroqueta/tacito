<script lang="ts" generics="T extends string">
  import { rove } from "../lib/keys";

  type Properties = {
    choices: { value: T; text: string }[];
    value: T;
    width: number;
    text: string;
    choose: (value: T) => void;
  };
  let { choices, value, width, text, choose }: Properties = $props();
  const reachable = $derived(
    Math.max(
      choices.findIndex((choice) => choice.value === value),
      0,
    ),
  );
</script>

<div role="radiogroup" aria-label={text} style:width="{width}px">
  {#each choices as choice, index (choice.value)}
    <button
      type="button"
      role="radio"
      aria-checked={value === choice.value}
      tabindex={index === reachable ? 0 : -1}
      onkeydown={rove}
      onclick={() => choose(choice.value)}
    >
      {choice.text}
    </button>
  {/each}
</div>

<style>
  div {
    display: flex;
    height: 24px;
    flex: none;
    padding: 1px;
    border-radius: 7px;
    background: var(--selection);
  }

  button {
    flex: 1;
    border-radius: 6px;
    font-size: 13px;
  }

  button[aria-checked="true"] {
    background: var(--card);
    box-shadow: 0 1px 2px rgb(0 0 0 / 16%);
  }
</style>
