# entourage

A software factory: agent skills, and the Herdr setup to run them, that take a
Linear card from its title to a merged pull request. The `entourage` CLI is
the orchestrator in it: it opens a tab for each agent, starts it, records how
each step ended and moves the card in Linear. The words these docs use, such
as step, phase and harness, are in [GLOSSARY.md](GLOSSARY.md).

## Status

entourage takes a Linear card from its title to a merged pull request today.
Six skills do the work, one for each step an agent runs, and a seventh,
`brief`, catches you up on a session:

| Skill | What it does |
|---|---|
| `sdlc-define` | The define step: sets a card's type and writes its Specification |
| `sdlc-plan` | The plan step: reads the card and the code, and writes the Plan |
| `sdlc-breakdown` | The breakdown step: decides whether the card is one piece or several slices, then asks you to approve it, unless you have turned that approval off |
| `sdlc-build` | The build step: builds an approved card in its task, making the change the Plan describes, running the tests and committing, pushing nothing |
| `sdlc-review` | The review step: checks the build step's work against the card's Done when, writes what it found on the card as its Review, and sends what is not met back to the build step |
| `sdlc-pr` | The pr step: pushes a reviewed card's branch, opens its pull requests, moves the card to In Review, watches GitHub while you merge them and records the merge once it sees it. It never merges |
| `brief` | Not a step: a catch-up on the session, in no more than five lines and three parts: the original task, what has happened so far, and what the agent is working on right now. In a session entourage started for a card, it reads the card, with its parent card and Linear project, `task log` and the branch's commits. Say "brief" or `/brief` in any Claude Code session for one. It records nothing, is never an answer to a question, and never stops a run |

They live in [skills/](skills/). `entourage install` links them into
`~/.claude/skills`, so any Claude Code session on the machine can run one by
name, such as `/sdlc-define ABC-122`.

Whenever a skill ends or pauses, it hands off with a block: which step it was,
on the block's `step:` line, and whether it is `done`, `needs-human` or
`failed`. A `done` block also names
the step that comes next. The agent records each block with
`entourage task handoff`, and your answer when you reply to a question.
`entourage task log` shows them for a card, with how long each step took, and
the Steps panel in Herdr shows the same for the card whose tab is selected.
With no card, both list the space's cards and where each stands.
A `needs-human` stop opens with a brief, above its block, with the question
as what is happening now, and "brief" or `/brief` gets one at any time. A
brief is in the session only: it is never recorded, so the log and the Steps
panel read after it as they did before.

**What a machine needs.** entourage runs on macOS or Linux. It needs:

- [Herdr](https://herdr.dev), with the `herdr-app` and `hc` commands its
  install brings. Its app has to be opened once, and signed in, before
  entourage's panels can be linked into it, but not before
  `entourage install`; see
  [herdr/README.md](herdr/README.md#set-up-a-clean-machine).
- [Claude Code](https://claude.com/claude-code), as the `claude` command: the
  harness each agent runs in, unless `ENTOURAGE_HARNESS` names another.
- Node, with npm, to install entourage and to update it; see
  [Setting up a machine](#setting-up-a-machine).
- A Linear API key with Write permission, saved with `entourage linear key`;
  see [herdr/README.md](herdr/README.md#seeing-a-spaces-cards).
- `git`, `jq`, `curl`, `sqlite3`, which macOS ships, and `gh`, signed in with
  `gh auth login`. `curl` and `jq` reach Linear, `jq` also reads the settings
  file, `sqlite3` records the hand-offs (see
  [herdr/README.md](herdr/README.md#hand-offs)), and `gh` opens and watches
  the pull requests (see [Tasks](#tasks)).

**What is still off.** `task start` runs no repo's `setup` recipe unless
`ENTOURAGE_SETUP=1` is set, while the local environment each task gets is
worked out. Until then the build step itself installs into each worktree what
the tests need, and [`just`](https://just.systems) matters only once setup is
on; see [what a repo provides](herdr/README.md#what-a-repo-provides). On
Linux, the CPU mod in the `default` layout shows an error where its reading
would be, since it reads macOS's `/usr/bin/top`.

## Setting up a machine

```sh
npm install -g @johngaynor/entourage
entourage install
```

`entourage install` links this repo into the tools on a machine, and
`entourage update` keeps it current. That covers the Herdr setup, the skills,
and the two phase profiles in [agents/](agents/), which it links into
`~/.claude/agents`; see [herdr/README.md](herdr/README.md) for the full
walkthrough. `install` ends by telling you to switch Herdr to the `default`
layout, which holds entourage's panels: the Entourage spaces panel, the Cards
and Steps panels, the Layout dropdown and the settings button. Herdr starts on
its own layout, which has no Layout dropdown, so the first switch is
`ctrl-shift-l`, pressed until `default` shows.

Neither `install` nor `update` needs the Herdr app open, or even opened
before. The mods and layouts go in Herdr's folder, `~/.config/herdr-app`,
which Herdr makes when it is first opened. Until then, both link the skills
and the profiles and make the settings file, and say that the mods and
layouts wait: open Herdr once, then run `entourage update`. Once Herdr has
been opened, they link the mods and layouts whether the app is open or not.
With it open, they refresh it, so it reads them at once; with it closed, it
reads them when it starts.

Both also write a launchd agent,
`~/Library/LaunchAgents/com.johngaynor.entourage.merges.plist`, and load it,
so that entourage's watch on the merges (see [Tasks](#tasks)) comes back by
itself after a restart. launchd runs `entourage task merges --wake` once the
launchd agent is loaded, as at login, and every minute after, with the `PATH`
of the `install` or `update` that wrote it, and its `ENTOURAGE_HOME` if set.
`update` writes and loads it again when that has changed, such as after a
change to your `PATH`, and loads it again if it was booted out. Once the
`entourage` it names is gone, as after `npm uninstall`, the launchd agent
removes its own file and boots itself out of launchd. On a machine with no
`launchctl`, both say so and write nothing, and the watch then comes back
only when an `entourage` command wakes it.

`entourage status` says whether herdr-core, which runs each agent's
terminal, is running. Not running is in order, since `task new` and
`task start` start it; Herdr not installed is a problem, which makes `status`
exit non-zero. The app being closed is in order, and so is Herdr never
opened: the mods and layouts are then listed as `waiting`. See
[herdr/README.md](herdr/README.md#keeping-a-machine-up-to-date).

Under `Watch on the merges:`, `status` also shows entourage's watch on the
merges (see [Tasks](#tasks)), from what it leaves, and never starts it. The
first line says it is running, with how long ago its last pass began and how
many cards wait on their merge, or that it is not running and no card waits.
Either one is in order. While cards wait, it is a problem, which makes
`status` exit non-zero, when the watch has not begun a pass in the last 3
minutes: run `entourage update`, which wakes it. With herdr-core not running,
the line says to start it first, with `hc server start`, since an update
never starts it. A last pass that found `gh` signed out, or its token
refused, is a problem too, naming `gh auth login`; one that could not reach
GitHub for another reason is a note, since the watch asks again each minute.
The last line is the launchd agent: `written`, or a problem when it is
missing or not what `update` would write, which `entourage update` fixes. It
is compared with the `PATH` the agent has, not the one `status` runs with.
On a machine with no `launchctl`, it is a note.

A phase profile is a Claude Code agent definition: the tools a session has.
When the harness is `claude`, `task new` starts the agent with
`entourage-write-up`, for the write-up phase, and `task build` with
`entourage-build`, for the build phase, so each agent has only the tools its
steps use, whatever your own sessions have. Each also gets Linear's MCP
server alone, from [agents/linear-mcp.json](agents/linear-mcp.json), not the
servers of your own sessions. Claude Code asks once to sign in to Linear as
`linear-server` on a machine where it is not signed in under that name.
Both start `claude` without `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN`,
even when your shell profile or the terminal you run them from exports them,
so the agent runs on the Claude subscription you signed in to with `/login`,
not on the API, unless you switch every agent to an Anthropic API key you
save for entourage, with `entourage billing api` (see below). See
[herdr/README.md](herdr/README.md#entourages-variables).

Each of the four profiles, the two phase profiles and the two dev profiles,
runs on the model and effort you pick for it, kept in
`~/.config/entourage/settings.json`. `entourage install` makes the file, with
every profile on Opus at `xhigh` effort, and neither `install` nor `update`
changes it once it is there:

```sh
entourage profile ls                     # each profile's model and effort
entourage profile set build effort high  # change one
entourage profile set write-up model sonnet
```

| Profile | Kind | Runs |
|---|---|---|
| `write-up` | phase profile | the agent `task new` starts, for the write-up phase |
| `build` | phase profile | the agent `task build` starts, for the build phase |
| `reviewer`, `verifier` | dev profiles | the `entourage-reviewer` and `entourage-verifier` subagents, for work on entourage itself |

A model is one of claude's aliases (`fable`, `opus`, `sonnet`, `haiku`) or a
full model name like `claude-opus-5-5`, and an effort is `low`, `medium`,
`high`, `xhigh` or `max`. `profile set` refuses anything else and leaves the
file as it was. `task new` and `task build` start `claude` with `--model=` and
`--effort=`, which beat the phase profile's own model and your own Claude Code
settings; only `CLAUDE_CODE_EFFORT_LEVEL` beats the effort. A profile or value
the file leaves out is Opus at `xhigh`. A file that is not valid settings
stops `task new` and `task build` before an agent starts, saying what in it is
wrong, and `entourage status` says so too. The file is read with `jq`. In
Herdr, the settings button, a cog at the right end of the tab bar, shows and
changes the same values, and below them archiving, the tests setting, the
breakdown approval and billing, which follow here, each with a click; see
[herdr/README.md](herdr/README.md#the-settings-button).

The same file says whether a merged card is archived in Linear, as
`"archive": true` or `false`. It is off until you turn it on: with no
`"archive"` in the file, or no file, and `install` and `update` never write
one.

```sh
entourage linear archive         # say whether archiving is on (--json for programs)
entourage linear archive on      # turn it on
entourage linear archive off     # turn it off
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

The file also says how the runs of entourage's own tests on this machine
(`npm test`, in a clone of entourage or a worktree of one) use its
processors, as `"tests": "share"` or `"queue"`. They share until you choose
otherwise: with no `"tests"` in the file, or no file, and `install` and
`update` never write one.

```sh
entourage tests          # say which is set (--json for programs)
entourage tests queue    # have test runs go one at a time
entourage tests share    # have them share the processors again
```

Sharing, runs going at the same time run one case per processor between
them. With `queue`, a run that starts while another is going says that it
is waiting, and how many runs are ahead of it, and starts no case until none
that started before it is going, whether those ended or were stopped with
Ctrl-C or `kill -9`. Then it has every processor, though a case that a run
stopped with Ctrl-C still had going keeps its processor until it ends. Runs
that wait go in the order they started, and a run with `ENTOURAGE_TEST_JOBS`
set waits its turn too. Each run reads the setting as it starts, so a run
already going or waiting keeps to the one it started with. `share` and
`queue` leave the profiles and `"archive"` as they are, and anything else is
refused, naming both, with the file left as it was; a `"tests"` that is not
`"share"` or `"queue"` makes the file not valid settings. A test run reads
the file with `jq` alone, and shares when it does not find `"queue"` there.

The file also says whether breakdown, the last step of the write-up phase,
asks you to approve each card, as `"approval": {"breakdown": true}` or
`false`. It is on until you turn it off: with no `"approval"` in the file, or
no file, and `install` and `update` never write one.

```sh
entourage approval                   # say whether it is on (--json for programs)
entourage approval --breakdown off   # have breakdown approve a card it has no doubt about
entourage approval --breakdown on    # have it ask you again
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
subscription, or an Anthropic API key you save for entourage. It is the
subscription until you choose otherwise: with no `"billing"` in the file, or
no file, and `install` and `update` never write one. Claude Code sessions you
start yourself keep their own login either way.

```sh
entourage billing                  # say which is set, and whether a key is saved (--json for programs)
entourage billing key              # save an Anthropic API key: it asks for it, or reads it from stdin
entourage billing api              # run every agent on that key
entourage billing subscription     # run them on the subscription again
```

`billing key` saves the key in entourage's env file, as `linear key` saves
the Linear key: it is never an argument, the file is left readable by you
alone, and a linked env file, or one in a git repo, is left alone. Only a key
that starts `sk-ant-` is taken, and it is not checked with Anthropic. On
`api`, `claude` starts with an `apiKeyHelper` in `--settings=`, a command it
runs to ask entourage for the key, so the key is in no argument and in no
agent's environment, and the agent starts without asking whether to use it.
An `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` you export is still kept from
it, and is never taken for the saved key. On `api` with no key saved, `task
new` and `task build` stop before an agent starts, and say how to save one. A
change reaches the next agent started; one already running keeps the account
it started on. The profiles' model and effort hold either way, and the
`entourage-reviewer` and `entourage-verifier` subagents bill as the session
they run in. `--json` prints it as one line, such as
`{"file":"…/settings.json","billing":"subscription","key":true}`. `api` and
`subscription` leave the rest of the file as it is, and anything else is
refused, with the file left as it was; a `"billing"` that is not
`"subscription"` or `"api"` makes the file not valid settings. A Claude Code
whose own `/login` is a Console API key uses that key whatever is set here.

`entourage status` shows billing below the Linear key: a `mode` line saying
which is set, and a `key` line saying whether a key is saved, never the key
itself. On `api` with no key saved, a `problem` line takes the `key` line's
place, saying to run `entourage billing key`, and `status` exits non-zero.
In Herdr, the settings button shows which is set and switches it with a
click, through `billing subscription` and `billing api`; the key is saved in a
terminal, with `billing key`.

## Spaces

A space groups the repos that belong together, with a `SPACE.md` saying
what each repo is for, and opens in Herdr as one space, the word Herdr uses
for it too. A repo is cloned once and can be in several spaces.

```sh
entourage space new my-space
entourage space add my-space ~/Dev/api
entourage space add my-space ~/Dev/web
entourage space open my-space
```

`space new` also takes the repos after the name, to do the first three
lines in one: `entourage space new my-space ~/Dev/api ~/Dev/web`.

`space open` shows the space in the Herdr app, so the app has to be open:
with it closed, it says so and changes nothing. When the space's agents were
started with the app closed, it shows the space the app put them in, rather
than making a second one.

In Herdr, the `+` at the top of the Entourage spaces panel does the same
without a terminal: choose a repo's folder, name the space in the New space
dialog, and it opens. The panel is the `entourage-spaces` mod, on the
`default` layout; Herdr's own list of spaces is its `spaces` mod.

Your spaces live in `~/.config/entourage/spaces`, outside this repo, so
they are never published and survive updates.
A machine set up before keeps `~/.config/entourage/projects` and `PROJECT.md`:
while it has no `spaces` folder, entourage finds its spaces where they are,
makes a new one there too and moves nothing. See
[herdr/README.md](herdr/README.md#spaces) for how a space is laid out.

`space new` also marks the space's folder as trusted in Claude Code's own
file, `~/.claude.json`, so an agent started there is not stopped by the "do
you trust this folder?" question. Only a space folder that entourage made is
marked: never a repo, and not a space folder you linked in from somewhere
else. This needs `jq`; without it Claude Code asks once.

## Tasks

A task is one piece of work in a space, usually a Linear card. Two commands
make it, in this order: `task new`, then `task start`, which the write-up phase
runs once you approve the card, unless you hold it for later.

To see which cards there are first, `task ls` lists the open cards of the
space's Linear teams, under their statuses:

```sh
entourage linear key                  # once: save your Linear API key
entourage space team my-space ABC     # once: the team whose cards are ABC-122
entourage task ls my-space
```

It asks Linear itself, with no agent running. `entourage status` checks the
saved key with Linear each time it runs: it says whose the key is when it
works, notes when no key is saved or when the key could not be checked, and
lists a key Linear rejects as a problem, which makes `status` exit non-zero.
For a key that works, it also checks whether the key can change cards, by
asking Linear to change a card that cannot exist, which changes nothing. A
key with Read permission alone lists cards, so `task ls` and the Cards panel
work with it, but `linear type`, `linear section`, `linear slices` and
`linear move` fail with it, and the card skills fall back to the agent's own
Linear tools.
`status` lists such a key as a problem too, and exits non-zero. `linear key`
checks the same before it saves a key: it saves one that cannot change cards,
then says so. Either way, the fix is a key with Write permission, saved with
`entourage linear key`.
See [herdr/README.md](herdr/README.md#seeing-a-spaces-cards) for the details.

`task new` writes the card up. It opens a tab in the space, in Herdr, and
starts an agent there for the write-up phase, with the `entourage-write-up`
phase profile on the `write-up` profile's model and effort. The agent runs
the phase's three skills on the card and then asks you to approve it, unless
the breakdown approval is off (see below):

```sh
entourage task new my-space ABC-122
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

Recording your approval moves the card in Linear to its team's first
not-started status (Todo in Lab), and each of its sub-issues with it. When a
card cannot be moved, the approval is still recorded, and the agent tells you
which card, and why. `task log` shows that too, under the approval's row.
Then the agent starts the build phase with `task start`, unless you hold it
for later. The approval itself closes nothing: the write-up session stays
open until `task start` has opened the build tab, which then puts it away
(see below).

With the breakdown approval off (`entourage approval --breakdown off`, see
[Setting up a machine](#setting-up-a-machine)), the agent does not ask you to
approve a card it has no doubt about: the setting approves it. It writes the
Breakdown, makes the sub-issues when the card is sliced, records the
approval, which moves the card as yours does and says the setting gave it,
and runs `task start` itself, as for an approval to start now. A card it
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
entourage task log my-space ABC-122
```

A card the setting approved, with the breakdown approval off, has no
question or answer for the approval, since no one was asked. Its breakdown
row has a line under it that says the setting approved it:

```
2026-11-30T10:41:53Z  breakdown  done, then start       2m 10s
    summary: Approved by the setting, with the breakdown approval off, to start now. One piece.
    approved: by the setting (entourage approval --breakdown off), not the human
```

Leave the card out to see every card in the space that has hand-offs,
newest first, with where each stands, such as waiting on you, or merged:

```sh
entourage task log my-space
```

It also asks Herdr what each card's agent is doing, and says so when the
agent needs you or is not getting on with its step: waiting in its tab on a
permission prompt, a question or a sign-in, hit an error, stopped without
handing off, or not running. That shows in place of where the card stands,
and as the last line of the card's own log. It is read from herdr-core each
time and never stored, so it shows with the Herdr app closed too. See
[herdr/README.md](herdr/README.md#hand-offs).

While a card's pull requests wait on you to merge them and its agent's own
watch (below) is not running, `task log` also says when what should happen
for them cannot. When one is closed without merging, or in conflict with
its default branch, and the card has no agent running to wake, since its
tab is closed or its shell is back in the foreground, it names the pull
request and says so: `acme/api#7 in conflict, no agent running`. When
nothing can watch them, because herdr-core is not running, Herdr's `hc` is
not installed, entourage's own watch is not running, or `gh` cannot ask
GitHub, such as when it is signed out, it says
`nothing watching its pull requests:` and why. That shows in the list, in
the card's own log and in the Steps and Cards panels, which draw what
`task log` says. While the card's own watch runs, or entourage's watch is
watching and no pull request is closed or in conflict, the card shows as
waiting on you, as before.

`task start` starts the work, once you have approved the card. It takes the
card too, makes a branch and a git worktree of it in every repo of the
space, opens a tab for it, and starts the agent there that runs the build
phase. The write-up phase runs it once you approve the card, or gives it to
you when you chose to start later:

```sh
entourage task start my-space ABC-122
```

As with `task new`, the Herdr app does not have to be open. With the app
open, the app opens the task's tab, as it always has; with it closed, `task
start` starts the tab's terminal in herdr-core itself, in the folder the tab
would start in, and says how to attach to it, and opening Herdr later shows it
as a tab named after the task. When herdr-core is not running,
`task start` starts it; when Herdr is not installed, or herdr-core does not
start, it stops before it makes anything. See
[herdr/README.md](herdr/README.md#starting-the-work).

Once the build tab is open, `task start` puts the card's write-up session
away, so finished write-up sessions do not pile up. For a sub-issue it is the
session of the card it was sliced from, whose tab it was written up in. It
starts `task close` for that card in herdr-core, detached, with no tab:

```sh
entourage task close my-space ABC-122
```

`task close` waits for the write-up agent's turn to end, which with start now
is the turn in which it ran `task start`. Then it ends the agent's Claude session with `/exit`, waits
for the tab's shell to come back, and closes the tab, or with the Herdr app
closed ends its terminal in herdr-core, so opening the app later shows no tab
for it. The clean exit is what archives the session in the Claude app's list
of sessions, with Remote Control on. Its transcript stays, so
`claude --resume` still opens it. A live agent is never killed: when it has
not exited 30 seconds after `/exit`, or the tab runs a program that reports
no status, the tab is left open. With start later, the write-up session stays
open until you run `task start`, from any terminal. When `task start` stops,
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
entourage task start my-space ABC-122 app:athlete billing
```

It asks Linear for the card and names the branch from it:
`<type>/<card-id>-<short-name>`, following
[Conventional Branch](https://conventionalbranch.org). The type is the one
the write-up phase set on the card, and the short name is the first four
words of its title, leaving out a, an and the. "Insert the task here" gives
`feat/abc-122-insert-task-here`. Everything after the type names the task:

```
~/.config/entourage/spaces/my-space/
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
entourage task start my-space ABC-122 --type feat --title 'Insert the task here'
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
out. With `ENTOURAGE_SETUP=1`, a repo that has a `justfile` with a `setup`
recipe gets `just setup` run in the task's tab, so the checkout is ready to
work in. See [what a repo provides](herdr/README.md#what-a-repo-provides).

Then the task's tab runs this as its command, after `just setup` when setup
runs, so the agent starts once the checkout is ready, and nothing is typed
into a shell, by you or by entourage:

```sh
entourage task build my-space ABC-122
```

`task build` starts the agent for the build phase in the harness, `claude`
unless `ENTOURAGE_HARNESS` names another, with the `entourage-build` phase
profile on the `build` profile's model and effort, and a first message that
has it build the card with the `sdlc-build` skill, check that work with the
`sdlc-review` skill, and then put it up as a pull request with the `sdlc-pr`
skill. If the agent stops, run the same command again in the tab. It runs only
in the card's own task folder. With `--continue <message>` after the card, it
continues `claude`'s last session in the task instead, with that message, on
the same profile, model and effort, which a bare `claude --continue` would
not give it; entourage's watch runs it to wake an agent that has exited (see
below). Another harness refuses `--continue`. When a phase profile is not linked, `task new`
and `task build` stop before they start anything, and say to run
`entourage update`. Both start the agent on the account `entourage billing`
sets, the subscription unless it is `api`; on `api` with no Anthropic key
saved they stop before they start anything, and say to run
`entourage billing key`. Another harness, named by `ENTOURAGE_HARNESS`, starts as it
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
team's last started status, with `entourage linear move <card> review`; in a
team with one started status the card stays in it. When the card cannot be
moved, it says so, and why, and goes on.

Then it asks you to merge them, as `needs-human` with their links. Merge each
one on GitHub yourself; you don't have to tell the agent. It watches them
with `entourage task watch`, run in the background: it asks GitHub every
minute, however long the pull requests have been open, so the agent sees a
merge within a minute or so, and the agent is woken only when that is
settled, or when the watch can no longer ask GitHub: then the agent asks
you, as `needs-human`, with what the watch said and what would put it right,
such as `gh auth login`, and starts the watch again once you say it is put
right. When no agent is watching them, because the agent has exited, its
tab is closed or that watch has stopped, entourage's own watch sees the merge
instead (see below). Once every one has merged, the agent records the merge
as your answer, so `task log` shows how long the pull requests waited on
you, and hands off `done` with `merged` next, which ends the card: `task log`
shows the card as merged, and recording it moves the card to Done in Linear,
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
(`entourage linear archive on`, see above), recording the merge then archives
the card in Linear, and every other done, canceled or duplicate card of the
space's teams. A slice or a sliced card is archived with its family once all
of it is closed, so the merge that closes a parent archives it with all its
slices, and a family with a card still open stays as it is. A card that is
not archived never stops the merge either: the note names it and says why,
such as no key saved, a key that cannot write, Linear out of reach, a card
that is not closed, or a parent with slices still open. The first call
Linear refuses or cannot answer ends the archiving, and the next merge goes
on with it. Telling the agent
in the tab that they have merged makes it check at once, with
`task watch --once`; if one has not merged yet, it names it and asks again.
When one is closed without merging, it asks you whether to stop. No agent
merges a pull request.

When the default branch moves on and a pull request comes to conflict with it,
the agent brings it up to date without asking you. It merges the default
branch into the task's branch, never by a rebase, fixes what the repo's tests
then find and commits the merge, and the review step checks each Done when
item again and revises the card's Review. Then it pushes, never forced, adds a
line under **Brought up to date:** to the pull request's description, saying
which files conflicted and what the fix changed, and waits for you again. A
pull request with no conflict gets no push. It asks you, as `needs-human`
naming the pull request and the files in conflict, only when it cannot get the
tests to pass or when the fix would change what a Done when item says, and
pushes nothing until you answer.

```sh
entourage task watch my-space ABC-122 [--once]
```

`task watch` asks GitHub, with `gh`, for the pull request of each of the
task's worktrees, skipping one whose branch has none, and prints a line for
each: `merged`, `open`, `closed` or `conflict`, and its URL. `conflict` is an
open one that GitHub says conflicts with its default branch; while GitHub is
still working that out, it is `open`. It checks again a minute after each
check, however long the pull requests have been open, and ends once every one
has merged (exit 0), one is closed without merging (exit 3) or one is in
conflict (exit 4). A closed one comes first, so it is 3 whatever the others
are. With `--once` it
checks once, and exits 2 while one is still open. It also ends, with 1, when
it cannot ask GitHub: at once, at a check where `gh` is signed out or GitHub
refuses its token, saying to run `gh auth login`, with or without `--once`;
and after 10 checks in a row that could not ask GitHub about a pull request,
such as with the network or GitHub out of reach, saying why the last one
failed. A check that asks GitHub about every pull request starts that count
again, so a short drop in the network does not end it. It changes nothing.

That watch runs in the background of the agent's Claude session, so it goes
when the agent exits or its tab closes, when Claude Code stops the background
commands of a session left idle, and after `claude --continue` or `--resume`,
which don't start it again. For a merge no agent is watching, entourage has a
watch of its own, in a herdr-core terminal called `entourage-merges`:

```sh
entourage task merges [--once | --wake]
```

Recording the agent's question with the pull requests' links wakes it, and
so do `task new`, `task start`, `task build` and `entourage update`, which
wakes it for the cards that were waiting before it was there. So does the
launchd agent that `install` and `update` write (see
[Setting up a machine](#setting-up-a-machine)), which runs
`entourage task merges --wake` every minute: after a restart, the watch is
back within a minute of herdr-core starting, whether the Herdr app, the
phone or an `entourage` command started it, and a watch that died comes back
the same way. `--wake` only wakes it, and says nothing. It starts only
while a card waits on its merge and herdr-core is running, never starts
herdr-core, and never runs twice. Every minute, it asks GitHub about the
pull requests of every card whose latest hand-off is the pr step's question,
in any space and however long ago, in one call, with `gh api graphql`,
however many cards wait and in however many spaces and repos; past 100
worktrees, it asks in calls of 100. It names each worktree's repo by its
`origin`, `https://github.com/<owner>/<name>` or
`git@github.com:<owner>/<name>`, and its branch, and reads the answer as
`task watch` does: only the branch's newest pull request counts, and an open
one that GitHub says conflicts with its default branch is in conflict. A
repo that GitHub answers with an error, or a worktree whose origin is not on
GitHub, leaves only its own card as it is, and `task log` says why; the
other cards are answered all the same. With `gh` signed out, or its token
refused, no card's pull requests can be seen, and the watch says to run
`gh auth login`. Once every pull request of a card has merged and no agent
is watching them, it records the merge as the agent
would: your answer, so `task log` shows how long the pull requests waited on
you, then `done` with `merged` next, which moves the card to Done in Linear.
No agent is watching them when the task's tab is closed, the agent has exited
and left its shell, or the agent is idle with no `task watch` of the card
running. So the merge is recorded within a few minutes, with the Herdr app
open or closed, while herdr-core is running. It leaves the card to its agent
while that agent's watch runs, or while the agent is busy, and records nothing
while a pull request is open, closed without merging or in conflict; it pushes
nothing. Once it has recorded the merge, it finishes the task, as the agent
would with its last command: an agent idle in the task's tab is ended first,
as `task close` ends one, with `/exit` and up to 30 seconds for its shell to
come back, never killed, then `task finish` (below) removes the task and
closes its tab, with the Herdr app open or closed. When `task finish` refuses,
as for work it would lose, or the agent does not exit, the task is left as it
is, and `task log` shows why, as `task not finished: …` in the merge's flags;
run `task finish` yourself once you have dealt with it. It ends once no card
waits, and `--once` checks once. Once a card's merge is recorded, by its
agent or by this watch, `task handoff` refuses any other block for it, saying
the merge is recorded already, so it is recorded once, whichever sees it
first. Then the agent records nothing more and runs no `task finish`.

When a pull request is closed without merging, or comes into conflict with
its default branch, such as when you merge other pull requests overnight,
while no agent is watching it, the watch wakes the card's agent instead,
within a few minutes. An agent idle in the task's tab is told what was seen,
in a message that starts with `entourage-merges:`, and to start its watch
again. One that has exited, leaving the tab's shell in the foreground, is
started again there with
`entourage task build <space> <card> --continue '<message>'`. The agent
then brings the pull request up to date, or asks you about the closed one,
as it does when its own watch sees it; the watch itself records and pushes
nothing for it. It wakes the agent once for each closed or conflicting pull
request: a pull request seen again in another state, such as brought up to
date, can wake it again later. It never wakes it while the card's own watch
runs, nor for one the agent saw itself and is asking you about. A busy agent,
or a closed tab, is woken at a later pass, once it is idle or has exited.
What it woke each card's agent for is kept in
`~/.config/entourage/merges/<space>/<card>.woke` while the card waits.
For `task log`, each pass also leaves when it began, in
`~/.config/entourage/merges/.alive`, and what it saw of each card's pull
requests, in `~/.config/entourage/merges/<space>/<card>`. For
`entourage status`, a pass whose call to GitHub failed leaves when, whether
`gh` needs signing in, and `gh`'s words, in
`~/.config/entourage/merges/.gh`, which the next pass whose call works, or
that asks GitHub nothing, removes. All of them go once no card waits.

To have something changed instead of merging, say what in the tab. The agent
makes the change on the task's branch, with its test, runs the whole test
suite, then commits and pushes it, never forced, so the pull request shows
it, and adds it to the pull request's description. Then it asks you again,
and `task log` shows another `pr` `needs-human` after your answer. A change
that would alter what you approved on the card, such as a Done when item or a
new dependency, it asks you about before it makes it. It takes changes only
from what you say in the tab, not from GitHub review comments or CI.

Once the merge is recorded, the agent ends the task with `task finish`, as its
last command, so you remove nothing by hand:

```sh
entourage task finish my-space ABC-122
```

It removes the task's worktrees, deletes its branch in each repo, deletes its
folder and, last, closes its tab, the one the agent runs in. With the Herdr
app closed, it ends the tab's terminals in herdr-core instead. It checks every
repo first, and removes nothing when that would lose work:
changes that are not committed, commits that never reached the default
branch (pushed or not), or git-ignored files that the repo's `made-by-setup`
recipe does not say its setup makes again. It names each one, and the agent
tells you all of it and leaves the task as it is. A pull request closed
without merging leaves the task too. Run the command yourself for a task the
agent or entourage's watch left, once you have kept what it named. See
[herdr/README.md](herdr/README.md#finishing-a-task).

Each skill also runs on its own in any Claude Code session, as
`/sdlc-build ABC-122`, `/sdlc-review ABC-122` or `/sdlc-pr ABC-122`.

To work on entourage itself, clone the repo and run `cli/entourage install`
from the clone instead. A clone also writes the dev profiles, the
`entourage-reviewer` and `entourage-verifier` subagents, from
[.claude/profiles/](.claude/profiles/)
into `~/.claude/agents`, with the model and effort the settings file names for
the reviewer and the verifier, so a session can start them by name to review
a change or check what the reviewer found; see
[CLAUDE.md](CLAUDE.md#reviewing-a-change). It writes them again at each
`update`, and at each `profile set` for one of them, and replaces or removes
only a file it wrote: one of your own of the same name is left alone, and
`entourage status` lists each as written, stale, missing or skipped. Run the CLI's tests with `npm test`. A run shows
only the cases that fail, each with all it printed, and ends with how many
cases passed and how many failed, such as `683 passed, 3 failed`. The cases run
side by side, one per processor. Test runs going at the same time on one
machine share its processors, through `test-runs` in `~/.config/entourage`, so
that together they still run one case per processor, or, after
`entourage tests queue`, go one at a time, each waiting its turn (see above).
`ENTOURAGE_TEST_JOBS=<n> npm test` runs n at a time however many other runs
are going, though it still waits its turn when they go one at a time, and
`ENTOURAGE_TEST_JOBS=1 npm test` runs the cases one at a time. Once
a pull request merges, `scripts/after-merge <name>`, run from the clone,
removes the Claude Code worktree under `.claude/worktrees/` that the work was
done in, deletes its branch and updates the clone; see
[CLAUDE.md](CLAUDE.md#after-a-pull-request-merges).

A git worktree of the repo, such as the one `task start` makes for one of
entourage's own cards, holds a copy of the CLI that is a change being built.
Its `./cli/entourage` runs only the commands that read: `help`, `status`,
`space ls`, `space team <name>`, `profile ls`, `linear archive` (alone or
with `--json`), `tests` (alone or with `--json`), `approval` (alone or with
`--json`), `billing` (alone or with `--json`), `task ls`, `task log`,
`task watch`, `host` and `host report`.
Any other command stops before it does anything, says that it is a
worktree's copy, and gives the command that runs it for real:
`ENTOURAGE_LIVE=1 ./cli/entourage …`, for that one run. The installed `entourage` is never stopped, whatever folder
it is run from, so an agent in the worktree records its hand-offs with it.

## Recording the host

entourage can record how hard the host, the machine it runs on, works while
its agents are open, so that whether the machine holds the work back can be
read afterwards. It is off until you turn it on, and works on macOS only.

```sh
entourage host on                 # turn recording on
entourage host report [<period>]  # how often CPU, memory and disk were at their limit, with how many agents working and how much slower test runs were, what was going then, what used the most, where the steps' time went, whether the network may be the cause, and what to upgrade first
entourage host off                # turn it off, and delete every reading
entourage host                    # whether recording is on, and what it has
entourage tests run <command>     # run a test command, and record the test run
```

While it is on, `task new`, `task start` and `task build` start the
recorder, a terminal in herdr-core called `entourage-host`. It takes a
reading every 10 seconds while an agent is open, and stops once none is.
Nothing starts it with the machine: after a restart it starts again with the
next agent. A reading is numbers: CPU (busy, system, and by core type),
memory (pressure, used, swap and compressed), disk (read, written and the
home folder's disk free), network (bytes in and out, Wi-Fi or wired, the
share of TCP bytes sent again, and the Wi-Fi's signal and noise), and power
and heat (on battery, Low Power Mode and the thermal state). It keeps the CPU
and memory of entourage's agents, with everything running in their
terminals, apart from the rest of the machine, which is one number each.
With it goes each agent's own share of that CPU and memory, the commands it
started included, named by the card it works on, its phase and the step
that card is in, as entourage's hand-offs say. Each reading also counts the
agents open as working or waiting, and each share says which its agent was.
An agent is working while it takes its turn, and waiting while it is open
but its turn has ended, it waits on you in its tab, it hit an error, or it
has reported no status, as herdr-core says. A tab that holds its shell
alone is neither.

While it is on, `task new` and `task build` also start `claude` with hooks
that mark the agent's time: when it starts and stops, when it is given a
prompt, when each of its tools starts and ends, and when one asks for
permission. Each mark is a word and a time, to the millisecond, in a file
for its card and phase in `~/.config/entourage/host/marks`. With them each
reading splits each agent's time in its step into three: time on the host,
while its tools run, such as its commands and test runs; waiting on the
model; and the rest, such as waiting on you. The three add up to the time
the agent was open. An agent started in another harness, or while recording
was off, has no split. Each wait on the model is kept too, as its start
and end and nothing more: from a prompt, or the end of the last tool
running, to the next tool's start, a permission asked, or the end of the
turn.

Beside the readings go the test runs. The build phase's skills run every
test command through `entourage tests run`, whole suite or part, as in
`entourage tests run npm test`, in entourage and in every other repo. It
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
waits on the model are kept for 90 days, in `~/.config/entourage/host`, and
recording uses well under 1% of the CPU.

`host report` takes the last 7 days, `<n>d` or `<n>h` back from now, a day
such as `2026-11-29`, or `2026-11-01..2026-11-29`. For each of CPU, memory
and disk it says how much of the recorded time it was at its limit: the CPU
at least 90% busy across all cores, memory pressure at warning or critical,
or under 10% of the home folder's disk free. Time with no reading, such as
when no agent was open, is shown as missing, never as idle. It also says how
much of the CPU recording used, watching the test runs included. Then, for
each number of agents working at once, from none up, it says how long that
many were working and how much of that time the CPU or memory was at its
limit. It names the fewest working at which that was at least a quarter of
the time, as the number from which the host was the limit, so you can tell
how many agents to run at once, or says the host was not the limit at any
number. Readings from before the agents working were counted are left out
of these figures, and their time is counted on a line of its own. Under
each number from 2 up, it says how much slower test runs were than with one
agent working, as a percentage, such as `test runs 30% slower than with 1
working, from 3 runs of 1 command against 3 with 1 working`. It sets only
runs of the same command in the same repo against each other, and a command
counts only once it has run at least 3 times with that many working and 3
times with one; with none that has, it says it cannot tell yet. A test run
counts at the number of agents working for most of its time. Runs cut
short, runs from before the fingerprints were kept, and runs while no
reading counted the agents working are left out. Then it names the 5
longest stretches in the period when the CPU or memory was at its limit,
longest first: when each started, how long it lasted and which of the two
was at its limit, then every card going then, with its step, or its phase
when it was in none, and every test run going then, each with its share of
all cores over the stretch and the most memory it held. Each card also says
for how much of the stretch its agent was working. With none, it says the
host was never at its limit for CPU or memory. Disk is not among them: a
full disk is not caused by a moment's work. Then it lists the
10 steps and the 10 phases that used the most CPU time in the period, and
the 10 of each that held the most memory at once, each one card's own, such
as LAB-150's build step, with how long it ran. Then come the 10 test runs
that used the most CPU time, and the 10 that held the most memory at once,
each named by its card, its repo and when it started, with how long it ran.
Then it says where the steps' time went: the agents' time in all on the
host, waiting on the model and the rest, then the same for the 10 steps open
longest, each one card's own, such as LAB-152's build step, and how many
steps had no split.

Then it says whether the network may be the cause, as a slow wait on the
model can be the network rather than the host. A wait is slow when it took
over twice the median of every wait on the model recorded, up to 90 days.
When waits that ended in the period were slow while CPU, memory and disk
were all below their limit, in every reading over the wait, it says so:
`The network may be the cause: 14 of 120 waits on the model were slow (over
twice the median of 6.2s) while CPU, memory and disk were below their
limit.` A slow wait with no reading over it does not count. With none, it
says nothing. It cannot tell a slow network from a slow model.

Last comes the verdict, one line with the numbers behind it, so that money
goes on what slows the agents' work on the host. It weighs each reading by
the agents' time on the host in it, the seconds their tools ran, an agent's
second each, from the splits. With fewer than 10 steps with their time
split in the period, or under 1 hour of the agents' time on the host, there
is too little data yet, and it says how many and how long. Otherwise, of
CPU, memory and disk, the one at its limit for the most of the agents' time
on the host, when that is at least 10% of it, is the one to upgrade first:
`upgrade memory first: it was at its limit for 23.0% of the agents' 6h 10m
on the host (CPU 8.0%, disk 0.0%)`. When over half of its time at its limit
was on battery, in Low Power Mode or with the thermal state at serious or
critical, the verdict is that the power state was the limit, in place of an
upgrade: plugging in, or letting the machine cool, costs nothing. With none
at its limit for 10%, the network was the limit when at least 10% of the
period's waits on the model were slow while CPU, memory and disk were below
their limit, so that no host upgrade is bought that would not have helped.
Otherwise no upgrade is needed.
See [herdr/README.md](herdr/README.md#recording-the-host) for what a
reading holds.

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
`next` (`0.4.1-next.3`, for example). `entourage update` does not install
those. To try one on a machine installed through npm:

```sh
ENTOURAGE_NPM_SPEC=@johngaynor/entourage@next entourage update
```

A plain `entourage update` goes back to the latest release.
