<script lang="ts">
  import { type Range, ranges } from "../lib/transcript";

  type Properties = { text: string; query: string; active?: Range | undefined };
  let { text, query, active }: Properties = $props();

  type Piece = { text: string; found: boolean; active: boolean };
  const pieces = $derived.by(() => {
    const found: Piece[] = [];
    let from = 0;
    for (const [start, end] of ranges(query, text)) {
      found.push({ text: text.slice(from, start), found: false, active: false });
      found.push({ text: text.slice(start, end), found: true, active: start === active?.[0] });
      from = end;
    }
    found.push({ text: text.slice(from), found: false, active: false });
    return found;
  });
</script>

{#each pieces as piece, index (index)}{#if piece.found}<mark class:active={piece.active}>
      {piece.text}
    </mark>{:else}{piece.text}{/if}{/each}

<style>
  mark {
    background: rgb(255 45 85 / 16%);
    color: inherit;
  }

  .active {
    background: rgb(255 45 85 / 42%);
  }
</style>
