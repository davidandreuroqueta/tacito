<script lang="ts">
  import { ChevronRight, Speech } from "lucide";
  import { onMount } from "svelte";
  import { joined, shortDate } from "../lib/format";
  import { t } from "../lib/l10n";
  import Avatar from "../parts/Avatar.svelte";
  import Bars from "../parts/Bars.svelte";
  import Icon from "../parts/Icon.svelte";
  import ListCard from "../parts/ListCard.svelte";
  import SearchField from "../parts/SearchField.svelte";
  import ProfileView from "./ProfileView.svelte";
  import { people } from "./people.svelte";

  const MOST = 200;

  onMount(() => {
    if (people.all.length === 0) void people.refresh();
    const unfollow = people.follow();
    return () => {
      people.stop();
      unfollow();
    };
  });

  function last(date: string | undefined): string | undefined {
    const day = shortDate(date);
    return day && t("last %@", day);
  }
</script>

{#if people.selected}
  <ProfileView person={people.selected} />
{:else}
  <div class="people">
    <SearchField text={t("Search person or email")} bind:value={people.filter} />
    {#if people.loading && people.all.length === 0}
      <p class="quiet">
        <Bars color="var(--secondary)" height={11} width={2} />
        {t("Reading your meetings…")}
      </p>
    {/if}
    {#if people.error}<p class="quiet">{people.error}</p>{/if}
    {#if people.visible.length > 0}
      <h2 class="label">{t("%lld people", people.visible.length)}</h2>
      <ListCard>
        {#each people.visible.slice(0, MOST) as person (person.name)}
          <button onclick={() => void people.open(person)}>
            <Avatar name={person.name} />
            <span class="text">
              <b class="ellipsis">{person.name}</b>
              <small>
                {#if person.invitedToday}<em>{t("Today")}</em>{/if}
                {joined([t("%lld meetings", person.meetings), last(person.last)])}
              </small>
            </span>
            {#if person.knownVoice}
              <small><Icon icon={Speech} size={13} /> {t("known voice")}</small>
            {/if}
            <i><Icon icon={ChevronRight} size={14} weight={2.2} /></i>
          </button>
        {/each}
      </ListCard>
    {/if}
  </div>
{/if}

<style>
  .people {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }

  .quiet {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--secondary);
    font-size: 13px;
  }

  h2 {
    padding: 6px 0 3px;
  }

  button {
    display: flex;
    width: 100%;
    align-items: center;
    gap: 10px;
    padding: 9px 12px;
    text-align: left;
  }

  button + :global(button) {
    border-top: 1px solid var(--border);
  }

  button:hover {
    background: var(--chip);
  }

  .text {
    display: flex;
    min-width: 0;
    flex: 1;
    flex-direction: column;
    gap: 2px;
  }

  b {
    font-weight: 650;
  }

  small {
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--secondary);
    font-size: 12px;
  }

  em {
    padding: 1px 7px;
    border-radius: 8px;
    background: var(--soft);
    color: var(--pink-text);
    font-size: 11px;
    font-style: normal;
    font-weight: 650;
  }

  i {
    margin-right: -5px;
    color: color-mix(in srgb, var(--secondary) 60%, transparent);
  }
</style>
