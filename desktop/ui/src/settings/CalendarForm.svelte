<script lang="ts">
  import { call, reason } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { rows, text } from "../lib/read";
  import PillButton from "../parts/PillButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import Segments from "./Segments.svelte";

  type Kind = "link" | "account" | "file";
  let { done }: { done: () => void } = $props();
  let kind = $state<Kind>("link");
  let name = $state("");
  let address = $state("");
  let user = $state("");
  let secret = $state("");
  let busy = $state(false);
  let problem = $state("");
  let found = $state.raw<{ name: string; address: string }[]>();

  const kinds = $derived([
    { value: "link" as const, text: t("Private link") },
    { value: "account" as const, text: t("Account (CalDAV)") },
    { value: "file" as const, text: t("File (.ics)") },
  ]);
  const help = $derived(
    {
      link: t("Google, Outlook, iCloud and others give a private address that ends in .ics. Paste it here."),
      account: t("iCloud, Fastmail, Nextcloud and others. Use an app password if your account asks for one."),
      file: t("A calendar file that another program keeps up to date."),
    }[kind],
  );
  const ready = $derived(
    { link: secret !== "", account: address !== "" && user !== "" && secret !== "", file: address !== "" }[
      kind
    ],
  );

  async function attempt(work: () => Promise<void>): Promise<void> {
    busy = true;
    problem = "";
    try {
      await work();
    } catch (failure) {
      problem = reason(failure);
    }
    busy = false;
  }

  const add = (given: Record<string, string>) =>
    attempt(async () => {
      await call("calendar.add", { kind, name, address, user, secret, ...given });
      done();
    });

  const find = () =>
    attempt(async () => {
      const answer = await call("calendar.find", { kind, name, address, user, secret });
      found = rows(answer).map((row) => ({
        name: text(row["name"]) ?? "",
        address: text(row["address"]) ?? "",
      }));
    });

  function choose(next: Kind): void {
    kind = next;
    problem = "";
    found = undefined;
  }
</script>

<form
  onsubmit={(event) => {
    event.preventDefault();
    if (ready && !busy) void (kind === "account" ? find() : add({}));
  }}
>
  <Segments text={t("Add a calendar")} width={360} value={kind} choices={kinds} {choose} />
  <p>{help}</p>
  {#if kind === "link"}
    <input
      type="password"
      bind:value={secret}
      placeholder="https://…/basic.ics"
      aria-label={t("Private link")}
    />
  {:else}
    <input
      bind:value={address}
      placeholder={kind === "file" ? "/…/calendar.ics" : "https://caldav.icloud.com"}
      aria-label={t("Address")}
    />
  {/if}
  {#if kind === "account"}
    <input bind:value={user} placeholder={t("User")} aria-label={t("User")} autocomplete="off" />
    <input type="password" bind:value={secret} placeholder={t("Password")} aria-label={t("Password")} />
  {:else}
    <input bind:value={name} placeholder={t("Name (optional)")} aria-label={t("Name (optional)")} />
  {/if}
  {#if problem}<Problem text={problem} />{/if}
  {#if found}
    <ul>
      {#each found as calendar (calendar.address)}
        <li>
          <span class="ellipsis">{calendar.name}</span>
          <PillButton
            text={t("Add")}
            {busy}
            act={() => void add({ name: calendar.name, address: calendar.address })}
          />
        </li>
      {/each}
    </ul>
  {/if}
  <footer>
    <PillButton text={t("Cancel")} act={done} />
    {#if kind === "account"}
      <PillButton text={t("Find calendars")} look="filled" {busy} disabled={!ready} act={() => void find()} />
    {:else}
      <PillButton text={t("Add")} look="filled" {busy} disabled={!ready} act={() => void add({})} />
    {/if}
  </footer>
</form>

<style>
  form {
    display: flex;
    flex-direction: column;
    gap: 9px;
    padding: 14px;
  }

  p {
    color: var(--secondary);
    font-size: 12px;
  }

  input {
    height: 30px;
    padding: 0 9px;
    border: 1px solid transparent;
    border-radius: 7px;
    background: var(--chip);
    font-size: 13px;
  }

  input:focus {
    border-color: color-mix(in srgb, var(--ink) 30%, transparent);
  }

  li {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 4px 0;
    font-size: 13px;
  }

  footer {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
  }
</style>
