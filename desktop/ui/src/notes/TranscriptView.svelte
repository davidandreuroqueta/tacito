<script lang="ts">
  import { ChevronDown, ChevronUp, Search } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { smooth } from "../lib/motion";
  import { type SpeakerFilter, delay, filterTitle, matchCount, matches, spokenBy } from "../lib/transcript";
  import Bars from "../parts/Bars.svelte";
  import Empty from "../parts/Empty.svelte";
  import Highlighted from "../parts/Highlighted.svelte";
  import Icon from "../parts/Icon.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import LinkText from "../parts/LinkText.svelte";
  import Pill from "../parts/Pill.svelte";
  import type { Notebook } from "./notebook.svelte";

  let { notebook }: { notebook: Notebook } = $props();
  const NEAR_END = 24;
  let scroll: HTMLElement | undefined = $state();
  let following = true;
  const filters: SpeakerFilter[] = ["all", "me", "others"];
  const segments = $derived(spokenBy(notebook.segments, notebook.filter));
  const found = $derived(matches(segments, notebook.query));
  const active = $derived(found[Math.min(notebook.activeMatch, found.length - 1)]);

  function move(step: number): void {
    if (found.length === 0) return;
    const current = Math.min(notebook.activeMatch, found.length - 1);
    notebook.activeMatch = (current + step + found.length) % found.length;
  }

  function toEnd(behavior: ScrollBehavior): void {
    scroll?.scrollTo({ top: scroll.scrollHeight, behavior });
  }

  $effect(() => {
    if (active)
      scroll?.querySelector(`[data-segment="${active.segment}"]`)?.scrollIntoView({ block: "center" });
  });

  function follow(view: HTMLElement): void {
    following = view.scrollHeight - view.scrollTop - view.clientHeight < NEAR_END;
  }

  $effect(() => {
    if (segments.length > 0 && !notebook.query.trim() && following) toEnd("instant");
  });
</script>

<div class="view">
  <header>
    <label class="field">
      <Icon icon={Search} size={14} weight={2.1} />
      <input
        type="text"
        bind:value={notebook.query}
        placeholder={t("Search the transcript")}
        aria-label={t("Search the transcript")}
        oninput={() => (notebook.activeMatch = 0)}
        onkeydown={(event) => event.key === "Enter" && move(event.shiftKey ? -1 : 1)}
      />
      {#if notebook.query.trim()}
        <span class="digits">{matchCount(notebook.activeMatch, found.length)}</span>
        <IconButton icon={ChevronUp} size={15} box={24} help={t("Previous")} act={() => move(-1)} />
        <IconButton icon={ChevronDown} size={15} box={24} help={t("Next")} act={() => move(1)} />
      {/if}
    </label>
    <nav>
      {#each filters as filter (filter)}
        <Pill
          text={filterTitle(filter)}
          selected={notebook.filter === filter}
          act={() => {
            notebook.filter = filter;
            notebook.activeMatch = 0;
          }}
        />
      {/each}
    </nav>
  </header>
  <div class="scroll" bind:this={scroll} onscroll={(event) => follow(event.currentTarget)}>
    {#each segments as segment, index (index)}
      {@const own = segment.speaker === "me"}
      <article data-segment={index}>
        <time class="digits">{duration(segment.start)}</time>
        <div>
          <h3 class:own>{own ? t("ME") : t("OTHERS")}</h3>
          <p class="selectable">
            <Highlighted
              text={segment.text}
              query={notebook.query}
              active={active?.segment === index ? active.range : undefined}
            />
          </p>
        </div>
      </article>
    {:else}
      {#if notebook.segments.length > 0}
        <Empty
          title={t("Nobody on this side has spoken yet")}
          text={t("Choose “All” to see the whole transcript.")}
        />
      {:else}
        <Empty
          title={t("No transcript yet")}
          text={t("Catches up every minute while you record, on this computer.")}
        />
      {/if}
    {/each}
  </div>
  {#if notebook.recording}
    <footer>
      <Bars height={10} width={2} />
      <span class="digits">{t("Live · %@ behind", delay(notebook.seconds, notebook.covered))}</span>
      <LinkText text={t("Jump to the end")} act={() => toEnd(smooth())} />
    </footer>
  {/if}
</div>

<style>
  .view {
    display: flex;
    height: 100%;
    flex-direction: column;
  }

  header {
    padding: 10px 14px 8px;
    border-bottom: 1px solid var(--border);
  }

  label {
    display: flex;
    height: 32px;
    align-items: center;
    gap: 7px;
    padding: 0 6px 0 10px;
    border-radius: 14px;
    background: var(--muted);
    color: var(--secondary);
  }

  label:focus-within {
    background: var(--card);
  }

  input {
    flex: 1;
    color: var(--ink);
  }

  label span {
    flex: none;
    font-size: 12px;
  }

  nav {
    display: flex;
    gap: 6px;
    padding-top: 8px;
  }

  .scroll {
    min-height: 0;
    flex: 1;
    overflow-y: scroll;
    padding: 6px calc(14px - var(--gutter)) 10px 14px;
  }

  article {
    display: flex;
    align-items: baseline;
    gap: 6px;
    padding: 7px 0;
  }

  time {
    width: 38px;
    flex: none;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 550;
  }

  article div {
    min-width: 0;
  }

  h3 {
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 650;
    letter-spacing: 0.05em;
  }

  .own {
    color: var(--ink);
  }

  .own::before {
    width: 12px;
    height: 3px;
    border-radius: 2px;
    background: var(--pink);
    content: "";
  }

  p {
    padding-top: 1px;
    overflow-wrap: anywhere;
  }

  footer {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 8px 14px;
    border-top: 1px solid var(--border);
    color: var(--secondary);
    font-size: 12px;
  }

  footer span {
    flex: 1;
  }
</style>
