<script lang="ts">
  import { Power } from "lucide";
  import ClientIcon from "../connect/ClientIcon.svelte";
  import { tell } from "../lib/bridge";
  import { connected, isActive } from "../lib/connections";
  import { desktop } from "../lib/desktop.svelte";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { relative } from "../lib/meetings";
  import { initials } from "../lib/people";
  import Dot from "../parts/Dot.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import Logo from "../parts/Logo.svelte";
  import { needsAttention } from "../settings/checks";
  import NavigationItem from "./NavigationItem.svelte";
  import RecordingCard from "./RecordingCard.svelte";
  import { NAVIGATION, sectionIcon, sectionTitle } from "./sections";
  import { workspace } from "./workspace.svelte";

  const missing = $derived(needsAttention(desktop.checks));
  const using = $derived(connected(workspace.connections.clients));
  const state = $derived(
    {
      listening: { text: t("Listening"), color: "var(--green-dot)" },
      asking: { text: t("Meeting detected"), color: "var(--orange)" },
      recording: { text: t("Recording · %@", duration(desktop.seconds)), color: "var(--pink)" },
      transcribing: { text: t("Transcribing"), color: "var(--blue)" },
      paused: { text: t("Paused"), color: "var(--gray)" },
    }[desktop.phase],
  );
  const usage = $derived.by(() => {
    const latest = using[0];
    if (!latest) return t("No AI has used your meetings yet");
    const name = workspace.clients.find((client) => client.id === latest.id)?.name ?? latest.id;
    return t("%@ used your meetings %@", name, latest.last ? relative(latest.last, new Date()) : "");
  });
</script>

<nav>
  <p class="brand"><Logo size={26} /> Tácito</p>
  <div class="list">
    {#each NAVIGATION as section (section)}
      <NavigationItem
        text={sectionTitle(section)}
        icon={sectionIcon(section)}
        selected={workspace.section === section}
        act={() => workspace.go(section)}
      >
        {#if section === "meetings" && desktop.phase === "transcribing"}
          <span class="count digits">{desktop.pending + 1}</span>
        {/if}
      </NavigationItem>
    {/each}
  </div>
  <div class="card"><RecordingCard /></div>
  <div class="list">
    <NavigationItem
      text={sectionTitle("connect")}
      icon={sectionIcon("connect")}
      help={usage}
      selected={workspace.section === "connect"}
      act={() => workspace.go("connect")}
    >
      {#if using.length === 0}
        <Dot color="color-mix(in srgb, var(--secondary) 50%, transparent)" hollow />
      {:else}
        <span class="clients">
          {#each using.slice(0, 2) as client (client.id)}<i><ClientIcon id={client.id} size={18} /></i>{/each}
        </span>
        {#if using.some((client) => isActive(client, new Date()))}<Dot color="var(--green-dot)" />{/if}
      {/if}
    </NavigationItem>
    <NavigationItem
      text={sectionTitle("settings")}
      icon={sectionIcon("settings")}
      selected={workspace.section === "settings"}
      act={() => workspace.go("settings")}
    >
      {#if missing}<Dot color="var(--pink)" size={6} />{/if}
    </NavigationItem>
  </div>
  <footer>
    <span class="me">{initials(desktop.me)}</span>
    <div>
      <p class="name ellipsis">{desktop.me}</p>
      <p class="state">
        <Dot color={state.color} size={6} /> <span class="ellipsis digits">{state.text}</span>
      </p>
    </div>
    <IconButton
      icon={Power}
      size={14}
      box={24}
      help={t("Quit Tácito")}
      act={() => tell("app.menu", { action: "quit" })}
    />
  </footer>
</nav>

<style>
  nav {
    display: flex;
    width: 232px;
    flex: none;
    flex-direction: column;
  }

  .brand {
    display: flex;
    align-items: center;
    gap: 9px;
    padding: 24px 18px 18px;
    font-size: 15px;
    font-weight: 600;
  }

  .list {
    display: flex;
    flex-direction: column;
    gap: 2px;
    padding: 0 10px;
  }

  .card {
    padding: 12px 12px 10px;
    margin-top: auto;
  }

  .count {
    color: var(--secondary);
    font-size: 11px;
    font-weight: 500;
  }

  .clients {
    display: flex;
    flex: none;
  }

  .clients i {
    display: block;
    overflow: hidden;
    border: 1.5px solid var(--sidebar);
    border-radius: 50%;
    background: #ffffff;
  }

  .clients i + i {
    margin-left: -5px;
  }

  footer {
    display: flex;
    align-items: center;
    gap: 9px;
    padding: 12px 18px;
    border-top: 1px solid var(--hairline);
    margin-top: 8px;
  }

  footer div {
    min-width: 0;
    flex: 1;
  }

  .me {
    display: inline-flex;
    width: 26px;
    height: 26px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--strong);
    color: var(--on-strong);
    font-size: 11px;
    font-weight: 600;
  }

  .name {
    font-size: 13px;
    font-weight: 500;
  }

  .state {
    display: flex;
    align-items: center;
    gap: 5px;
    padding-top: 1px;
    color: var(--secondary);
    font-size: 11.5px;
  }
</style>
