<script lang="ts">
  import { AudioLines } from "lucide";
  import type { Snippet } from "svelte";
  import { type Fields, text } from "../lib/read";
  import Icon from "../parts/Icon.svelte";

  type Properties = { notice: Fields; held?: boolean; children?: Snippet };
  let { notice, held = $bindable(false), children }: Properties = $props();
  let hovered = $state(false);
  let focused = $state(false);

  $effect(() => {
    held = hovered || focused;
  });
</script>

<section
  role="status"
  onpointerenter={() => (hovered = true)}
  onpointerleave={() => (hovered = false)}
  onfocusin={() => (focused = true)}
  onfocusout={() => (focused = false)}
>
  <span><Icon icon={AudioLines} size={26} /></span>
  <div>
    <h1 class="ellipsis" title={text(notice["title"])}>{text(notice["title"])}</h1>
    <p class="selectable">{text(notice["body"])}</p>
    {@render children?.()}
  </div>
</section>

<style>
  section {
    display: flex;
    gap: 12px;
    padding: 16px 14px 14px;
  }

  span {
    flex: none;
    color: var(--pink);
  }

  div {
    min-width: 0;
    flex: 1;
  }

  h1 {
    font-size: 13px;
    font-weight: 650;
  }

  p {
    display: -webkit-box;
    overflow: hidden;
    padding-top: 3px;
    color: var(--secondary);
    font-size: 11.5px;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 3;
    line-clamp: 3;
  }
</style>
