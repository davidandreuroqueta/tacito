<script lang="ts">
  import { ChevronLeft, Play, Speech, Square } from "lucide";
  import { tell } from "../lib/bridge";
  import type { Person } from "../lib/directory";
  import { joined, shortDate } from "../lib/format";
  import { t } from "../lib/l10n";
  import { workspace } from "../main/workspace.svelte";
  import Avatar from "../parts/Avatar.svelte";
  import Bars from "../parts/Bars.svelte";
  import Checkbox from "../parts/Checkbox.svelte";
  import Icon from "../parts/Icon.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import ListCard from "../parts/ListCard.svelte";
  import Problem from "../parts/Problem.svelte";
  import { alsoKnownAs, firstName, people } from "./people.svelte";

  let { person, back }: { person: Person; back: () => void } = $props();
  const profile = $derived(people.profile);
  const open = $derived(people.tasks.filter((task) => !task.done).length);
  const voice = $derived.by(() => {
    if (people.samples > 0) {
      const learned = t("%lld samples learned · stays on this computer", people.samples);
      return { title: t("Recognized on its own"), text: learned };
    }
    const title = people.sample ? t("Named by hand") : t("I do not know their voice yet");
    return { title, text: t("Name it in Voices after the next meeting.") };
  });
</script>

<div class="profile">
  <button class="back" onclick={back}>
    <Icon icon={ChevronLeft} size={14} weight={2.4} />
    {t("People")}
  </button>
  <header>
    <Avatar name={person.name} large />
    <div>
      <h2 class="ellipsis" tabindex="-1" {@attach (heading) => heading.focus()}>{person.name}</h2>
      <p class="selectable">{alsoKnownAs(person, profile)}</p>
    </div>
  </header>
  {#if people.reading}
    <p class="quiet"><Bars color="var(--secondary)" height={11} width={2} /> {t("Loading the profile…")}</p>
  {/if}
  {#if people.profileError}<Problem text={people.profileError} />{/if}
  {#if profile}
    <dl>
      <div>
        <dd class="digits">{profile.total}</dd>
        <dt>{profile.total === 1 ? t("meeting") : t("meetings")}</dt>
      </div>
      <div>
        <dd class="digits">{open}</dd>
        <dt>{t("open tasks")}</dt>
      </div>
      <div>
        <dd class="digits">{shortDate(profile.first) ?? "—"}</dd>
        <dt>{t("first time")}</dt>
      </div>
    </dl>
    <h3 class="label">{t("Known voice")}</h3>
    <ListCard>
      <div class="voice">
        {#if people.sample}
          <button
            aria-label={people.playing ? t("Stop") : t("Listen to a few seconds of their voice")}
            onclick={() => void people.playSample()}
          >
            <Icon icon={people.playing ? Square : Play} size={12} filled />
          </button>
        {/if}
        <p><b>{voice.title}</b><small>{voice.text}</small></p>
      </div>
    </ListCard>
    {#if people.tasks.length > 0}
      <h3 class="label">{t("Pending tasks")}</h3>
      <ListCard>
        {#each people.tasks as task (task.key)}
          <div class="task">
            {#if task.id === undefined}
              <i></i>
            {:else}
              <Checkbox checked={task.done} help={t("Task done")} act={() => void people.mark(task.key)} />
            {/if}
            <p>
              <span class="selectable" class:done={task.done}>{task.text}</span>
              <small class="ellipsis">
                {joined([task.owner && t("From %@", task.owner), task.title, shortDate(task.date)])}
              </small>
            </p>
          </div>
        {/each}
      </ListCard>
    {/if}
    {#if profile.meetings.length > 0}
      <h3 class="label">{t("Meetings with %@", firstName(person))}</h3>
      <ListCard>
        {#each profile.meetings as meeting (meeting.folder)}
          <div class="meeting">
            <button onclick={() => void workspace.open(meeting.folder)}>
              <b class="digits">{shortDate(meeting.date)}</b>
              <span class="ellipsis">{meeting.title}</span>
            </button>
            {#if people.withVoices.includes(meeting.folder)}
              <IconButton
                icon={Speech}
                help={t("Voices: listen and name")}
                act={() => tell("window.show", { window: "voices", arguments: { folder: meeting.folder } })}
              />
            {/if}
          </div>
        {/each}
      </ListCard>
    {/if}
  {/if}
</div>

<style>
  .profile {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }

  .back {
    display: inline-flex;
    align-items: center;
    align-self: flex-start;
    gap: 4px;
    margin-left: -5px;
    color: var(--secondary);
    font-size: 13px;
    font-weight: 650;
  }

  .back:hover {
    color: var(--ink);
  }

  header {
    display: flex;
    align-items: center;
    gap: 14px;
  }

  header div {
    min-width: 0;
  }

  h2 {
    font-size: 19px;
    font-weight: 650;
  }

  header p {
    padding-top: 4px;
    color: var(--secondary);
    font-size: 13px;
  }

  .quiet {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--secondary);
    font-size: 13px;
  }

  dl {
    display: grid;
    gap: 8px;
    grid-template-columns: repeat(3, 1fr);
  }

  dl div {
    padding: 8px 11px;
    border: 1px solid var(--border);
    border-radius: 10px;
    background: var(--card);
  }

  dd {
    font-size: 18px;
    font-weight: 650;
  }

  dt,
  small {
    display: block;
    padding-top: 2px;
    color: var(--secondary);
    font-size: 12px;
  }

  h3 {
    padding: 7px 0 1px;
  }

  .voice {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 12px;
  }

  .voice button {
    display: inline-flex;
    width: 30px;
    height: 30px;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--strong);
    color: var(--on-strong);
  }

  b {
    font-weight: 650;
  }

  .task {
    display: flex;
    align-items: flex-start;
    gap: 9px;
    padding: 8px 12px;
  }

  .task + :global(div),
  .meeting + :global(div) {
    border-top: 1px solid var(--border);
  }

  .task p {
    min-width: 0;
  }

  .task i {
    width: 5px;
    height: 5px;
    flex: none;
    border-radius: 50%;
    margin: 6px 5.5px 0;
    background: color-mix(in srgb, var(--secondary) 60%, transparent);
  }

  .done {
    color: var(--secondary);
    text-decoration: line-through;
  }

  .meeting {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 6px 6px 6px 12px;
  }

  .meeting > button {
    display: flex;
    min-width: 0;
    height: 28px;
    flex: 1;
    align-items: center;
    gap: 10px;
    text-align: left;
  }

  .meeting b {
    width: 46px;
    flex: none;
    font-size: 13px;
  }

  .meeting > button:hover span {
    text-decoration: underline;
    text-decoration-color: rgb(var(--shade) / 30%);
    text-underline-offset: 2px;
  }
</style>
