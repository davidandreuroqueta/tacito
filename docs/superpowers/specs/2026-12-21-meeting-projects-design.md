# Meeting projects: ask at the end, learn, assign alone

## Intent

The user wants every meeting filed under a project (a client, a product, an internal workstream) or explicitly under
none, without typing it each time. When a recording ends, Tácito proposes the project; the user confirms, changes it,
creates a new one or says "no project". Tácito learns from those answers until it is confident enough to assign the
project by itself, and still says what it did so a mistake never goes unnoticed.

The title and the attendees are the main clues (decided by the user on 2026-12-16). Recurring meetings follow the
earlier meetings of the same calendar series.

## Goals

- At the end of a recording the finished notice (floating panel) shows the project and lets the user pick another one,
  pick "No project" or create a new project.
- Three levels: no clue (ask, nothing preselected), a guess (ask with the guess preselected), confident (assigned alone,
  shown as "Assigned automatically", still changeable).
- Learning comes only from the user's own history: every meeting folder whose `meta.json` has a project decision.
- The project can be changed later from the meeting (Share section of the panel and the main window).
- `project` reaches the index (already a column), the plugin envelope and the SharePoint front matter.

## Non-goals

- The project never decides whether a meeting is uploaded (decided by the user on 2026-12-21). Sending stays a
  separate choice per meeting.
- Shared project lists across a team. The list is the user's own (decided on 2026-12-16).
- SharePoint folders by project. Folders stay person and month; `project` is one more front matter field.
- A language model choosing the project. Scoring is deterministic, offline and explainable.
- The Linux and Windows app. It keeps the new keys untouched (unknown keys are kept) and does not ask yet.

## Anti-goals

- A wrong project assigned silently. Automatic assignments are always shown.
- A slow end of recording. Scoring reads only `meta.json` files and runs off the main thread.
- Learning from its own guesses as if they were answers (a feedback loop). Guesses the user never touched weigh less.

## Approaches

1. **Nearest meetings scored on title, attendees and series (chosen).** Every earlier decided meeting votes for its
   project with a similarity weight. Instant, offline, explainable ("same series as 3 meetings of Acme").
2. Rules per project (title words, email domains). Predictable, but internal meetings have no external domain and the
   user would maintain rules by hand.
3. The summary model picks the project. Good with internal meetings, but it runs minutes after the recording, needs a
   model call and cannot explain itself; the question would come too late.

## Design

### Data

- `meta.json` gains `project` (string, the project name, or `null` for "no project") and `project_source`:
  - `you`: the user chose it (including "no project");
  - `suggested`: Tácito preselected a guess and the user did not change it;
  - `auto`: Tácito assigned it alone;
  - `imported`: `import --project`.
  Without `project_source` the meeting is undecided. Readers treat a legacy `project` string without a source as
  `imported`.
- `<meetings_dir>/projects.json`: `{"version": 1, "projects": ["Acme", "Northwind"]}`, the user's list in creation
  order. Written by the app (new project). The names offered are this list plus any project found in history.

### Scoring (`TacitoCore/ProjectGuess.swift`, pure, unit tested)

Input: the new meeting (title, participants, calendar series id) and the history (the same fields plus project,
source and start). Only the 300 most recent decided meetings count.

- Participants are normalised (lowercased, trimmed, emails kept as emails) and the user's own names and emails are
  dropped, as are participants present in more than half of the history (the user and the team's bots).
- Title words: lowercased, accents folded, digits, the app names and words of one or two letters dropped.
- Similarity with an earlier meeting: 1 when the series id matches; otherwise
  `0.65 × weighted Jaccard of participants + 0.35 × weighted Jaccard of title words`, with inverse frequency weights so
  common words and people count less.
- Each earlier meeting votes `similarity² × weight` for its project (`no project` is a class too); weight is 1 for
  `you` and `imported`, 0.5 for `suggested` and `auto`.
- Confidence = winner votes / all votes. Evidence = number of earlier meetings with similarity ≥ 0.5 for the winner.
- Levels: **auto** when confidence ≥ 0.85 and evidence ≥ 3; **suggest** when confidence ≥ 0.5 and the best
  similarity ≥ 0.25; otherwise **ask**.
- The result carries a reason for the user: same series (n meetings), or shared attendees, or a similar title.
- The other names are ordered by vote, then by how often and how recently they were used.

### End of recording

- The app scores in the background when the recording closes, then shows the finished notice.
- **auto**: writes `project` with `auto`; the panel says "Project: Acme · assigned automatically".
- **suggest**: writes `project` with `suggested`; the panel says "Project: Acme · suggested".
- **ask**: writes nothing; the panel shows "Project: Choose…".
- The panel has a pop-up with: the ranked projects, "No project", a separator and "New project…". Choosing writes
  `project` with `you` at once. "New project…" asks for the name in a small dialog, adds it to `projects.json` and
  assigns it.
- The system notification (when allowed) adds the project to its body; it cannot hold a pop-up.

### Later changes

- The Share section of the meeting (panel and main window) shows the project with the same pop-up. A change writes
  `you`.

### Pipeline and plugins

- The plugin `meeting` block gains `project` (string or `null`, with the `meeting.meta` scope).
- The SharePoint front matter gains `project`.
- `import --project` writes `project_source: "imported"`.
- `docs/data-format.md`, `docs/plugins.md`, the contract samples and the SharePoint README change together.

## Left to the builder

- The exact layout of the pop-up in the panel, within the current 360 pt width.
- Thresholds are constants in `ProjectGuess`; tune them with tests on invented histories.
