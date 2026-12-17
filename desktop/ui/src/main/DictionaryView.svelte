<script lang="ts">
  import { X } from "lucide";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";
  import Page from "../parts/Page.svelte";
  import Problem from "../parts/Problem.svelte";
  import SectionHeading from "../parts/SectionHeading.svelte";
  import { dictionary } from "./dictionary.svelte";
  import { sectionTitle } from "./sections";

  dictionary.load();
</script>

<Page
  title={sectionTitle("dictionary")}
  subtitle={t("Names, products, acronyms and jargon that the transcription must spell correctly.")}
  gap={20}
>
  <form
    onsubmit={(event) => {
      event.preventDefault();
      dictionary.add();
    }}
  >
    <input bind:value={dictionary.typed} placeholder={t("Add a word or a name, e.g. IBKR")} />
    <button disabled={!dictionary.canAdd}>{t("Add")}</button>
  </form>
  {#if dictionary.error}<Problem text={dictionary.error} />{/if}
  <section>
    <SectionHeading title={t("Your words")} trailing={String(dictionary.terms.length)} />
    {#if dictionary.loaded && dictionary.terms.length === 0}
      <p class="none">{t("No words yet. Add the ones the transcription gets wrong.")}</p>
    {/if}
    <ul>
      {#each dictionary.terms as term (term)}
        <li>
          {term}
          <button aria-label={t("Remove %@", term)} onclick={() => dictionary.remove(term)}>
            <Icon icon={X} size={11} weight={3} />
          </button>
        </li>
      {/each}
    </ul>
  </section>
  {#if dictionary.base.length > 0}
    <section>
      <SectionHeading title={t("From the configuration")} trailing={String(dictionary.base.length)} />
      <ul>
        {#each dictionary.base as term (term)}<li class="fixed">{term}</li>{/each}
      </ul>
    </section>
  {/if}
  <p class="help">
    {t("The words help whisper on the next meetings you transcribe. Engines without a glossary ignore them.")}
  </p>
</Page>

<style>
  form {
    display: flex;
    gap: 8px;
    margin-top: -2px;
  }

  input {
    height: 36px;
    flex: 1;
    padding: 0 12px;
    border-radius: 10px;
    background: var(--chip);
    font-size: 14px;
  }

  input:focus {
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--ink) 35%, transparent);
  }

  form button {
    height: 36px;
    padding: 0 16px;
    border-radius: 18px;
    background: var(--strong);
    color: var(--on-strong);
    font-size: 13px;
    font-weight: 550;
  }

  form button:disabled {
    color: color-mix(in srgb, var(--on-strong) 60%, transparent);
    opacity: 0.5;
  }

  section {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding-top: 3px;
  }

  ul {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }

  li {
    display: inline-flex;
    height: 30px;
    align-items: center;
    gap: 5px;
    padding: 0 8px 0 10px;
    border: 1px solid var(--hairline);
    border-radius: 15px;
    background: var(--card);
    font-size: 13px;
  }

  li button {
    color: var(--secondary);
  }

  li button:hover {
    color: var(--ink);
  }

  .fixed {
    padding: 0 10px;
    border-color: transparent;
    background: var(--chip);
    color: var(--secondary);
  }

  .none,
  .help {
    color: var(--secondary);
    font-size: 13px;
  }

  .help {
    padding-top: 3px;
    font-size: 12px;
  }
</style>
