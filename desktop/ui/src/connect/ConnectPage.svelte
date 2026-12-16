<script lang="ts">
  import { AppWindow, ListChecks, Monitor, Quote, Search, TextQuote, UserRound } from "lucide";
  import { connected, isActive } from "../lib/connections";
  import { t } from "../lib/l10n";
  import { relative } from "../lib/meetings";
  import { sectionTitle } from "../main/sections";
  import { workspace } from "../main/workspace.svelte";
  import Dot from "../parts/Dot.svelte";
  import Icon from "../parts/Icon.svelte";
  import Page from "../parts/Page.svelte";
  import Group from "../settings/Group.svelte";
  import Heading from "../settings/Heading.svelte";
  import Row from "../settings/Row.svelte";
  import ClientIcon from "./ClientIcon.svelte";
  import ConnectButton from "./ConnectButton.svelte";
  import ConnectionCard from "./ConnectionCard.svelte";
  import ConnectSheet from "./ConnectSheet.svelte";

  const REFRESH_MS = 30_000;
  let sheet = $state<string>();
  const clients = $derived(workspace.clients);
  const latest = $derived(connected(workspace.connections.clients)[0]);
  const tools = $derived([
    { icon: Search, name: "search_meetings", text: t("Search meetings by person, topic or phrase") },
    { icon: TextQuote, name: "transcript", text: t("Read the transcript or the notes of a meeting") },
    { icon: ListChecks, name: "open_tasks", text: t("See the open tasks, of everyone or of one person") },
    { icon: UserRound, name: "person", text: t("See a person's meetings and pending tasks") },
  ]);
  const examples = $derived([
    t("What did I agree with Acme last week?"),
    t("Which tasks does Alice still owe me?"),
    t("Write the status update for my team from this week's meetings."),
    t("Prepare me for my 1:1 with Dan: what did we talk about last time?"),
  ]);

  $effect(() => {
    void workspace.refreshConnections();
    const refresh = setInterval(() => void workspace.refreshConnections(), REFRESH_MS);
    return () => clearInterval(refresh);
  });

  function since(date: Date | undefined): string {
    return date ? relative(date, new Date()) : "";
  }
</script>

<Page gap={26}>
  <Heading
    title={sectionTitle("connect")}
    subtitle={t(
      "Tácito is also an MCP server on this computer. Connect Claude, Codex, Cursor, Gemini and others, and ask them about your meetings from wherever you work.",
    )}
  />
  <div class="center"><ConnectButton {clients} act={() => (sheet = "claude-code")} /></div>
  {#if latest}
    {@const name = clients.find((client) => client.id === latest.id)?.name ?? latest.id}
    <div class="latest">
      <ClientIcon id={latest.id} size={30} />
      <p>
        {t("%@ used your meetings %@", name, since(latest.last))}
        <small>{t("%lld sessions · %lld questions to Tácito", latest.sessions, latest.questions)}</small>
      </p>
      <Dot
        size={8}
        color={isActive(latest, new Date())
          ? "var(--green-dot)"
          : "color-mix(in srgb, var(--secondary) 40%, transparent)"}
      />
    </div>
  {/if}
  <section>
    <h2>{t("Your AI tools")}</h2>
    <div class="grid">
      {#each clients.filter((client) => client.id !== "other") as client (client.id)}
        <ConnectionCard
          {client}
          connection={workspace.connections.clients.find((connection) => connection.id === client.id)}
          act={() => (sheet = client.id)}
        />
      {/each}
    </div>
  </section>
  {#if workspace.connections.others.length > 0}
    <Group title={t("Other apps that connected")}>
      {#each workspace.connections.others as other (other.id)}
        <Row
          title={other.name ?? other.id}
          subtitle={t("%lld questions · last %@", other.questions, since(other.last))}
        />
      {/each}
    </Group>
  {/if}
  <Group
    title={t("What your AI can do with Tácito")}
    footer={t("Read only: it can never change, delete or record anything.")}
  >
    {#each tools as tool (tool.name)}
      <div class="tool">
        <span><Icon icon={tool.icon} size={15} /></span>
        <p>{tool.text}<code>{tool.name}</code></p>
      </div>
    {/each}
  </Group>
  <Group title={t("Ask your AI things like")}>
    {#each examples as example (example)}
      <p class="example selectable"><Icon icon={Quote} size={12} /> {example}</p>
    {/each}
  </Group>
  <Group
    title={t("Privacy")}
    footer={t(
      "Tácito keeps a local note of which app connected, when and how many questions it asked, never what it asked.",
    )}
  >
    <Row
      title={t("It runs on this computer")}
      subtitle={t("Your AI starts Tácito as a local process; there is no server on the internet.")}
    >
      <i><Icon icon={Monitor} size={16} /></i>
    </Row>
    <Row
      title={t("What your AI reads goes to its provider")}
      subtitle={t("As in any chat: if Claude reads a transcript, Anthropic receives it.")}
    >
      <i><Icon icon={AppWindow} size={16} /></i>
    </Row>
  </Group>
</Page>
{#if sheet}<ConnectSheet {clients} first={sheet} done={() => (sheet = undefined)} />{/if}

<style>
  .center {
    display: flex;
    justify-content: center;
  }

  .latest {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 13px;
    border: 1px solid var(--hairline);
    border-radius: 12px;
    background: var(--card);
  }

  .latest p {
    flex: 1;
    font-weight: 500;
  }

  small {
    display: block;
    padding-top: 2px;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 400;
  }

  h2 {
    padding: 0 0 10px 4px;
    color: var(--secondary);
    font-size: 13px;
    font-weight: 500;
  }

  .grid {
    display: grid;
    gap: 12px;
    grid-template-columns: 1fr 1fr;
  }

  .tool {
    --inset: 54px;

    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 14px;
  }

  .tool span {
    display: flex;
    width: 28px;
    height: 28px;
    align-items: center;
    justify-content: center;
    border-radius: 7px;
    background: var(--chip);
  }

  code {
    display: block;
    padding-top: 2px;
    color: var(--secondary);
    font-family: ui-monospace, "SF Mono", "Cascadia Mono", "DejaVu Sans Mono", monospace;
    font-size: 11.5px;
    letter-spacing: 0;
  }

  .example {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 14px;
  }

  .example :global(svg),
  i {
    color: var(--secondary);
  }
</style>
