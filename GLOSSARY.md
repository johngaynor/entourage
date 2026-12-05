# Glossary

The words ocnus's docs, skills, prompts and profiles use, and what each
one means. Use each in this sense only, so that a word names one thing and a
thing has one name. A name stays as it is wherever it appears: a command such
as `task build`, a skill such as `sdlc-review`, a profile such as `build`, a
hand-off value such as `next: review`, a variable such as `OCNUS_HARNESS`,
and a button or a heading.

## Software factory

ocnus as a whole: the CLI, the Herdr mods and layouts it links in, the
skills, the prompts and the profiles. It takes a Linear card from a title to a
merged pull request. Not a collection of agent skills: the skills are one part
of it.

## Orchestrator

The `ocnus` CLI, the part of the software factory that runs the rest. It
makes the tabs, starts an agent in each, records how each step ended, and
moves the card in Linear.

## Space

A group of repos that belong together, with a `SPACE.md` saying what each
repo is for. Its folder is in `~/.config/ocnus/spaces`, though a machine
set up before keeps `projects/` and `PROJECT.md`. It opens in Herdr as one
space, the word Herdr uses for it too, and each of its cards' tabs is there.
The `ocnus space` commands make, open and list them, and the first
argument of every `task` command names one. Project means only a Linear
project.

## Step

One of the eight stages a card goes through, in this order: define, plan,
breakdown, start, build, review, pr and merged. Each step but start and merged
is the skill of its name, such as `sdlc-define`. Start is the
`ocnus task start` command, which the write-up agent runs once the card is
approved, and the chain for a card that was held. A held card that a
canceled card blocks has two more start rows: the question ocnus's watch
asks the human about it, `start` `needs-human`, and the human's answer,
`start` `answered`, which `task answer` records. Merged is where a card
ends: it is only ever named as the next step.

A hand-off names its step on its `step:` line, as in `step: define`.

## Phase

The steps one agent runs. There are two:

- **The write-up phase**: define, plan and breakdown, run by the agent
  `task new` starts. It ends when the card is approved: by the human, or,
  with the breakdown approval off, by the setting, on a card breakdown has
  no doubt about.
- **The build phase**: build, review and pr, run by the agent `task build`
  starts. It ends when the pull requests have merged.

Start and merged are in no phase.

## Build step and build phase

Build is never a noun on its own. **The build step** is the one the
`sdlc-build` skill runs: it makes the change the Plan describes and commits it.
**The build phase** is the build step, the review step and the pr step
together. A **merge build** is something else: the npm prerelease each push to
`main` publishes under the tag `next`.

## Review step, the Review and a GitHub review

Review is never a noun on its own either:

- **The review step** is the one the `sdlc-review` skill runs: it checks the
  build step's work against the card's Done when.
- **The Review**, with a capital R, is the section the review step writes on
  the card.
- **A GitHub review** is a review of a pull request on GitHub, by a person or
  a bot.

What the `ocnus-reviewer` subagent finds is called by its name: what the
reviewer found.

## Chain

What starts a card once the cards that block it are done, so that the human
does not come back to start it. ocnus's watch on the merges runs it: at a
merge, for the cards the merged card was blocking, and at the catch-up. It
starts only a **ready** card: one in a not-started status such as Todo, in a
team of a space, with a Specification and a Plan, whose blockers, and those
of the card it was sliced from, are all done. The `"chain"` setting turns it
off, `ocnus chain` says which it is, and the settings button calls it
Start blocked cards.

**The catch-up** is the same check for every card of a space's teams that
waits, whatever freed it: `ocnus task ready <space>`, which the watch runs
for every space each half hour. A **held** card is one `task start` made
nothing for, because a card that blocks it is not done yet.

At a merge, the watch tells the human about each card the merge freed in
part that it did not start, with a comment on the card in Linear. A card
held by a card not done yet is told that it starts once that card is done.
A card held by a canceled card can never start by itself, since a canceled
card is never done, so the comment asks the human what to do, and the watch
records the same question as the card's hand-off, so that the card shows as
waiting on the human until it starts or the human answers. Nothing removes
a relation. The catch-up comments on nothing and asks nothing.

## Brief

The short catch-up the `brief` skill gives in a Claude Code session, in no
more than five lines and three parts: the original task, what has happened so
far, and what the agent is working on right now. The human gets one by saying
"brief" or `/brief`, and every `needs-human` stop opens with one, with the
question as what is happening now. `ocnus task brief <space> <card>` gets
the human the brief of a card's agent from outside its tab: `claude` gives
it in a copy of the agent's session that is never saved, so the agent is
left alone and its conversation gains no message. That brief is the agent's
too, as it would give it in its tab, and ocnus keeps the last one of each
card until the card's next hand-off. A brief is never a hand-off and never
an answer to a question, and it never stops a run. The `brief` skill is not
a step, so it is the one skill not named `sdlc-…`.

## Question

Something an agent, or ocnus's watch, waits on the human for, which
`ocnus task asks` lists and `ocnus task answer` answers. A question has an id, a text, options,
and one of four kinds:

- **An approval**: `sdlc-breakdown` asking the human to approve the card.
- **A merge**: `sdlc-pr` waiting for the human to merge the card's pull
  requests.
- **A choice**: any other question an agent asks with a `needs-human`
  hand-off, with a list of options of its own. The question the watch asks
  about a card a canceled card holds is a choice too. No agent takes its
  answer, since the card has no task yet: `task answer` records it, and
  what it says is the human's to do.
- **A permission prompt**: Claude Code asking to allow a tool before it runs
  it, in the tab of an agent ocnus started. Its kind is written
  `permission`.

The first three are a card's latest hand-off, for as long as that is
`needs-human`. What an agent asks in its tab alone is not one of the four,
and `task asks` does not list it: a question it asks mid-step with Claude
Code's own list of options, a plan to approve, or a sign-in. `task log`
says that such an agent is waiting in its tab.

## Phase profile and dev profile

A profile is a Claude Code agent definition: a file that gives a session its
tools. There are two kinds:

- **The phase profiles**, `write-up` and `build`, in `agents/`. `claude` starts
  with `ocnus-write-up` for the write-up phase and with `ocnus-build`
  for the build phase.
- **The dev profiles**, `reviewer` and `verifier`, in `.claude/profiles/`. They
  are the `ocnus-reviewer` and `ocnus-verifier` subagents, for work on
  ocnus itself.

Each of the four runs on the model and effort `ocnus profile set` gives
it.

## Agent

The worker in a tab: a harness that ocnus starts there with a first
message, and, when the harness is `claude`, a phase profile. The agent runs
one phase of a card. Not the program it runs in, which is the harness. A
launchd agent, macOS's name for a program launchd runs for the user, is not
one either: the one `ocnus install` writes only wakes ocnus's watch
on the merges, and the docs always call it a launchd agent.

## Harness

The program an agent runs in: `claude` unless `OCNUS_HARNESS` names
another command.

## herdr-core

The agent's host: the part of Herdr that runs each tab's terminal, and so the
harness in it.

## Host

The machine ocnus runs on, whose CPU, memory and disk `ocnus host`
records while agents are open. Alone, host means this machine. The agent's
host is herdr-core, and is always called herdr-core.

## Time on the host

An agent's time while its tools run on the host: its commands, its test
runs and every other tool it calls, from the mark of a tool's start to the
mark of its end. It is one of the three parts `host report` splits a step's
time into, with the wait on the model and the rest, such as waiting on the
human.

## Wait on the model

An agent's time from a prompt, or from the end of its tools, to the model's
next tool call or its stop: the model working out what to do next. It is
one of the three parts `host report` splits a step's time into, with the
time on the host and the rest.

## Test run

One run of a repo's tests, whole suite or part, such as `npm test` or
`npm test -- task`. The ones an agent starts through `ocnus tests run`
go in the host's readings, named by their card and repo. A test run is not
a test case, one of the cases a run runs, and not an entry in the
`test-runs` pool, through which the runs of ocnus's own tests share the
processors.

## Cost at API prices and spend

What a card's agents cost, as Claude Code reports it for each session,
which `task log` gives for each step and for the card. It is always worked
out at API prices. An agent that ran on the Claude subscription paid no
such money: its cost is what the work would cost at API prices, written
with `≈`, as `≈$1.09 at API prices`. An agent that ran on an Anthropic API
key, with billing on `api`, spent it: its cost is spend, as `$1.09 spent on
the API key`. Which one a cost is goes by the account the agent ran on, not
by what `ocnus billing` says when the figures are read. Spend alone is what
`ocnus usage` adds up for today and this week.

## Cache share

How much of the tokens that went into the model was read from the prompt
cache: the cache read tokens over the input, cache read and cache write
tokens together, from 0 to 1. `task log` gives it beside each step's tokens,
as `378k in (88% from cache)`. The rest of what went in was new input, or
written to the cache.
