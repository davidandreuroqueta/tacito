<script lang="ts">
  import { Plus, X } from "lucide";
  import { minutesRemaining, noticeMoment } from "../lib/before";
  import { clock } from "../lib/format";
  import { t } from "../lib/l10n";
  import Bars from "../parts/Bars.svelte";
  import Checkbox from "../parts/Checkbox.svelte";
  import Icon from "../parts/Icon.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";
  import Skeleton from "../parts/Skeleton.svelte";
  import type { MeetingPanel } from "../meeting/panel.svelte";
  import BriefSection from "./BriefSection.svelte";

  let { panel }: { panel: MeetingPanel } = $props();
  let added = $state("");
  const late = $derived(panel.timing !== undefined && panel.now >= noticeMoment(panel.timing));

  function add(): void {
    const text = added.trim();
    if (!text) return;
    panel.goals.push({ text, covered: false });
    added = "";
    panel.saveGoals();
  }

  const onEnter = (act: () => void) => (event: KeyboardEvent) => {
    if (event.key === "Enter") act();
  };
</script>

<div class="scroll">
  {#if panel.timing}
    <section class="band">
      <b class="digits">{minutesRemaining(panel.timing, panel.now)}<small>{t(" min")}</small></b>
      <div>
        <strong>{t("Time left in the event")}</strong>
        <p>{t("%@ to %@", clock(panel.timing.start), clock(panel.timing.end))}{late ? t(" · at 2/3") : ""}</p>
      </div>
    </section>
  {/if}
  {#if panel.goalsNotice}
    <section class="notice" role="status">
      <i></i>
      <div>
        <strong>{t("You are 2/3 of the way through")}</strong>
        <p>{t("Still to cover: ")}{panel.pendingGoals.map((goal) => goal.text).join(" · ")}</p>
      </div>
      <IconButton icon={X} help={t("Dismiss the notice")} act={() => panel.closeNotice()} />
    </section>
  {/if}
  <section>
    <SectionTitle title={t("Today's goal")} meta={t("editable")} />
    <div class="goals" class:none={panel.goals.length === 0}>
      {#each panel.goals as goal, index (index)}
        <div class="goal" class:covered={goal.covered}>
          <Checkbox
            checked={goal.covered}
            help={t("Goal covered")}
            act={() => {
              goal.covered = !goal.covered;
              panel.saveGoals();
            }}
          />
          <input
            type="text"
            bind:value={goal.text}
            aria-label={t("Goal")}
            onchange={() => panel.saveGoals()}
          />
          {#if !goal.covered && late}<em>{t("untouched")}</em>{/if}
        </div>
      {/each}
      <div class="goal">
        <span class="plus"><Icon icon={Plus} size={14} weight={2.4} /></span>
        <input
          type="text"
          bind:value={added}
          placeholder={panel.goals.length === 0 ? t("What do you want out of this meeting?") : t("Add goal")}
          aria-label={t("Add goal")}
          onkeydown={onEnter(add)}
          onblur={add}
        />
      </div>
    </div>
  </section>
  {#if panel.goalsError}<p class="failed">{panel.goalsError}</p>{/if}
  {#if panel.brief}
    <BriefSection brief={panel.brief} />
  {:else if panel.briefLoading}
    <section role="status">
      <p class="loading"><Bars height={11} width={2} />{t("Preparing the brief…")}</p>
      <Skeleton widths={[92, 70, 50]} />
      <p class="note">{t("Looking up your earlier meetings with these people")}</p>
    </section>
  {:else if panel.briefError}
    <Problem text={t("No brief: %@", panel.briefError)} quiet />
  {/if}
</div>

<style>
  .scroll {
    display: flex;
    height: 100%;
    flex-direction: column;
    gap: 18px;
    overflow-y: scroll;
    padding: 14px calc(14px - var(--gutter)) 16px 14px;
  }

  .scroll > :global(*) {
    flex: none;
  }

  .band {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 9px 11px;
    border: 1px solid var(--border);
    border-radius: 18px;
    font-size: 12.5px;
  }

  .band b {
    font-size: 22px;
    font-weight: 650;
  }

  .band small {
    font-size: 14px;
    white-space: pre;
  }

  strong {
    font-weight: 650;
  }

  .band p {
    padding-top: 1px;
    color: var(--secondary);
  }

  .notice {
    display: flex;
    align-items: flex-start;
    gap: 9px;
    padding: 8px 4px 8px 12px;
    border-radius: 14px;
    background: var(--soft);
    font-size: 13px;
  }

  .notice div {
    flex: 1;
  }

  .notice p {
    padding-top: 2px;
    color: var(--pink-text);
    font-size: 12.5px;
  }

  i {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    margin-top: 5px;
    background: var(--pink);
  }

  .goals {
    padding: 0 11px;
    border: 1px solid var(--border);
    border-radius: 18px;
  }

  .goals.none {
    border-radius: 14px;
  }

  .goal {
    display: flex;
    height: 35px;
    align-items: center;
    gap: 9px;
  }

  .goal + .goal {
    border-top: 1px solid var(--border);
  }

  .covered {
    color: var(--secondary);
  }

  input {
    height: 100%;
    flex: 1;
    font-weight: 550;
  }

  .plus {
    display: inline-flex;
    width: 16px;
    justify-content: center;
    color: var(--secondary);
  }

  em {
    color: var(--pink-text);
    font-size: 12px;
    font-style: normal;
    font-weight: 650;
  }

  .failed {
    color: var(--pink-text);
    font-size: 12.5px;
  }

  .loading {
    display: flex;
    align-items: center;
    gap: 9px;
    font-size: 13px;
    font-weight: 650;
  }

  .note {
    padding-top: 10px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
