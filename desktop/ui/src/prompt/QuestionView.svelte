<script lang="ts">
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import { type Fields, flag, number, text, texts } from "../lib/read";
  import { RECORD } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import Select from "../parts/Select.svelte";
  import PromptButton from "./PromptButton.svelte";

  let { question }: { question: Fields } = $props();
  const choices = $derived(texts(question["choices"]));
  const withScreen = $derived(flag(desktop.preferences["with_screen"]));

  function record(screen: boolean): void {
    tell("record.start", { with_screen: screen });
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Escape") tell("question.ignore");
    if (event.key === "Enter" && !(event.target instanceof HTMLElement && event.target.closest("button")))
      record(withScreen);
  }
</script>

<svelte:window onkeydown={keys} />

<div class="question" role="alertdialog" aria-labelledby="question" tabindex="-1">
  <span class="icon"><Icon icon={RECORD} size={26} /></span>
  <div>
    <h1 id="question">{t("Record this meeting?")}</h1>
    <p class="ellipsis">{text(question["line"])}</p>
    <small class="ellipsis">{text(question["detail"])}</small>
    {#if choices.length > 1}
      <div class="choice">
        <Select
          title={t("Which meeting is this? Pick another event or a call outside the calendar.")}
          {choices}
          selected={number(question["chosen"]) ?? 0}
          choose={(index) => tell("question.choose", { index })}
        />
      </div>
    {/if}
    <label class="notes">
      <input
        type="checkbox"
        checked={flag(desktop.preferences["open_notes"])}
        onchange={(event) => tell("preferences.set", { open_notes: event.currentTarget.checked })}
      />
      {t("Open notes")}
    </label>
    <footer>
      <PromptButton text={t("Ignore")} act={() => tell("question.ignore")} />
      <PromptButton text={t("Audio only")} preferred={!withScreen} act={() => record(false)} />
      <PromptButton text={t("With screen")} preferred={withScreen} act={() => record(true)} />
    </footer>
  </div>
</div>

<style>
  .question {
    display: flex;
    gap: 12px;
    padding: 16px 14px 14px;
  }

  .icon {
    flex: none;
    color: var(--pink);
  }

  .question > div {
    min-width: 0;
    flex: 1;
  }

  h1 {
    font-size: 13.5px;
    font-weight: 650;
  }

  p {
    padding-top: 2px;
    color: var(--secondary);
    font-size: 12px;
  }

  small {
    display: block;
    padding-top: 2px;
    color: var(--secondary);
    font-size: 11px;
    opacity: 0.75;
  }

  .choice {
    padding-top: 8px;
  }

  .notes {
    display: flex;
    align-items: center;
    gap: 6px;
    padding-top: 9px;
    font-size: 11.5px;
  }

  input {
    width: 14px;
    height: 14px;
    accent-color: var(--pink);
  }

  footer {
    display: flex;
    gap: 6px;
    padding-top: 12px;
  }
</style>
