<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.gif">
    <source media="(prefers-color-scheme: light)" srcset="assets/banner-light.gif">
    <img src="https://raw.githubusercontent.com/johngaynor/ocnus-ai/main/assets/banner-light.gif" width="822" alt="OCNUS in block letters, beside Ocnus on his rock plaiting a rope that his donkey eats as fast as he makes it">
  </picture>
</p>

# ocnus

A software factory: agent skills, and the Herdr setup to run them, that take a
Linear card from its title to a merged pull request. The `ocnus` CLI is
the orchestrator in it: it opens a tab for each agent, starts it, records how
each step ended and moves the card in Linear. The words these docs use, such
as step, phase and harness, are in [GLOSSARY.md](GLOSSARY.md).

## Status

ocnus takes a Linear card from its title to a merged pull request today.
Six skills do the work, one for each step an agent runs, and a seventh,
`brief`, catches you up on a session:

| Skill | What it does |
|---|---|
| `sdlc-define` | The define step: sets a card's type and writes its Specification |
| `sdlc-plan` | The plan step: reads the card and the code, and writes the Plan |
| `sdlc-breakdown` | The breakdown step: decides whether the card is one piece or several slices, then asks you to approve it, unless you have turned that approval off, and once it is approved records in Linear the other cards it waits on, and the cards in Todo that wait on it |
| `sdlc-build` | The build step: builds an approved card in its task, making the change the Plan describes, running the tests and committing, pushing nothing |
| `sdlc-review` | The review step: checks the build step's work against the card's Done when, writes what it found on the card as its Review, and sends what is not met back to the build step |
| `sdlc-pr` | The pr step: pushes a reviewed card's branch, opens its pull requests, moves the card to In Review and waits while you merge them, running no watch of its own: ocnus's watch records the merge and finishes the task. It never merges |
| `brief` | Not a step: a catch-up on the session, in no more than five lines and three parts: the original task, what has happened so far, and what the agent is working on right now. In a session ocnus started for a card, it reads the card, with its parent card and Linear project, `task log` and the branch's commits. For a slice it reads the parent card too, and gives the card's place among its slices, as slice 2 of 4, and which of them have shipped; for a card with slices of its own, which of those have. Say "brief" or `/brief` in any Claude Code session for one, or run `ocnus task brief <space> <card>` for the brief of a card's agent without going to its tab. It records nothing, is never an answer to a question, and never stops a run |

They live in [skills/](skills/). `ocnus install` links them into
`~/.claude/skills`, so any Claude Code session on the machine can run one by
name, such as `/sdlc-define ABC-122`.

Whenever a skill ends or pauses, it hands off with a block: which step it was,
on the block's `step:` line, and whether it is `done`, `needs-human` or
`failed`. A `done` block also names
the step that comes next. The agent records each block with
`ocnus task handoff`, and your answer when you reply to a question.
`ocnus task log` shows them for a card, with how long each step took, and
the Steps panel in Herdr shows the same for the card whose tab is selected.
With no card, both list the space's cards and where each stands.
A `needs-human` stop opens with a brief, above its block, with the question
as what is happening now, and "brief" or `/brief` gets one at any time. A
brief is never a hand-off: it is never recorded, so the log and the Steps
panel read after it as they did before. `ocnus task brief <space> <card>`
gives you the brief of a card's agent from outside its tab, and leaves the
agent alone (see [Tasks](#tasks)).

**What a machine needs.** ocnus runs on macOS or Linux. It needs:

- [Herdr](https://herdr.dev), with the `herdr-app` and `hc` commands its
  install brings, and `~/.local/bin`, where it puts them, on your `PATH`.
  Its app has to be opened once, and signed in, before
  ocnus's panels can be linked into it, but not before
  `ocnus install`; see
  [herdr/README.md](herdr/README.md#set-up-a-clean-machine).
- [Claude Code](https://claude.com/claude-code), as the `claude` command: the
  harness each agent runs in, unless `OCNUS_HARNESS` names another.
- Node, with npm, to install ocnus and to update it; see
  [Setting up a machine](#setting-up-a-machine).
- A Linear API key with Write permission, saved with `ocnus linear key`;
  see [herdr/README.md](herdr/README.md#seeing-a-spaces-cards).
- `git`, `jq`, `curl`, `sqlite3`, which macOS ships, and `gh`, signed in with
  `gh auth login`. `curl` and `jq` reach Linear, `jq` also reads the settings
  file, `sqlite3` records the hand-offs (see
  [herdr/README.md](herdr/README.md#hand-offs)), and `gh` opens and watches
  the pull requests (see [Tasks](#tasks)).

**What is still off.** `task start` runs no repo's `setup` recipe unless
`OCNUS_SETUP=1` is set, while the local environment each task gets is
worked out. Until then the build step itself installs into each worktree what
the tests need, and [`just`](https://just.systems) matters only once setup is
on; see [what a repo provides](herdr/README.md#what-a-repo-provides). On
Linux, the CPU mod in the `default` layout shows an error where its reading
would be, since it reads macOS's `/usr/bin/top`, and so does the Memory mod
above it, which reads macOS's `sysctl`, `vm_stat` and `ps`.

## Setting up a machine

```sh
npm install -g @johngaynor/ocnus
ocnus install
```

`ocnus install` links this repo into the tools on a machine, and
`ocnus update` keeps it current. That covers the Herdr setup, the skills,
and the two phase profiles in [agents/](agents/), which it links into
`~/.claude/agents`; see [herdr/README.md](herdr/README.md) for the full
walkthrough. `install` ends by telling you to switch Herdr to the `default`
layout, which holds ocnus's panels: the Ocnus spaces panel, the Cards
and Steps panels, the Step counts section right above the Usage section,
which is above Memory and CPU, the Layout dropdown and the settings button.
Herdr's own Agents section is not on it. Herdr starts on
its own layout, which has no Layout dropdown, so the first switch is
`ctrl-shift-l`, pressed until `default` shows. The Layout dropdown lists
`showcase` and `vibe` too. `showcase` places every mod ocnus ships, each in
a block of its own, so that you can see each one working before you choose
what to put in a layout of your own. `vibe` is three columns for steering
every agent without reading code, with no files, diffs or split terminals,
and the dropdown again, to come back to `default`. The `layouts/vibe.json`
row in [herdr/README.md](herdr/README.md#whats-here) says what each column
holds.

In a terminal, `ocnus install` and `ocnus help`, which `ocnus` with no
command is too, open with a banner: OCNUS in block letters beside Ocnus on
his rock, plaiting a rope that his donkey eats as fast as he makes it. A
terminal at least 79 columns wide and 24 rows tall, whose `TERM` is not
`dumb`, shows the whole banner. It moves once, for about three seconds, then
stays, and the command goes on below it; Ctrl-C while it moves stops
`ocnus` before the command runs. With `NO_COLOR` set, it is still and has no
colour. Any other terminal at least 44 columns wide gets the OCNUS letters
alone, six lines, in colour unless `NO_COLOR` is set or `TERM` is `dumb`.
Piped or sent to a file, or in a terminal narrower than 44 columns, both
print what they print without it, so `ocnus help | less` reads as it
always has. No other command shows either, nor does the usage an unknown
command gets.

Neither `install` nor `update` needs the Herdr app open, or even opened
before. The mods and layouts go in Herdr's folder, `~/.config/herdr-app`,
which Herdr makes when it is first opened. Until then, both link the skills
and the profiles and make the settings file, and say that the mods and
layouts wait: open Herdr once, then run `ocnus update`. Once Herdr has
been opened, they link the mods and layouts whether the app is open or not.
With it open, they refresh it, so it reads them at once; with it closed, it
reads them when it starts.

Both also write a launchd agent,
`~/Library/LaunchAgents/com.johngaynor.ocnus.merges.plist`, and load it,
so that ocnus's watch on the merges (see [Tasks](#tasks)) comes back by
itself after a restart. launchd runs `ocnus task merges --wake` once the
launchd agent is loaded, as at login, and every minute after, with the `PATH`
of the `install` or `update` that wrote it, and its `OCNUS_HOME` if set.
`update` writes and loads it again when that has changed, such as after a
change to your `PATH`, and loads it again if it was booted out. Once the
`ocnus` it names is gone, as after `npm uninstall`, the launchd agent
removes its own file and boots itself out of launchd. On a machine with no
`launchctl`, both say so and write nothing, and the watch then comes back
only when an `ocnus` command wakes it.

`ocnus status` says whether herdr-core, which runs each agent's
terminal, is running. Not running is in order, since `task new` and
`task start` start it; Herdr not installed is a problem, which makes `status`
exit non-zero. The app being closed is in order, and so is Herdr never
opened: the mods and layouts are then listed as `waiting`. See
[herdr/README.md](herdr/README.md#keeping-a-machine-up-to-date).

Under `Watch on the merges:`, `status` also shows ocnus's watch on the
merges (see [Tasks](#tasks)), from what it leaves, and never starts it. The
first line says it is running, with how long ago its last pass began and how
many cards wait on their merge, or that it is not running and no card waits.
Either one is in order. While cards wait, it is a problem, which makes
`status` exit non-zero, when the watch has not begun a pass in the last 3
minutes: run `ocnus update`, which wakes it. With herdr-core not running,
the line says to start it first, with `hc server start`, since an update
never starts it. A last pass that found `gh` signed out, or its token
refused, is a problem too, naming `gh auth login`; one that could not reach
GitHub for another reason is a note, since the watch asks again each minute.
The last line is the launchd agent: `written`, or a problem when it is
missing or not what `update` would write, which `ocnus update` fixes. It
is compared with the `PATH` the agent has, not the one `status` runs with.
On a machine with no `launchctl`, it is a note.

A phase profile is a Claude Code agent definition: the tools a session has.
When the harness is `claude`, `task new` starts the agent with
`ocnus-write-up`, for the write-up phase, and `task build` with
`ocnus-build`, for the build phase, so each agent has only the tools its
steps use, whatever your own sessions have. Each also gets Linear's MCP
server alone, from [agents/linear-mcp.json](agents/linear-mcp.json), not the
servers of your own sessions. Claude Code asks once to sign in to Linear as
`linear-server` on a machine where it is not signed in under that name.
Both start `claude` without `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN`,
even when your shell profile or the terminal you run them from exports them,
so the agent runs on the Claude subscription you signed in to with `/login`,
not on the API, unless you switch every agent to an Anthropic API key you
save for ocnus, with `ocnus billing api` (see below). See
[herdr/README.md](herdr/README.md#ocnuss-variables).

Each of the four profiles, the two phase profiles and the two dev profiles,
runs on the model and effort you pick for it, kept in
`~/.config/ocnus/settings.json`. `ocnus install` makes the file, with
every profile on Opus at `xhigh` effort, and neither `install` nor `update`
changes it once it is there:

```sh
ocnus profile ls                     # each profile's model and effort
ocnus profile set build effort high  # change one
ocnus profile set write-up model sonnet
```

| Profile | Kind | Runs |
|---|---|---|
| `write-up` | phase profile | the agent `task new` starts, for the write-up phase |
| `build` | phase profile | the agent `task build` starts, for the build phase |
| `reviewer`, `verifier` | dev profiles | the `ocnus-reviewer` and `ocnus-verifier` subagents, for work on ocnus itself |

A model is one of claude's aliases (`fable`, `opus`, `sonnet`, `haiku`) or a
full model name like `claude-opus-5-5`, and an effort is `low`, `medium`,
`high`, `xhigh` or `max`. `profile set` refuses anything else and leaves the
file as it was. `task new` and `task build` start `claude` with `--model=` and
`--effort=`, which beat the phase profile's own model and your own Claude Code
settings; only `CLAUDE_CODE_EFFORT_LEVEL` beats the effort. A profile or value
the file leaves out is Opus at `xhigh`. A file that is not valid settings
stops `task new` and `task build` before an agent starts, saying what in it is
wrong, and `ocnus status` says so too. The file is read with `jq`. In
Herdr, the settings button, a cog at the right end of the tab bar, shows and
changes the same values, and below them archiving, the tests setting, the
breakdown approval, billing and the chain, which follow here, each with a
click; see
[herdr/README.md](herdr/README.md#the-settings-button).

The same file says whether a merged card is archived in Linear, as
`"archive": true` or `false`. It is off until you turn it on: with no
`"archive"` in the file, or no file, and `install` and `update` never write
one.

```sh
ocnus linear archive         # say whether archiving is on (--json for programs)
ocnus linear archive on      # turn it on
ocnus linear archive off     # turn it off
```

`on` and `off` leave the profiles as they are, and anything else is refused,
with the file left as it was; an `"archive"` that is not `true` or `false`
makes the file not valid settings. With archiving on, recording a card's merge
archives the card, once its move has put it in Done, and every other card of
the space's teams that is done, canceled or a duplicate. On Linear's free
plan, which makes no new card once 250 are not archived, closed cards then stop
counting against that. Archiving is not deleting: an archived card still opens
by its ID, and can be restored from its team's archive. A sliced card is
archived with its slices, whether it is the merged card's family or another
one, once the card and every one of its slices are closed: each slice, and
then the card. Since archiving a card archives its sub-issues with it, a
family that is open anywhere stays as it is, and so does one that goes
deeper than a card and its slices.

The file also says how the runs of ocnus's own tests on this machine
(`npm test`, in a clone of ocnus or a worktree of one) use its
processors, as `"tests": "share"` or `"queue"`. They share until you choose
otherwise: with no `"tests"` in the file, or no file, and `install` and
`update` never write one.

```sh
ocnus tests          # say which is set (--json for programs)
ocnus tests queue    # have test runs go one at a time
ocnus tests share    # have them share the processors again
ocnus tests ls       # list the test runs going, and how each uses the processors (--json for programs)
```

Sharing, runs going at the same time run one case per processor between
them. With `queue`, a run that starts while another is going says that it
is waiting, and how many runs are ahead of it, and starts no case until none
that started before it is going, whether those ended or were stopped with
Ctrl-C or `kill -9`. Then it has every processor, though a case that a run
stopped with Ctrl-C still had going keeps its processor until it ends. Runs
that wait go in the order they started, and a run with `OCNUS_TEST_JOBS`
set waits its turn too. Each run reads the setting as it starts, so a run
already going or waiting keeps to the one it started with. `share` and
`queue` leave the profiles and `"archive"` as they are, and anything else is
refused, naming both, with the file left as it was; a `"tests"` that is not
`"share"` or `"queue"` makes the file not valid settings. A test run reads
the file with `jq` alone, and shares when it does not find `"queue"` there.

`ocnus tests ls` lists the runs going, in the order they started, under a
line that says which is set. Each line names its run's card, such as
`LAB-241`, when the run was started in a task's folder, and its folder's
name otherwise, then says whether it is sharing the processors, waiting its
turn, having its turn or running with `OCNUS_TEST_JOBS`, how long ago it
started, and how many processors it holds, such as `5/10`. A run that
started before a switch and still goes the way it started, sharing though the
runs now queue, or waiting though they now share, is marked `old mode`. With
no run going it says so in one line.

The file also says whether breakdown, the last step of the write-up phase,
asks you to approve each card, as `"approval": {"breakdown": true}` or
`false`. It is on until you turn it off: with no `"approval"` in the file, or
no file, and `install` and `update` never write one.

```sh
ocnus approval                   # say whether it is on (--json for programs)
ocnus approval --breakdown off   # have breakdown approve a card it has no doubt about
ocnus approval --breakdown on    # have it ask you again
```

With it on, breakdown asks you to approve the card and waits for your
answer. With it off, it approves a card it has no doubt about by itself and
starts its build phase, without asking; see [Tasks](#tasks). It reads the
setting when it gets to the approval, so a change reaches every card whose
breakdown has not got there yet. `--json` prints it as one line, such as
`{"file":"…/settings.json","approval":{"breakdown":true}}`. `--breakdown on`
and `--breakdown off` leave the rest of the file as it is, and anything else
is refused, saying what it takes, with the file left as it was. An
`"approval"` that is not an object, that names an approval other than
`breakdown`, or whose `breakdown` is not `true` or `false`, makes the file not
valid settings. When breakdown cannot read the setting, it asks you, and says
why.

The file also says which account every agent `task new` and `task build`
start runs on, as `"billing": "subscription"` or `"api"`: your Claude
subscription, or an Anthropic API key you save for ocnus. It is the
subscription until you choose otherwise: with no `"billing"` in the file, or
no file, and `install` and `update` never write one. Claude Code sessions you
start yourself keep their own login either way.

```sh
ocnus billing                  # say which is set, and whether a key is saved (--json for programs)
ocnus billing key              # save an Anthropic API key: it asks for it, or reads it from stdin
ocnus billing api              # run every agent on that key
ocnus billing subscription     # run them on the subscription again
```

`billing key` saves the key in ocnus's env file, as `linear key` saves
the Linear key: it is never an argument, the file is left readable by you
alone, and a linked env file, or one in a git repo, is left alone. Only a key
that starts `sk-ant-` is taken, and it is not checked with Anthropic. On
`api`, `claude` starts with an `apiKeyHelper` in `--settings=`, beside its
`statusLine`, a command it runs to ask ocnus for the key, so the key is in
no argument and in no agent's environment, and the agent starts without
asking whether to use it.
An `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` you export is still kept from
it, and is never taken for the saved key. On `api` with no key saved, `task
new` and `task build` stop before an agent starts, and say how to save one. A
change reaches the next agent started; one already running keeps the account
it started on. The profiles' model and effort hold either way, and the
`ocnus-reviewer` and `ocnus-verifier` subagents bill as the session
they run in. `--json` prints it as one line, such as
`{"file":"…/settings.json","billing":"subscription","key":true}`. `api` and
`subscription` leave the rest of the file as it is, and anything else is
refused, with the file left as it was; a `"billing"` that is not
`"subscription"` or `"api"` makes the file not valid settings. A Claude Code
whose own `/login` is a Console API key uses that key whatever is set here.

`ocnus status` shows billing below the Linear key: a `mode` line saying
which is set, and a `key` line saying whether a key is saved, never the key
itself. On `api` with no key saved, a `problem` line takes the `key` line's
place, saying to run `ocnus billing key`, and `status` exits non-zero.
In Herdr, the settings button shows which is set and switches it with a
click, through `billing subscription` and `billing api`; the key is saved in a
terminal, with `billing key`.

The file also says whether the chain is on, as `"chain": true` or `false`:
whether ocnus's watch starts each card once the cards that block it are
done, so that you do not come back to start it. It is on until you turn it
off: with no `"chain"` in the file, or no file, and `install` and `update`
never write one.

```sh
ocnus chain        # say whether it is on (--json for programs)
ocnus chain off    # have the watch start no card
ocnus chain on     # have it start them again
```

With it on, the watch starts a card that `task start` held once its blockers
are done: at the merge of the last one, or within about half an hour when
the last one was closed some other way; see [Tasks](#tasks). With it
off, the watch starts no card, and a held card waits in Todo until you start
it, with `task start` or with `ocnus task ready <space>`, which starts
every card of the space's teams that is ready. `--json` prints it as one
line, such as `{"file":"…/settings.json","chain":true}`. `on` and `off` leave
the rest of the file as it is, and anything else is refused, with the file
left as it was; a `"chain"` that is not `true` or `false` makes the file not
valid settings. In Herdr, the settings button shows it as Start blocked
cards, and switches it with a click.

On the subscription, the Usage section, above Memory and CPU in the `default`
layout's sidebar, shows how much of your Claude subscription's five-hour and
weekly usage limits is used, as a percentage and a bar each, and when each
resets.

```sh
ocnus usage          # say the same in words (--json for programs, which the section reads every 30 seconds)
```

The reading comes from the agents ocnus starts. On either account,
`claude` starts with a `statusLine` in `--settings=` that runs
`ocnus usage record` with the agent's space, card, phase and account. It
saves the limits Claude Code hands it to `~/.config/ocnus/usage.json`, adds
what the agent's session has used to `~/.config/ocnus/cost.db` for
`task log` (see [Tasks](#tasks)), and prints nothing, so the agents' status
line is blank. An agent on `api` has no limits to hand it, so the reading is
as fresh as the last turn of an agent on the subscription. Older than ten
minutes, it says how old it is, and a limit whose reset has passed since
shows no number. With no reading, or one that cannot be read, the section
shows one line saying so. Claude Code sessions you start yourself are not
read. See [herdr/README.md](herdr/README.md#the-usage-section).

With billing on `api`, `ocnus usage` also says what the agents ocnus
started on an Anthropic API key have spent: today, from midnight, with the
card that has spent the most today, and this week, from Monday at midnight,
with how many cards that is for and how many of them have merged, both in
this machine's time:

```
Spent on the API key today: $4.45, most of it on ABC-1 in my-space ($3.10)
Spent on the API key this week, from Monday 2026-11-30: $6.95, on 5 cards, 1 of them merged
```

It is the cost Claude Code reports for each agent's session, added up by the
day each part of it was recorded. Work an agent did on the subscription is
in none of it, and on the subscription `usage` gives no spend. `--json`
gives it as `spend`, which is `null` on the subscription.

## Spaces

A space groups the repos that belong together, with a `SPACE.md` saying
what each repo is for, and opens in Herdr as one space, the word Herdr uses
for it too. A repo is cloned once and can be in several spaces.

```sh
ocnus space new my-space
ocnus space add my-space ~/Dev/api
ocnus space add my-space ~/Dev/web
ocnus space open my-space
```

`space new` also takes the repos after the name, to do the first three
lines in one: `ocnus space new my-space ~/Dev/api ~/Dev/web`.

`space open` shows the space in the Herdr app, so the app has to be open:
with it closed, it says so and changes nothing. When the space's agents were
started with the app closed, it shows the space the app put them in, rather
than making a second one.

In Herdr, the `+` at the top of the Ocnus spaces panel does the same
without a terminal: choose a repo's folder, name the space in the New space
dialog, and it opens. The panel is the `ocnus-spaces` mod, on all three of
ocnus's layouts, `default`, `showcase` and `vibe`; Herdr's own list of
spaces is its `spaces` mod.

Your spaces live in `~/.config/ocnus/spaces`, outside this repo, so
they are never published and survive updates.
A machine set up before keeps `~/.config/ocnus/projects` and `PROJECT.md`:
while it has no `spaces` folder, ocnus finds its spaces where they are,
makes a new one there too and moves nothing. See
[herdr/README.md](herdr/README.md#spaces) for how a space is laid out.

`space new` also marks the space's folder as trusted in Claude Code's own
file, `~/.claude.json`, so an agent started there is not stopped by the "do
you trust this folder?" question. Only a space folder that ocnus made is
marked: never a repo, and not a space folder you linked in from somewhere
else. This needs `jq`; without it Claude Code asks once.

## Tasks

A task is one piece of work in a space, usually a Linear card. Two commands
make it, in this order: `task new`, then `task start`, which the write-up phase
runs as soon as you approve the card: approving a card starts it. A card you
want to hold, leave unapproved. A card that another card blocks waits by
itself: `task start` holds it until every card that blocks it is done, and
ocnus's watch starts it then.

To see which cards there are first, `task ls` lists the open cards of the
space's Linear teams, under their statuses:

```sh
ocnus linear key                  # once: save your Linear API key
ocnus space team my-space ABC     # once: the team whose cards are ABC-122
ocnus task ls my-space
```

With `--json`, for programs, the list also says which cards are held and
which cards each of them waits on: a card is held while it is in a
not-started status, such as Todo, and a card that blocks it, or its parent,
is not done, which is when `task start` holds it. Each card names its parent
there too, with its place among the parent's sub-issues and how many of them
are done.

It asks Linear itself, with no agent running. `ocnus status` checks the
saved key with Linear each time it runs: it says whose the key is when it
works, notes when no key is saved or when the key could not be checked, and
lists a key Linear rejects as a problem, which makes `status` exit non-zero.
For a key that works, it also checks whether the key can change cards, by
asking Linear to change a card that cannot exist, which changes nothing. A
key with Read permission alone lists cards, so `task ls` and the Cards panel
work with it, but `linear type`, `linear section`, `linear slices`,
`linear block` and `linear move` fail with it, and the card skills fall
back to the agent's own Linear tools.
`status` lists such a key as a problem too, and exits non-zero. `linear key`
checks the same before it saves a key: it saves one that cannot change cards,
then says so. Either way, the fix is a key with Write permission, saved with
`ocnus linear key`.
See [herdr/README.md](herdr/README.md#seeing-a-spaces-cards) for the details.

`task new` writes the card up. It opens a tab in the space, in Herdr, and
starts an agent there for the write-up phase, with the `ocnus-write-up`
phase profile on the `write-up` profile's model and effort. The agent runs
the phase's three skills on the card and then asks you to approve it, unless
the breakdown approval is off (see below):

```sh
ocnus task new my-space ABC-122
```

The Herdr app does not have to be open. The agent runs in a herdr-core
terminal either way: with the app open, the app opens its tab, as it always
has; with the app closed, `task new` starts the terminal in herdr-core itself
and says how to attach to it, and opening Herdr later shows it as a tab named
after the card, in a space named after the space. Closing or quitting the app
stops no agent, and opening it again shows them again. When herdr-core is not
running, `task new` starts it, without the variables of a Claude Code session
it was run from, so that a `claude` in its terminals still saves its
transcript. See [herdr/README.md](herdr/README.md#writing-the-card-up).

Before it asks you to approve, breakdown looks for the cards this one waits
on: every other card that the card, or one of its slices, needs merged
first, a slice of another card too, and any card already approved and in
Todo that needs this one first. The Breakdown and the summary you approve
from name them. Nothing is recorded before you approve. Once you do, the
agent records them in Linear with `ocnus linear block`, before `task start`
runs: each blocker on the card, or on the slice it blocks, and this card as
a blocker of each card in Todo that needs it, so that one is not started
first. `ocnus linear read <card>` shows the cards that block a card and
the cards it blocks, each with its status.

Recording your approval moves the card in Linear to its team's first
not-started status (Todo in Lab), and each of its sub-issues with it. When a
card cannot be moved, the approval is still recorded, and the agent tells you
which card, and why. `task log` shows that too, under the approval's row.
Then the agent starts the build phase with `task start`. The approval itself
closes nothing: the write-up session stays
open until `task start` has opened the build tab, which then puts it away
(see below).

With the breakdown approval off (`ocnus approval --breakdown off`, see
[Setting up a machine](#setting-up-a-machine)), the agent does not ask you to
approve a card it has no doubt about: the setting approves it. It writes the
Breakdown, makes the sub-issues when the card is sliced, records the
approval, which moves the card as yours does and says the setting gave it,
and runs `task start` itself, as for your approval. A card it
has a doubt about still waits for you, with the doubt in the summary: one
it thinks too big, one that looks like several cards, or a sub-issue that
looks too big to stay one piece. So do the questions define
and plan ask earlier in the write-up. The agent reads the setting when it
gets to the approval, so turning it off or on reaches a card already being
written up.

As it goes, the agent records how each step ended. `task log` lists that for
a card, oldest first, with how long each step took and how long a question
waited for your answer. It also shows what still needs you from `task start`
and from your approval, such as a repo Claude Code will ask about trusting or
a card that was not moved in Linear, as `flags:` under that row, so it is
there once the tab that printed it has gone:

```sh
ocnus task log my-space ABC-122
```

A card the setting approved, with the breakdown approval off, has no
question or answer for the approval, since no one was asked. Its breakdown
row has a line under it that says the setting approved it:

```
2026-11-30T10:41:53Z  breakdown  done, then start       2m 10s
    summary: Approved by the setting, with the breakdown approval off, to start now. One piece.
    approved: by the setting (ocnus approval --breakdown off), not the human
```

Under each row, `task log` also says what the card's agents used in the
step that row ended. At the end it says what the step the card is in has
used so far, and what the card has used in all:

```
2026-11-30T10:30:11Z  plan       done, then breakdown   12m 04s
    tokens: 410k in (93% from cache), 21k out, ≈$1.42 at API prices
...
2026-11-30T11:52:40Z  build      done, then review      38m 15s
    tokens: 2.1M in (95% from cache), 64k out, ≈$4.80 at API prices
    so far in review: 320k in (97% from cache), 9k out, ≈$0.41 at API prices
    in all: 3.2M in (94% from cache), 120k out, ≈$7.95 at API prices
```

- **What is counted.** Each model turn of the Claude Code sessions the card's
  agents ran in, the turns of the subagents they started included, each
  counted once. A step's figures are those of the turns after the row
  before it, up to its own row. The write-up agent's last words, after
  `task start` has recorded its row, count on that row, and the build
  phase's agent's words after its merge is recorded count on the merge's
  row.
- **The tokens.** `in` is all that went into the model: new input, and
  what was read from the prompt cache and written to it. The share in
  brackets is the cache share: how much of what went in was read from the
  cache. `out` is what the model wrote. `--json` gives each of the four,
  input, output, cache read and cache write, and their total.
- **The cost.** It is the cost Claude Code reports for each agent's session,
  which it works out at API prices. On the Claude subscription that is not
  money paid, and it says so: `≈$1.42 at API prices`. On an Anthropic API
  key, with billing on `api`, it is money spent: `$1.42 spent on the API
  key`. A step or a card with some of each says both:
  `≈$1.42 at API prices, $0.40 of it spent on the API key`. Which it is goes
  by the account the agent ran on, whatever `ocnus billing` says when you
  read it.
- **Not recorded.** The figures come from the agents' status line, so a step
  whose agent ran before this version, or whose figures could not be
  recorded, such as with no `sqlite3`, says `not recorded`, never 0. A card
  with none says `tokens: not recorded for this card` once. A total that
  leaves a step out says `not the whole card` and how many steps are not
  recorded. A step that used nothing, such as a `start` row after which the
  write-up agent said nothing more, says 0.
- **When they move.** Each time an agent's status line updates, which Claude
  Code does as the agent works, so the step under way shows what it has used
  so far. They are kept in `~/.config/ocnus/cost.db`, which `task log`
  only reads, so they stay once the card has merged, its task is finished
  and Claude Code no longer keeps the session's transcript.
- **What is not in it.** Claude Code sessions you start yourself, and, for a
  card that was sliced, its slices' figures: each slice has its own.

Leave the card out to see every card in the space that has hand-offs,
newest first, with where each stands, such as waiting on you, or merged,
and what it has used in all, or `tokens not recorded`. `--json` gives every
card's total in one call:

```sh
ocnus task log my-space
```

It also asks Herdr what each card's agent is doing, and says so when the
agent needs you or is not getting on with its step: waiting in its tab on a
permission prompt, a question or a sign-in, hit an error, stopped without
handing off, or not running. That shows in place of where the card stands,
and as the last line of the card's own log. It is read from herdr-core each
time and never stored, so it shows with the Herdr app closed too. See
[herdr/README.md](herdr/README.md#hand-offs).

A card that ocnus's watch asked you about, because a canceled card holds it
(see the chain, below), has no agent: its question shows in place of where it
stands, as `waiting on the human:` and the question, in the list, in the
card's own log and in the Steps and Cards panels, until the card starts or
you answer it.

While a card's pull requests wait on you to merge them, `task log` also
says when what should happen for them cannot. When one is closed without merging, or in conflict with
its default branch, and the card has no agent running to wake, since its
tab is closed or its shell is back in the foreground, it names the pull
request and says so: `acme/api#7 in conflict, no agent running`. When
nothing can watch them, because herdr-core is not running, Herdr's `hc` is
not installed, ocnus's watch is not running, or `gh` cannot ask
GitHub, such as when it is signed out, it says
`nothing watching its pull requests:` and why. That shows in the list, in
the card's own log and in the Steps and Cards panels, which draw what
`task log` says. While ocnus's watch (below) is watching and no pull
request is closed or in conflict, the card shows as waiting on you, as
before.

On the `default` layout, the Step counts section, right above Usage in the
sidebar, shows where every card of the space that is showing stands, at a
glance: the seven steps, from `define` to `pr`, each with a dot for every
card that stands on it, and how many there are. A dot is amber when its card
needs you, waiting on you or with its agent blocked on a prompt in its tab;
blue while its agent is working; green, at `pr`, once the card is ready to
merge, with its pull requests all open, none in conflict and every check on
them passed; and red when `task log` says its agent is stuck or has stopped,
or that a pull request of the card's is closed, in conflict or unwatched.
`start` has no dots: it says how many approved cards are held, their work
not yet started. The section draws what `task log <space> --json` counts,
and updates on its own. See
[herdr/README.md](herdr/README.md#the-step-counts-section).

`task asks` lists every question that waits on you in a space, oldest first,
so that you, or a board, can see what each agent is asking without opening
its tab:

```sh
ocnus task asks my-space
```

```
Questions waiting on you in 'my-space', oldest first
ABC-122  approval  41  asked 2026-12-04T10:41:53Z, 12m 05s ago
    Approve ABC-122 as specified, planned and broken down, and start its build phase?
    options: approve | change breakdown | change plan | change specification
ABC-98  permission  p3f9a12c4  asked 2026-12-04T10:52:10Z, 1m 48s ago
    Allow Bash to run: npm test -- orders
    options: allow | refuse | allow from now on
ABC-77  merge  38  asked 2026-12-04T10:53:40Z, 18s ago, agent not running
    Merge https://github.com/acme/api/pull/7. ocnus's watch sees the merge on GitHub and records it; tell me here if you want a change instead.
    pull requests: https://github.com/acme/api/pull/7
    options: merge | a change you want made | stop here
```

Each line names the card, the question's kind, its id, and when it was
asked. Under it come the question's text, any summary the agent recorded,
and its options. With none waiting it says so. A question has one of four
kinds:

| Kind | What is asking | Its options |
|---|---|---|
| `approval` | sdlc-breakdown, for your approval of the card | the skill's own: `approve`, or the section to change |
| `merge` | sdlc-pr, waiting for you to merge the card's pull requests. It comes with the links of those still open, as ocnus's watch last saw them, or as the question names them before its first pass | `merge`, a change you want made, or to stop |
| `choice` | any other question an agent handed off as `needs-human`, such as which way to settle a conflict, or the one ocnus's watch asks about a card a canceled card holds (see the chain, below) | the agent's own list, or the watch's |
| `permission` | Claude Code, before it runs a tool. The text names the tool and what it would do: the command, the file or the address | `allow`, `refuse` and, where the prompt offers it, `allow from now on` |

The first three are a card's latest hand-off, while that is `needs-human`,
and the id is its number in the store. A permission prompt's id starts with
`p`. `--json` prints the same as one line, for a program:
`{"space": …, "questions": […]}`, the list empty when none waits. Each
question has its `id`, `card`, `kind`, `text`, `options` (a list), `at` (when
it was asked, in UTC), `seconds` (how long ago), `summary` (or `null`),
`words` (whether it can be answered in your own words) and `running`
(whether its agent is running, to take an answer; always `true` for the
watch's question, which needs none). A merge also has `pulls`,
the links of its open pull requests, and a permission prompt `tool`, the
tool's name.

`task answer` answers one of them, named by its card and its id, with no one
typing in the agent's tab:

```sh
ocnus task answer my-space ABC-122 41 approve
ocnus task answer my-space ABC-122 41 change plan: keep the old exporter
ocnus task answer my-space ABC-98 p3f9a12c4 allow
ocnus task answer my-space ABC-77 38 merge
```

- **An approval, a choice or a merge** takes one of its options, or your own
  words in place of one. Either goes to the card's agent as if you had typed
  it in its tab, and the agent goes on as it does when you answer there: it
  records your answer and carries on. Words after the first are joined, so
  they need no quotes.
- **A permission prompt** takes only one of its options. `allow` and `refuse`
  close the prompt as the same choice in the tab does, and a refusal does not
  interrupt the agent. `allow from now on` allows it with the rules the
  prompt itself suggested, and is an option only of a prompt that suggested
  some. Nothing is typed into the tab for it.
- **A merge answered with `merge`** is not sent to the agent. It merges each
  of the card's open pull requests on GitHub, by the method GitHub's own
  merge button would use for you in that repo (a merge commit, a squash or a
  rebase), and only at the commit GitHub was asked about. ocnus's watch
  then records the merge and finishes the task, as it does when you merge on
  GitHub. When GitHub would not merge one of them as it stands, such as one
  in conflict, with a required check not passed, behind its base branch or a
  draft, none is merged: the command names that pull request and why, and
  exits non-zero. Nothing is forced, and no auto-merge is turned on. It needs
  `gh`, signed in. In a repo whose method is a squash or a rebase, the watch
  records the merge and leaves the task for you to finish, as when you merge
  that way on GitHub (see `task finish`, below).
- **The watch's question** about a card it could not start has no agent to
  take an answer: the card has no task yet. Your answer, one of its options
  or your own words, is recorded as the card's `start` `answered`, which
  ends its wait in `task log`, and nothing is sent. What it says, such as
  removing a relation in Linear and starting the card, is yours to do.

An answer is for one question, the one the list showed. When that question
no longer waits, because it was answered in the tab or by an earlier answer,
or the agent has asked another since, nothing is sent or merged, and the
command says why and exits non-zero. The same goes for a question whose
agent is not running, with its tab closed or its own shell in the
foreground, which the list marks with `agent not running`: an answer goes
to a running agent, so start it again in its tab first. A merge answered
with `merge` needs no agent, and nor does the watch's question. An agent
still ending its turn is waited for, for half a minute. The command exits
zero only once the agent has taken the answer, which is once Herdr shows it
working again, once the hook of a permission prompt has taken the option,
once the pull requests have merged, or, for the watch's question, once the
answer is recorded.

Only you answer. Run from inside the session of an agent ocnus started,
`task answer` sends nothing and merges nothing, and says so; `task asks`
lists there as anywhere.

A permission prompt is seen through a Claude Code hook, which `task new` and
`task build` give every `claude` they start: `ocnus task hold <space>
<card>`. Claude Code runs it beside the prompt. It writes the question to
`~/.config/ocnus/asks/<space>/<card>/<id>.json`, the tool and what it
would do and nothing else of the session, and waits. `task answer` leaves
the option beside that file, and the hook prints the decision that closes
the prompt. Once the prompt is answered in the tab, the hook sees that its
terminal is no longer blocked and ends without deciding, and its file goes.
So the list shows a prompt only while its hook waits and Herdr says its
terminal is blocked. What it cannot see:

- A prompt only the person in the tab can answer: a question the agent asks
  mid-step with its own options (`AskUserQuestion`), and a plan to approve
  (`ExitPlanMode`). The hook leaves both alone.
- Any other prompt of Claude Code's, such as a sign-in, and the prompts of a
  harness other than `claude`. `task log` still says the agent is waiting in
  its tab.
- The prompts of an agent that was started before this hook was there, or
  not by `task new` or `task build`, until it is started again by one.
- A prompt on a machine without `jq` or Herdr's `hc`, or of an agent whose
  terminal is not one of herdr-core's.

When an agent has two prompts at once, both are listed, and each is answered
by its own id. One of them answered in the tab stays in the list until the
other is answered too, since the terminal stays blocked until then, and an
answer to it does nothing.

To catch up on a card's agent without going to its tab, ask for its brief:
the one the `brief` skill gives in the tab, with the original task, what has
happened so far and what the agent is doing now, in no more than five lines.

```sh
ocnus task brief my-space ABC-122
```

It leaves the agent alone. `task new` and `task build` give `claude` the ID
of the session they start it in, and record it as the card's, so `claude`
makes the brief in a copy of the card's newest session: its build agent's
once `task build` has started one, the one started last, or else its
write-up agent's. The copy has no tools and is never saved, and nothing is
sent to the agent's tab, so an agent in the middle of a turn keeps working,
and a question it is waiting on, in a hand-off or on a permission prompt,
stays unanswered. The brief says what the agent was doing or asking when the
copy was made. It is given whatever the agent is doing, with its tab open or
closed, and once the card has merged and its task is finished, for as long
as Claude Code keeps the session's transcript.

A new brief is a model call, so it runs on `haiku` at low effort, since it
reads the agent's whole conversation (`OCNUS_BRIEF_MODEL` picks another
model), and it is paid for as the agents are: on your Claude subscription, or
on the saved Anthropic key when `ocnus billing` is on `api`, where it stops
before the call with no key saved. So ocnus keeps the last brief of each
card. Asked again before another hand-off is recorded for the card, or
another agent is started on it, it gives the kept one, saying when it was
made, and makes no model call. `--refresh` makes a new one. `--json` gives
the brief as one line for programs, with when it was made and whether it is
the kept one.

A card gets no brief when no session of its agent is recorded, as when no
agent was started on it, or only before ocnus recorded sessions, when its
agent runs in another harness, and when Claude Code no longer keeps the
session's transcript. The command then says why and exits non-zero, as it
does when Claude Code could not make the brief. See
[herdr/README.md](herdr/README.md#hand-offs).

`task start` starts the work, once you have approved the card. It takes the
card too, makes a branch and a git worktree of it in every repo of the
space, opens a tab for it, and starts the agent there that runs the build
phase. The write-up phase runs it as soon as you approve the card:

```sh
ocnus task start my-space ABC-122
```

As with `task new`, the Herdr app does not have to be open. With the app
open, the app opens the task's tab, as it always has; with it closed, `task
start` starts the tab's terminal in herdr-core itself, in the folder the tab
would start in, and says how to attach to it, and opening Herdr later shows it
as a tab named after the task. When herdr-core is not running,
`task start` starts it; when Herdr is not installed, or herdr-core does not
start, it stops before it makes anything. See
[herdr/README.md](herdr/README.md#starting-the-work).

`task start` holds a card while a card that blocks it, or the card it was
sliced from, is not done yet in Linear. It makes no branch, worktree or tab,
leaves the card in Todo, names each card that holds it, with its status, and
exits non-zero. ocnus's watch starts the card once those cards are done,
unless the chain is off, as the watch's paragraphs below say. When Linear is not
asked, as when the card's type and title are given with no key saved, it
starts the card with a note that its blockers were not checked.

Once the build tab is open, `task start` puts the card's write-up session
away, so finished write-up sessions do not pile up. For a sub-issue it is the
session of the card it was sliced from, whose tab it was written up in. It
starts `task close` for that card in herdr-core, detached, with no tab:

```sh
ocnus task close my-space ABC-122
```

`task close` waits for the write-up agent's turn to end, which is the turn in
which it ran `task start`. Then it ends the agent's Claude session with `/exit`, waits
for the tab's shell to come back, and closes the tab, or with the Herdr app
closed ends its terminal in herdr-core, so opening the app later shows no tab
for it. The clean exit is what archives the session in the Claude app's list
of sessions, with Remote Control on. Its transcript stays, so
`claude --resume` still opens it. A live agent is never killed: when it has
not exited 30 seconds after `/exit`, or the tab runs a program that reports
no status, the tab is left open. When `task start` holds the card, it puts
the write-up session away too, since all there is to know of a held card is
in Linear, its status and its blockers, and the watch opens a new build tab
once it starts the card. When `task start` stops,
before it has made the task or without opening its tab, the write-up session
stays open. Only the card's own write-up tab is closed: the build tab, other
cards' write-up tabs and the terminal `task start` ran in stay open, and a
card with no write-up tab open starts as before. When Linear cannot be
asked, as with no key saved, `task start` cannot know a sub-issue's parent,
so the parent's write-up session stays open then. See
[herdr/README.md](herdr/README.md#putting-the-write-up-away).

Name targets after the card to take only what the task needs: a repo, or
groups inside a repo (`app:athlete`, or `app:athlete,coach` for several).

```sh
ocnus task start my-space ABC-122 app:athlete billing
```

It asks Linear for the card and names the branch from it:
`<type>/<card-id>-<short-name>`, following
[Conventional Branch](https://conventionalbranch.org). The type is the one
the write-up phase set on the card, and the short name is the first four
words of its title, leaving out a, an and the. "Insert the task here" gives
`feat/abc-122-insert-task-here`. Everything after the type names the task:

```
~/.config/ocnus/spaces/my-space/
  tasks/
    abc-122-insert-task-here/   one folder per task
      api/                      a worktree of api on feat/abc-122-insert-task-here
      web/                      a worktree of web on the same branch
```

It asks Linear with your Linear key, as `task ls` does. When Linear can't be
asked, give the card's type and title after it instead. The write-up phase
adds them to the command it runs or gives you when no key is saved or Linear
rejected the key:

```sh
ocnus task start my-space ABC-122 --type feat --title 'Insert the task here'
```

That names the same branch, `feat/abc-122-insert-task-here`. The type and
title given are used only when no key is saved, or Linear can't be asked: it
rejects the key, it is out of reach, or `curl` or `jq` is missing. A note
says why. With a key Linear accepts, Linear's type and title name the branch
whatever is given, and a note names each given one that differs. Give both or
neither, anywhere after the card, before or among the targets. The title goes
between single quotes, with each `'` in it written as `'\''`, so that the
shell takes it as it is.

It stops before anything is made when Linear doesn't have the card, or the
card has no type yet. With no type and title given, it also stops when no key
is saved or Linear can't be asked; with no key, it says that the card can be
started with `--type` and `--title`. A given type that is not a branch type,
or only one of the two, stops it as well.

Setup is off for now, while the local environment each task gets is worked
out. With `OCNUS_SETUP=1`, a repo that has a `justfile` with a `setup`
recipe gets `just setup` run in the task's tab, so the checkout is ready to
work in. See [what a repo provides](herdr/README.md#what-a-repo-provides).

Then the task's tab runs this as its command, after `just setup` when setup
runs, so the agent starts once the checkout is ready, and nothing is typed
into a shell, by you or by ocnus:

```sh
ocnus task build my-space ABC-122
```

`task build` starts the agent for the build phase in the harness, `claude`
unless `OCNUS_HARNESS` names another, with the `ocnus-build` phase
profile on the `build` profile's model and effort, and a first message that
has it build the card with the `sdlc-build` skill, check that work with the
`sdlc-review` skill, and then put it up as a pull request with the `sdlc-pr`
skill. If the agent stops, run the same command again in the tab. It runs only
in the card's own task folder. With `--continue <message>` after the card, it
continues the card's build session instead, with that message, on the same
profile, model and effort, which a bare `claude --continue` would not give
it. That is the session of the build agent `task build` started last, by the
ID it gave `claude`, or `claude`'s last session in the task when none is
recorded, as for an agent started before ocnus recorded sessions. ocnus's
watch runs it to wake an agent that has exited (see below). Another harness
refuses `--continue`. When a phase profile is not linked, `task new`
and `task build` stop before they start anything, and say to run
`ocnus update`. Both start the agent on the account `ocnus billing`
sets, the subscription unless it is `api`; on `api` with no Anthropic key
saved they stop before they start anything, and say to run
`ocnus billing key`. Another harness, named by `OCNUS_HARNESS`, starts as it
always has, with no profile, model or effort. When the task has one repo and
Claude Code has not trusted that repo yet, `task start` says so: Claude Code
asks once in the tab, and not again for that repo. `task log` shows when the
work was started and, under it, each note `task start` printed that still
needs you, such as that one or a card it could not move in Linear, whoever
ran it.

See [herdr/README.md](herdr/README.md#tasks) for the details.

The build step reads the card's Plan, makes the change in the task's
worktrees, runs the tests and commits on the task's branch. Since setup is
off, it first installs into each worktree what the tests need, the way that
repo's own docs say. It installs only: it starts no app, server or database,
and asks you when the tests need one running. It runs the whole test suite
once its change is done, not before, and a test that fails then and that the
change does not explain, it runs on the commit the task started from, to tell
one it broke from one that was broken already. It pushes nothing and opens no
pull request: that comes after the review step. Like each step of the write-up
phase, it records how it ended, and `task log` shows it: `done` only when the
tests pass, `needs-human` with a question, or `failed` with the reason. A card
with no Plan is not built.

Then the review step runs the tests itself, unless its own session has just
seen them pass on exactly what it reviews, checks each Done when item against
the test the Plan names for it, and writes what it found on the card as a
Review. It changes no code, pushes nothing and opens no pull request. When
every item is met, it hands off `done` with `pr` next, and the pull request
comes next. When an item is not met or a test fails, it hands off with `build`
next, and `sdlc-build` builds only what the Review names. After one send-back,
it asks you whether to build again or stop.

Then the pr step. `sdlc-pr` reads the Review on the card and opens nothing
unless every item in it is met or left to you. Before it pushes anything, it
checks that `gh` is signed in and that each repo the work changed has an
`origin` GitHub knows; when one is not, it hands off `failed` with the reason
and what to run, and pushes nothing. Then, in each repo whose branch has
commits ahead of its default branch, and no other, it pushes the task's
branch, never forced, and opens a pull request into the default branch, by the
repo's own rules and pull request template. Each one links the card and says,
for each Done when item, how the review step showed it and what is left to
you. Once every one is open, it moves the card in Linear to In Review, the
team's last started status, with `ocnus linear move <card> review`; in a
team with one started status the card stays in it. When the card cannot be
moved, it says so, and why, and goes on.

Then it asks you to merge them, as `needs-human` with their links, and
waits, running no watch of its own. Merge each one on GitHub yourself, or
have `ocnus task answer <space> <card> <question> merge` merge them (see
above); you don't have to tell the agent. ocnus's watch on the merges (see below)
asks GitHub every minute, however long the pull requests have been open,
whatever the agent is doing, so a merge is seen within a minute or so. Once
every one has merged, it records the merge, as your answer, so `task log`
shows how long the pull requests waited on you, then `done` with `merged`
next, which ends the card, and finishes the task: `task log` shows the card
as merged, and recording it moves the card to Done in Linear,
as your approval moved it to Todo, `task start` moved it to In Progress and
opening the pull requests moved it to In Review. A sliced card follows its
slices: the first slice's `task start` moves it to In Progress, and a slice's
merge moves it to Done once every one of its sub-issues is closed (done,
canceled or a duplicate). While any is still open it stays where it is, and the note
says so, such as `ABC-100 stays in In Progress: 2 of its 3 slices are still
open (ABC-123, ABC-124)`. It is checked only when a slice's merge is
recorded, so one whose last open slice is canceled or closed by hand stays
for you to move. Each move picks the team's own status of that kind, goes
only forward, never touches a card that is done or canceled, and needs your
Linear key to have Write permission. A move that cannot be made is a note
saying why, and the step goes on. With archiving on
(`ocnus linear archive on`, see above), recording the merge then archives
the card in Linear, and every other done, canceled or duplicate card of the
space's teams. A slice or a sliced card is archived with its family once all
of it is closed, so the merge that closes a parent archives it with all its
slices, and a family with a card still open stays as it is. A card that is
not archived never stops the merge either: the note names it and says why,
such as no key saved, a key that cannot write, Linear out of reach, a card
that is not closed, or a parent with slices still open. The first call
Linear refuses or cannot answer ends the archiving, and the next merge goes
on with it. Telling the agent
in the tab that they have merged has it record your answer and ask again,
saying that ocnus's watch records the merge within a minute; it checks
nothing itself, records no merge and runs no `task finish`. When one is
closed without merging, ocnus's watch wakes the agent, which asks you
whether to stop. No agent merges a pull request.

When the default branch moves on and a pull request comes to conflict with it,
ocnus's watch wakes the agent, which brings it up to date without asking
you. It merges the default
branch into the task's branch, never by a rebase, fixes what the repo's tests
then find and commits the merge, and the review step checks each Done when
item again and revises the card's Review. Then it pushes, never forced, adds a
line under **Brought up to date:** to the pull request's description, saying
which files conflicted and what the fix changed, and waits for you again. A
pull request with no conflict gets no push. It asks you, as `needs-human`
naming the pull request and the files in conflict, only when it cannot get the
tests to pass or when the fix would change what a Done when item says, and
pushes nothing until you answer.

ocnus's watch on the merges is the only watch on the pull requests: one
for every card that waits on its merge, in a herdr-core terminal called
`ocnus-merges`. No agent runs one of its own, so it goes on when the
agent exits or its tab closes, and whatever the agent is doing:

```sh
ocnus task merges [--once | --wake]
```

Recording the agent's question with the pull requests' links wakes it, and
so do `task new`, `task start`, `task build` and `ocnus update`, which
wakes it for the cards that were waiting before it was there. So does the
launchd agent that `install` and `update` write (see
[Setting up a machine](#setting-up-a-machine)), which runs
`ocnus task merges --wake` every minute: after a restart, the watch is
back within a minute of herdr-core starting, whether the Herdr app, the
phone or an `ocnus` command started it, and a watch that died comes back
the same way. `--wake` only wakes it, and says nothing. It starts only
while a card waits on its merge, or once its half-hourly look for ready
cards is due, as below, and herdr-core is running;
it never starts herdr-core, and never runs twice. Every minute, it asks GitHub about the
pull requests of every card whose latest hand-off is the pr step's question,
in any space and however long ago, in one call, with `gh api graphql`,
however many cards wait and in however many spaces and repos; past 100
worktrees, it asks in calls of 100. It names each worktree's repo by its
`origin`, `https://github.com/<owner>/<name>` or
`git@github.com:<owner>/<name>`, and its branch. Only the branch's newest
pull request counts, and an open one that GitHub says conflicts with its
default branch is in conflict; while GitHub is still working that out, it
is open. A
repo that GitHub answers with an error, or a worktree whose origin is not on
GitHub, leaves only its own card as it is, and `task log` says why; the
other cards are answered all the same. With `gh` signed out, or its token
refused, no card's pull requests can be seen, and the watch says to run
`gh auth login`. Once every pull request of a card has merged, it records
the merge: your answer, so `task log` shows how long the pull requests
waited on you, then `done` with `merged` next, which moves the card to Done
in Linear. It does so when the task's tab is closed, when the agent has
exited and left its shell, and when the agent is idle in the tab, its turn
over, without a turn from it. So the merge is recorded within a few minutes,
with the Herdr app open or closed, while herdr-core is running. It leaves the
card for a later pass while the agent is busy, and records nothing while a
pull request is open, closed without merging or in conflict; it pushes
nothing. Once it has recorded the merge, it finishes the task, which no
agent does: an agent idle in the task's tab is ended first,
as `task close` ends one, with `/exit` and up to 30 seconds for its shell to
come back, never killed, then `task finish` (below) removes the task and
closes its tab, with the Herdr app open or closed. When `task finish` refuses,
as for work it would lose, or the agent does not exit, the task is left as it
is, and `task log` shows why, as `task not finished: …` in the merge's flags;
run `task finish` yourself once you have dealt with it. Then it starts the
cards the merged card was blocking that are ready, as the chain's paragraphs
below say. It ends once no card waits, and `--once` checks once. Once a card's merge is recorded,
`task handoff` refuses any other block for it, saying the merge is recorded
already, so it is recorded once. Then the agent records nothing more and
runs no `task finish`.

When a pull request is closed without merging, or comes into conflict with
its default branch, such as when you merge other pull requests overnight,
the watch wakes the card's agent, within a few minutes. An agent idle in
the task's tab is told what was seen, in a message that starts with
`ocnus-merges:`, and to bring it up to date, or to ask you whether to
stop. One that has exited, leaving the tab's shell in the foreground, is
started again there with
`ocnus task build <space> <card> --continue '<message>'`. The agent
then brings the pull request up to date, or asks you about the closed one;
the watch itself records and pushes nothing for it. It wakes the agent once
for each closed or conflicting pull request, and not again while it stays
so: a pull request seen again in another state, such as brought up to date,
can wake it again later. It never wakes it for one the agent saw itself and
is asking you about. A busy agent, or a closed tab, is woken at a later
pass, once it is idle or has exited.
What it woke each card's agent for is kept in
`~/.config/ocnus/merges/<space>/<card>.woke` while the card waits.
For `task log`, each pass also leaves when it began, in
`~/.config/ocnus/merges/.alive`, and what it saw of each card's pull
requests, in `~/.config/ocnus/merges/<space>/<card>`. For `task asks`,
it keeps each pull request it saw, with its state, in
`~/.config/ocnus/merges/<space>/<card>.pulls`. For
`ocnus status`, a pass whose call to GitHub failed leaves when, whether
`gh` needs signing in, and `gh`'s words, in
`~/.config/ocnus/merges/.gh`, which the next pass whose call works, or
that asks GitHub nothing, removes. All of them go once no card waits. When
the watch last looked for ready cards stays, in
`~/.config/ocnus/merges/.ready`.

**The chain.** A card that `task start` held starts by itself once the cards
that block it are done: the watch starts it, with `task start`, as you would.
Once the watch has recorded a card's merge and finished its task, it asks
Linear once for the cards that card was blocking, and, when the merge closed
the card it was sliced from, for the cards that card was blocking too. It
starts each one that is ready:

- it is in a not-started status, which is where your approval puts it: Todo
  in Lab, so a card still in Backlog is never started;
- its team is in a space's teams (`ocnus space team`);
- its description has a Specification and a Plan;
- every card that blocks it, or the card it was sliced from, is done. A
  blocker that was canceled is not done, so it still holds the card.

A ready card that was sliced starts through its first sub-issue that is not
started, done or canceled, as breakdown picks one. Each card starts in the
merged card's own space when its teams hold the card's team, or else in the
one space that lists the team, and from its repos' default branches as they
are after the merge, since `task start` fetches first. A card under another
parent card starts the same way: only its blockers count. There is no limit on
how many cards start at once.

The watch never starts a card that is not ready. It names each one it leaves,
with why, and each one it starts, in the merge's flags, so `task log` shows
them under the merge:

```
2026-03-02T10:14:09Z  pr         done, then merged      0s
    summary: Merged on GitHub: https://github.com/acme/api/pull/7. Recorded by ocnus's watch.
    flags: ABC-123 was started; ABC-124 was not started: ABC-121, in In Review, still blocks it (a comment on it in Linear says so); ABC-125 was not started: it has no Plan
```

A card it leaves because it cannot be sure of it is named too: one whose
team more than one other space lists, one with more relations or sub-issues
in Linear than it reads, one that has a task on this machine already, and one
`task start` stopped on, with what `task start` said. When Linear cannot be
asked, the flags say that the cards were not looked for. With no Linear key
saved, it looks for none and says nothing.

At a merge, it also tells you, on the card in Linear, about each card the
merge freed in part that another card still holds:

- **A card that a card not done yet still blocks**, itself or the card it
  was sliced from, gets a comment that names each of them, and says the
  watch starts it once they are done. Nothing is needed from you.
- **A card that a canceled card blocks** can never start by itself, since a
  canceled card is never done. The comment names the canceled card, and asks
  you what should happen: remove the relation in Linear, then start the card
  with `ocnus task start`, through its first open slice when it was
  sliced, or cancel it. Nothing removes a relation for you. The watch also
  records the question as the card's hand-off, `start` `needs-human`, so
  that `task log`, `task asks` and the Steps and Cards panels show the card
  waiting on you, with the question. It waits until the card starts, which
  records its start, or until you answer it with `task answer`. A later
  merge that frees it in part again comments again, and does not record the
  question twice.

The merge's flags say which, as for ABC-124 above, and say so when Linear
did not make a comment, with why. The merge stays recorded either way. The
catch-up below comments on nothing and records nothing, so that a card that
waits is not told the same every half hour.

A start can be missed at the merge: `task start` stopped, Linear could not be
asked, the chain was off, or the last blocker was closed some other way, such
as by hand in Linear, with no merge for the watch to see. The catch-up starts
those:

```sh
ocnus task ready my-space
```

It asks Linear for the cards of the space's teams that wait in a not-started
status, 20 to a question, with their blockers, and starts each one that is
ready, by the same rules, in that space. It says what became of each card that
waits, a line each, and exits non-zero when a card that was ready could not
be started. The watch runs it too, for every space that has a team, once its
last look is half an hour old, with a card waiting on its merge or not: so a
ready card starts within about half an hour whatever freed it, at the cost
of one question to Linear for each space each half hour, while no more than
20 of its cards wait. The watch names no
space of its own, so it leaves a card whose team more than one space lists:
start that one yourself. What its look found is in its terminal,
`hc attach ocnus-merges`, and is recorded nowhere, since a card that
starts records its own start.

`ocnus chain off` turns the chain off: the watch then starts no card, at
a merge or at its half-hourly look. `task ready` still starts the ready cards
when you run it. See [Setting up a machine](#setting-up-a-machine) for the
setting.

To have something changed instead of merging, say what in the tab, or with
`task answer` in your own words. The agent
makes the change on the task's branch, with its test, runs the whole test
suite, then commits and pushes it, never forced, so the pull request shows
it, and adds it to the pull request's description. Then it asks you again,
and `task log` shows another `pr` `needs-human` after your answer. A change
that would alter what you approved on the card, such as a Done when item or a
new dependency, it asks you about before it makes it. It takes changes only
from what you say in the tab, not from GitHub review comments or CI.

Once the merge is recorded, ocnus's watch ends the task with
`task finish`, so you remove nothing by hand:

```sh
ocnus task finish my-space ABC-122
```

It removes the task's worktrees, deletes its branch in each repo, deletes its
folder and, last, closes its tab, the one the agent ran in. With the Herdr
app closed, it ends the tab's terminals in herdr-core instead. It checks every
repo first, and removes nothing when that would lose work:
changes that are not committed, commits that never reached the default
branch (pushed or not), or git-ignored files that the repo's `made-by-setup`
recipe does not say its setup makes again. It names each one, and the watch
leaves the task as it is, with all it named under the merge in `task log`.
A pull request closed without merging leaves the task too. Run the command
yourself for a task ocnus's watch left, once you have kept what it
named. See
[herdr/README.md](herdr/README.md#finishing-a-task).

Each skill also runs on its own in any Claude Code session, as
`/sdlc-build ABC-122`, `/sdlc-review ABC-122` or `/sdlc-pr ABC-122`.

To work on ocnus itself, clone the repo and run `cli/ocnus install`
from the clone instead. A clone also writes the dev profiles, the
`ocnus-reviewer` and `ocnus-verifier` subagents, from
[.claude/profiles/](.claude/profiles/)
into `~/.claude/agents`, with the model and effort the settings file names for
the reviewer and the verifier, so a session can start them by name to review
a change or check what the reviewer found; see
[CLAUDE.md](CLAUDE.md#reviewing-a-change). It writes them again at each
`update`, and at each `profile set` for one of them, and replaces or removes
only a file it wrote: one of your own of the same name is left alone, and
`ocnus status` lists each as written, stale, missing or skipped. Run the CLI's tests with `npm test`. A run shows
only the cases that fail, each with all it printed, and ends with how many
cases passed and how many failed, such as `683 passed, 3 failed`. The cases run
side by side, one per processor. Test runs going at the same time on one
machine share its processors, through `test-runs` in `~/.config/ocnus`, so
that together they still run one case per processor, or, after
`ocnus tests queue`, go one at a time, each waiting its turn (see above).
`OCNUS_TEST_JOBS=<n> npm test` runs n at a time however many other runs
are going, though it still waits its turn when they go one at a time, and
`OCNUS_TEST_JOBS=1 npm test` runs the cases one at a time.
`OCNUS_TEST_TIMES=<file> npm test` also writes a line to the file for each
case, with its wall, user and sys times, whether it passed, its area and its
name; [test/TIMES.md](test/TIMES.md) says where a whole run's time goes. Once
a pull request merges, `scripts/after-merge <name>`, run from the clone,
removes the Claude Code worktree under `.claude/worktrees/` that the work was
done in, deletes its branch and updates the clone; see
[CLAUDE.md](CLAUDE.md#after-a-pull-request-merges).

A git worktree of the repo, such as the one `task start` makes for one of
ocnus's own cards, holds a copy of the CLI that is a change being built.
Its `./cli/ocnus` runs only the commands that read: `help`, `status`,
`space ls`, `space team <name>`, `profile ls`, `linear archive` (alone or
with `--json`), `tests` and `tests ls` (each alone or with `--json`),
`approval` (alone or with `--json`), `billing` (alone or with `--json`),
`chain` (alone or with `--json`), `usage` (alone or with `--json`),
`task ls`, `task log`, `task asks`, `host` and `host report`.
Any other command stops before it does anything, says that it is a
worktree's copy, and gives the command that runs it for real:
`OCNUS_LIVE=1 ./cli/ocnus …`, for that one run. The installed `ocnus` is never stopped, whatever folder
it is run from, so an agent in the worktree records its hand-offs with it.

## Recording the host

ocnus can record how hard the host, the machine it runs on, works while
its agents are open, so that whether the machine holds the work back can be
read afterwards. It is off until you turn it on, and works on macOS only.

```sh
ocnus host on                 # turn recording on
ocnus host report [<period>]  # the host's numbers summed up, what used the most, and where the steps' time went
ocnus host report --card <space> <card> --json  # what the host recorded while each of a card's steps ran, as JSON for programs
ocnus host off                # turn it off, and delete every reading
ocnus host                    # whether recording is on, and what it has
ocnus tests run <command>     # run a test command, and record the test run
```

While it is on, `task new`, `task start` and `task build` start the
recorder, a terminal in herdr-core called `ocnus-host`. It takes a
reading every 10 seconds while an agent is open, and stops once none is.
Nothing starts it with the machine: after a restart it starts again with the
next agent. A reading is numbers: CPU (busy, system, and by core type),
memory (pressure, used, swap and compressed), disk (read, written and the
home folder's disk free), network (bytes in and out, Wi-Fi or wired, the
share of TCP bytes sent again, and the Wi-Fi's signal and noise), and power
and heat (on battery, Low Power Mode and the thermal state). It keeps the CPU
and memory of ocnus's agents, with everything running in their
terminals, apart from the rest of the machine, which is one number each.
With it goes each agent's own share of that CPU and memory, the commands it
started included, named by the card it works on, its phase and the step
that card is in, as ocnus's hand-offs say. Each reading also counts the
agents open as working or waiting, and each share says which its agent was.
An agent is working while it takes its turn, and waiting while it is open
but its turn has ended, it waits on you in its tab, it hit an error, or it
has reported no status, as herdr-core says. A tab that holds its shell
alone is neither.

While it is on, `task new` and `task build` also start `claude` with hooks
that mark the agent's time: when it starts and stops, when it is given a
prompt, when each of its tools starts and ends, and when one asks for
permission. Each mark is a word and a time, to the millisecond, in a file
for its card and phase in `~/.config/ocnus/host/marks`. With them each
reading splits each agent's time in its step into three: time on the host,
while its tools run, such as its commands and test runs; waiting on the
model; and the rest, such as waiting on you. The three add up to the time
the agent was open. An agent started in another harness, or while recording
was off, has no split. Each wait on the model is kept too, as its start
and end and nothing more: from a prompt, or the end of the last tool
running, to the next tool's start, a permission asked, or the end of the
turn.

Beside the readings go the test runs. The build phase's skills run every
test command through `ocnus tests run`, whole suite or part, as in
`ocnus tests run npm test`, in ocnus and in every other repo. It
runs the command as it is, with its output, its input and its exit code,
and while recording is on it records the test run: its card and repo, when
it started, how long it took, the CPU it used and the most memory it held at
once, so a run that starts and ends between two readings is there too. It
keeps a fingerprint of the command, never its text: a number that is the
same for the same command, from which the command cannot be read back.
`task build` names the card to its agent, and a test run is recorded only in
one of the space's repos, or a worktree of one; anywhere else it runs the
command alone. Each reading also holds the share of each test run going
then, the CPU and memory of everything the run started, which is in its
agent's share too. A run that ended since the reading before gets the rest
of its CPU in the next one.

The card, phase, step and repo are the only names the readings hold: no
app's name, command line, file, window title, prompt or reply, and no
address, host or site reached, or the network's name. A test run's command
is there only as its fingerprint. The marks hold only their words and
times, never what a tool was called with or gave back. It needs no admin
rights, and is never sent off the machine. Readings, test runs, marks and
waits on the model are kept for 90 days, in `~/.config/ocnus/host`, and
recording uses well under 1% of the CPU.

`host report` takes the last 7 days, `<n>d` or `<n>h` back from now, a day
such as `2026-11-29`, or `2026-11-01..2026-11-29`. It says how much of the
period was recorded, in all and on each day. Time with no reading, such as
when no agent was open, is shown as missing, never as idle. Then it sums up
each number the readings hold of the host, under CPU, memory, disk, network,
and power and heat, and judges none of them: a total for an amount, such as
the bytes read from the disk; an average and the most in one reading for a
level, such as how busy the CPU was, or the least for the disk's free space
and the Wi-Fi's signal; and how long each state lasted, such as each level
of memory pressure. An average weighs each reading by its seconds in the
period. One of the levels is how much of the CPU recording used, its
average with watching the test runs included. A number that no reading in
the period holds, as on a Mac without it or in readings from before it was
recorded, is shown as not read, never as 0. Then it lists the
10 steps and the 10 phases that used the most CPU time in the period, and
the 10 of each that held the most memory at once, each one card's own, such
as LAB-150's build step, with how long it ran. Then come the 10 test runs
that used the most CPU time, and the 10 that held the most memory at once,
each named by its card, its repo and when it started, with how long it ran.
Then it says where the steps' time went: the agents' time in all on the
host, waiting on the model and the rest, then the same for the 10 steps open
longest, each one card's own, such as LAB-152's build step, and how many
steps had no split.

`ocnus host report --card <space> <card> --json` gives a program what
the host recorded while each of a card's steps ran, as one line of JSON, so
that a slow step can be set beside how busy the host was then. Its `steps`
are each time the card was in a step, oldest first, with the start and end
`task log` gives it, the time it waited on you included. The step the card
is in now runs to now and is marked `open`. Each step has its `points`,
one for each reading, with the time it covers, how busy the CPU was across
all cores, the memory used, and the memory pressure as `normal`, `warning`
or `critical`. They are the whole host's figures, not the card's own share.

A step with 60 readings or fewer comes back reading by reading. One with
more comes back as 60 points at most: its time is cut into 60 equal parts,
and each part with a reading in it gives one point, with the average of
its readings' CPU and memory and the worst of their memory pressure, so
every reading counts and none is dropped. Time with no reading has no
point, so it is never given as idle or as 0. Each step says how many
readings it has and how many of its seconds they cover, and with recording
off the JSON says `"recording": false` and still lists the steps, so a
program can show "not recorded" in place of an empty chart. It can be asked
at any point in a card's life, and after its task is finished, for as long
as the readings are kept. A request it cannot make sense of, such as a
period beside `--card` or a card that is not a card ID, is refused with a
message on stderr, exit 1 and nothing on stdout, so a program never reads
words as JSON.

See [herdr/README.md](herdr/README.md#recording-the-host) for what a
reading holds, and for every key of a card's JSON.

## Releasing

A machine installed through npm gets changes only from a release:

```sh
npm version patch        # or minor / major; commits and tags vX.Y.Z
git push --follow-tags
```

Then publish a GitHub release for that tag. The `Publish to npm` workflow runs
the tests and publishes the package. It signs in to npm by
[trusted publishing](https://docs.npmjs.com/trusted-publishers), so there is no
token to keep.

Every push to `main` is published too, as a merge build under the npm tag
`next` (`0.4.1-next.3`, for example). `ocnus update` does not install
those. To try one on a machine installed through npm:

```sh
OCNUS_NPM_SPEC=@johngaynor/ocnus@next ocnus update
```

A plain `ocnus update` goes back to the latest release.
