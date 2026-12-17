import { type Message, type SessionInfo, readReply } from "../lib/assistant";
import { call, reason, tell } from "../lib/bridge";
import { t } from "../lib/l10n";

export class Chat {
  messages = $state.raw<Message[]>([]);
  input = $state("");
  thinking = $state(false);
  scoped = $state(true);
  info = $state.raw<SessionInfo>();
  canSend = $derived(this.input.trim() !== "" && !this.thinking);

  private session = crypto.randomUUID();

  ask(question: string, folder?: string): void {
    this.input = question;
    void this.send(folder);
  }

  async send(folder?: string): Promise<void> {
    if (!this.canSend) return;
    const question = this.input.trim();
    const session = this.session;
    this.input = "";
    this.add({ role: "user", text: question, sources: [] });
    this.thinking = true;
    const outcome = await this.answer({ session, question, ...(folder ? { folder } : {}) });
    if (this.session !== session) return;
    this.thinking = false;
    this.add(outcome);
  }

  private async answer(given: Record<string, unknown>): Promise<Omit<Message, "id">> {
    try {
      const reply = readReply(await call("ask.question", given));
      if (given["session"] === this.session) this.info = reply.session;
      return { role: "assistant", text: reply.answer, sources: reply.sources };
    } catch (problem) {
      return { role: "failure", text: t("I could not answer: %@", reason(problem)), sources: [] };
    }
  }

  private add(message: Omit<Message, "id">): void {
    const id = (this.messages.at(-1)?.id ?? 0) + 1;
    this.messages = [...this.messages, { ...message, id }];
  }

  restart(): void {
    tell("ask.end", { session: this.session });
    this.session = crypto.randomUUID();
    this.messages = [];
    this.input = "";
    this.info = undefined;
    this.thinking = false;
  }
}
