from __future__ import annotations

from dataclasses import dataclass

from tacito import ask_context, ask_session, llm, llm_claude
from tacito.ask_context import Source
from tacito.ask_session import State
from tacito.json_types import JsonObject

ROLE = "ask"
KNOWN_MEETINGS = "(no new meetings: use the meetings already shared in this conversation)"


@dataclass(frozen=True)
class Turn:
    session_id: str
    question: str
    sources: list[Source]
    task_lines: list[str]
    system: str
    timeout: float


@dataclass(frozen=True)
class Sent:
    state: State
    answer: str
    new_meetings: int
    reset: bool


def first_message(turn: Turn) -> str:
    return "\n".join([ask_context.context_text(turn.sources, turn.task_lines), "", "QUESTION:", turn.question])


def follow_up(question: str, fresh: list[Source]) -> str:
    blocks = [ask_context.meeting_block(s, b) for s, b in zip(fresh, ask_context.budgets(len(fresh)), strict=True)]
    shared = ["MORE MEETINGS:", "", *blocks] if blocks else [KNOWN_MEETINGS]
    return "\n".join([*shared, "", "QUESTION:", question])


def _request(state: State, turn: Turn, message: str) -> llm.Request:
    if state.provider == llm.Provider.CLAUDE_CODE:
        session = llm.ClaudeSession(
            session_id=state.claude_session,
            resume=state.turns > 0,
            workdir=llm_claude.workdir(),
            cost_before=state.claude_cost_usd,
        )
        return llm.Request(state.model, turn.system, message, turn.timeout, claude=session)
    return llm.Request(state.model, turn.system, message, turn.timeout, history=tuple(state.messages), cache=True)


def _record(state: State, message: str, *, turn: Turn, reply: llm.Reply, fresh: list[Source]) -> None:
    if state.turns == 0:
        state.context_chars += len(turn.system)
    state.turns += 1
    state.context_chars += len(message) + len(reply.text)
    state.folders += [s.folder for s in fresh if s.folder not in state.folders]
    if reply.session_cost_usd is not None:
        state.claude_cost_usd = reply.session_cost_usd
    if state.provider != llm.Provider.CLAUDE_CODE:
        state.messages += [{"role": "user", "content": message}, {"role": "assistant", "content": reply.text}]


def _start(turn: Turn, provider: str, model: str, *, reset: bool) -> Sent:
    state = State(turn.session_id, provider, model)
    message = first_message(turn)
    reply = llm.converse(ROLE, _request(state, turn, message))
    _record(state, message, turn=turn, reply=reply, fresh=turn.sources)
    return Sent(state, reply.text, len(turn.sources), reset)


def _continue(state: State, turn: Turn, *, fresh: list[Source], message: str) -> Sent:
    try:
        reply = llm.converse(ROLE, _request(state, turn, message))
    except llm.LLMError:
        if state.provider != llm.Provider.CLAUDE_CODE:
            raise
        return _start(turn, state.provider, state.model, reset=True)
    _record(state, message, turn=turn, reply=reply, fresh=fresh)
    return Sent(state, reply.text, len(fresh), False)


def send(turn: Turn) -> Sent:
    provider, model = llm.provider(), llm.model_for(ROLE)
    state = ask_session.load(turn.session_id)
    if state is None:
        return _start(turn, provider, model, reset=False)
    fresh = [s for s in turn.sources if s.folder not in state.folders]
    message = follow_up(turn.question, fresh)
    if not state.fits(provider, model, len(message)):
        return _start(turn, provider, model, reset=True)
    return _continue(state, turn, fresh=fresh, message=message)


def answer(turn: Turn) -> tuple[str, JsonObject]:
    sent = send(turn)
    ask_session.save(sent.state)
    info: JsonObject = {
        "id": sent.state.id,
        "turns": sent.state.turns,
        "context_chars": sent.state.context_chars,
        "new_meetings": sent.new_meetings,
        "reset": sent.reset,
    }
    return sent.answer, info
