<script lang="ts" generics="T extends string">
  type Properties = {
    choices: { value: T; text: string }[];
    value: T;
    width: number;
    text: string;
    choose: (value: T) => void;
  };
  let { choices, value, width, text, choose }: Properties = $props();
</script>

<div role="radiogroup" aria-label={text} style:width="{width}px">
  {#each choices as choice (choice.value)}
    <button role="radio" aria-checked={value === choice.value} onclick={() => choose(choice.value)}>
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
