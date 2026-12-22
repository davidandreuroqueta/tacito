import { type Answer, call, reason, tell } from "../lib/bridge";
import { t } from "../lib/l10n";
import { type Plugin, readPlugins } from "../lib/plugins";
import { fields, flag, rows, text } from "../lib/read";

export class Plugins {
  opened = $state<string>();
  reviewing = $state<string>();
  removing = $state<string>();
  busy = $state<string[]>([]);
  readError = $state("");
  catalogError = $state("");
  changeError = $state("");
  hasKit = $state(true);
  broken = $state.raw<{ folder: string; error: string }[]>([]);

  private listed = $state.raw<unknown>([]);
  private catalog = $state.raw<unknown>([]);
  all = $derived<Plugin[]>(readPlugins(this.listed, this.catalog));
  current = $derived(this.all.find((plugin) => plugin.name === this.opened));

  async refresh(): Promise<Answer> {
    try {
      const answer = await call("plugins.list");
      const read = fields(answer);
      this.listed = read["plugins"];
      this.hasKit = flag(read["sdk"]);
      this.broken = rows(read["invalid"]).map((row) => ({
        folder: text(row["dir"]) ?? "",
        error: text(row["error"]) ?? "",
      }));
      this.readError = "";
      return answer;
    } catch (problem) {
      this.readError = t("I could not read the plugins: %@", reason(problem));
      return null;
    }
  }

  async readCatalog(): Promise<void> {
    try {
      this.catalog = fields(await call("plugins.catalog"))["plugins"];
      this.catalogError = "";
    } catch (problem) {
      this.catalogError = t("I could not read the bundled plugins: %@", reason(problem));
    }
  }

  private async change(name: string, method: string, given: Record<string, unknown> = {}): Promise<void> {
    if (this.busy.includes(name)) return;
    this.busy.push(name);
    this.changeError = "";
    try {
      await call(method, { name, ...given });
    } catch (problem) {
      this.changeError = t("The plugin could not be changed: %@", reason(problem));
    }
    this.busy = this.busy.filter((other) => other !== name);
    await Promise.all([this.refresh(), this.readCatalog()]);
  }

  install(name: string): void {
    void this.change(name, "plugins.install");
  }

  close(): void {
    this.opened = undefined;
    this.removing = undefined;
  }

  uninstall(name: string): void {
    this.reviewing = undefined;
    this.removing = undefined;
    void this.change(name, "plugins.uninstall");
  }

  enable(name: string, hash: string): void {
    this.reviewing = undefined;
    void this.change(name, "plugins.enable", { hash });
  }

  disable(name: string): void {
    void this.change(name, "plugins.disable");
  }

  async configure(name: string, key: string, value: string | undefined): Promise<void> {
    this.changeError = "";
    try {
      await call("plugins.config", { name, key, ...(value === undefined ? {} : { value }) });
    } catch (problem) {
      this.changeError = `${t("The value could not be saved")}: ${reason(problem)}`;
    }
    await this.refresh();
  }

  openFolder(folder: string): void {
    tell("open.folder", { folder });
  }
}

export const plugins = new Plugins();
