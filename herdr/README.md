# herdr

Shared setup for the [Herdr](https://herdr.dev) desktop app: mods (panels) and
layouts (whole-window arrangements of mods).

## What's here

| Path | What it is |
|---|---|
| `mods/cpu/` | Live CPU usage with a scrolling history. macOS only (reads `/usr/bin/top`). |
| `mods/memory/` | Live memory use with a scrolling history, like the CPU mod's: memory used out of the Mac's total, in GB, as Activity Monitor's Memory Used counts it. Each reading is a bar as high as the share of the Mac's memory in use, coloured by macOS's memory pressure: green for normal, yellow for warning, red for critical. Under the figure, `claude` is the resident memory of every process whose command is `claude`: ocnus's agents, while their harness is `claude`, and any Claude Code session you opened yourself, but not what they run, such as a test run, which counts in memory used alone. So it is not the recorder's `mem_agents_mb`, which counts every process under a terminal labelled with one of your spaces (see [Recording the host](#recording-the-host)). `swap` is the swap in use. It reads macOS itself, so it shows the same whether recording is on or off. macOS only (reads `sysctl`, `vm_stat` and `ps`). |
| `mods/usage/` | The Usage section, above Memory and CPU, and as small: how much of your Claude subscription's five-hour and weekly usage limits is used, as a percentage and a bar each, and when each resets, as the agents ocnus starts last read them. See [The Usage section](#the-usage-section). |
| `mods/layout-switch/` | A dropdown that shows the current layout and switches to another. |
| `mods/ocnus-spaces/` | The Ocnus spaces panel: every space in your config, open or not. Click one to show it; `+` makes a new one. It is not `spaces`, which is Herdr's own list of the spaces it has open. |
| `mods/cards/` | The open Linear cards of the space that is showing, under their statuses. Start writes a card up with `task new`; Open shows the tab of a card already started. |
| `mods/card-list/` | The card list, at the top of the `vibe` layout's middle column: the cards of the space that is showing, in two views. Agents lists the cards running now, the ones that need you first; Linear lists every open card under its parent card, with Start for a card not approved yet. A click on a running card opens its agent on the right. See [The card list](#the-card-list). |
| `mods/steps/` | The steps of the card whose tab is selected: what each did, how long it took, and how long it waited on you. With no card's tab selected, the space's cards and where each stands. |
| `mods/step-counts/` | The Step counts section, right above Usage and about as small: the seven steps, each with a dot for every card of the space that is showing that stands on it, coloured by how the card's agent is doing, and how many there are. See [The Step counts section](#the-step-counts-section). |
| `mods/agent-settings/` | The settings button, a cog at the right end of the tab bar, and the popup it opens: the model and effort of each phase profile and dev profile, then the breakdown approval, archiving, the tests setting and billing, each of which a click changes. See [The settings button](#the-settings-button). |
| `mods/names/` | Draws nothing. It gives the spaces and tabs the app takes in from herdr-core, for agents started while the app was closed, the names ocnus gave them. See [Writing the card up](#writing-the-card-up). |
| `layouts/default.json` | Herdr's own layout with ocnus's panels: the Ocnus spaces panel, the `ocnus-spaces` mod, in place of Herdr's own list of spaces; the layout dropdown, the Cards and Steps panels, the Step counts section, the Usage section, the Memory mod and the CPU mod in the sidebar, with the Step counts right above Usage, Usage above Memory and CPU, and Memory right above CPU; and the settings button beside the tabs. Herdr's Agents section, its `agents` mod, is not on it. The tab bar is a row of Herdr's `tabs`, `agent-settings` and `names`, in a block 1px wide, since a mod runs only while a layout places it. |
| `layouts/vibe.json` | Three columns side by side, each the window's full height, for steering every agent without reading code. The left one is the sidebar, 268px wide as `default`'s is: Herdr's brand, the layout dropdown, the Ocnus spaces panel and, at its bottom, the Step counts section, the Usage section, the Memory mod and the CPU mod, stacked in that order with nothing between them. The middle one is the card list, the `card-list` mod, which fills its place there (see [The card list](#the-card-list)), above the place for Brainstorm (LAB-240), and the right one is the place for Needs you (LAB-238), which turns into the opened agent (LAB-239). Those two places are still empty: each is a column with nothing in it, which its card swaps for the mod's block, so the layout names no mod that is not installed. It shows no files, diffs or split terminals: it has no Files panel, no Changes panel, no tab bar and no block for a tab's terminals, shown or hidden, so code is only in the pull requests. It has no settings button and no footer either: the settings button is on `default`, and Herdr's Settings still opens by its key. The `names` mod is beside the brand, in a block 1px wide. `layouts/vibe.svg`, beside it, is its picture in Herdr's Settings: `ocnus install` and `ocnus update` link it, and `ocnus status` lists it, as they do a layout. |
| `spaces/template/` | The starting `SPACE.md` for every new space. |

The skills are in [../skills/](../skills/), outside this folder. They are
linked into `~/.claude/skills` (`CLAUDE_CONFIG_DIR` picks another `~/.claude`)
by the same `ocnus install` and `ocnus update`. So are the phase
profiles in [../agents/](../agents/), into `~/.claude/agents`: the ones
`task new` and `task build` start `claude` with.

## How it works

Herdr reads its whole interface from files in `~/.config/herdr-app`. This repo
holds the mods and the layouts we own, and each machine symlinks them into that
folder. The linked files are the tracked files, so a `git pull` is all it
takes to update a machine.

Per-machine things stay out of the repo: the Herdr account, `settings.json`,
`keys.json`, and which layout is showing.

## Set up a clean machine

1. Install Herdr:

   ```sh
   curl -fsSL https://releases.herdr.dev/app/install.sh | sh
   ```

   This installs the Herdr app, herdr-core (which runs the terminals, and so
   is the host of the agent in each tab), and the `herdr-app` and `hc`
   commands in `~/.local/bin`.

   Put that folder on your `PATH` if it is not there yet; the installer says
   when it is not. ocnus finds both commands in it either way, but these
   docs have you run `hc` yourself, such as `hc server start`. With zsh, the
   shell macOS starts:

   ```sh
   echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
   ```

   With bash, add the same line to `~/.bashrc` instead. Then open a new
   terminal, where `which hc herdr-app` prints both.

2. Open Herdr once and sign in, now or after the next two steps. The first
   start creates `~/.config/herdr-app` and fills it with Herdr's own mods
   and layouts. ocnus links its own mods and layouts into that folder, so
   they wait until it is there.

3. Install ocnus (needs Node):

   ```sh
   npm install -g @johngaynor/ocnus
   ```

4. Run the installer:

   ```sh
   ocnus install
   ```

   It links every mod and layout into Herdr, every skill into
   `~/.claude/skills` and both phase profiles into `~/.claude/agents`, and
   refreshes Herdr if the app is open. It also makes
   `~/.config/ocnus/settings.json`, the model and effort each of the four
   profiles runs on, with every profile on Opus at `xhigh` effort (see
   [Agent settings](#agent-settings)). It is safe to re-run, and it never
   replaces a real file or someone else's link that is already there, or a
   settings file that is there.

   The app does not have to be open. With it closed, Herdr reads the links
   when it starts. Before Herdr has been opened, `install` does all of this
   but the mods and layouts, makes nothing in `~/.config/herdr-app`, and says
   so on a line of its own:

   ```
     waiting  mods and layouts: Herdr has not been opened yet. Open it once, then run: ocnus update
   ```

   Once Herdr has been opened, `ocnus update` links them.

5. Switch Herdr to the `default` layout, which holds ocnus's panels:
   press `ctrl-shift-l` until it shows. Herdr starts on its own layout, which
   has no Layout dropdown; on `default` the dropdown is at the top of the
   sidebar. It lists `vibe` too, ocnus's other layout, which shows no files,
   diffs or split terminals (see [What's here](#whats-here)). `vibe` has the
   dropdown in the same place: pick `default` there to come back.

## Keeping a machine up to date

```sh
ocnus update
```

This reinstalls the latest ocnus through npm, links any mod, layout, skill
or phase profile that is new, removes links to ones that were deleted or
renamed, makes the settings file if it is missing, writes the dev profiles'
subagents again on a clone (see [Agent settings](#agent-settings)), writes
and loads again the launchd agent that wakes ocnus's watch on the merges
when it has changed (see [Hand-offs](#hand-offs)), and
refreshes Herdr so it re-reads everything, when the app is open. As
`install` does, it leaves the mods and layouts waiting before Herdr has been
opened, and links them with the app open or closed once it has.

- **Check a machine:** `ocnus status` first says whether herdr-core,
  which runs each agent's terminal, is running. It asks herdr-core alone,
  never the app, so the app being closed is in order:

  | It says | When | Its exit code |
  |---|---|---|
  | `herdr-core running` | herdr-core answers. | not changed |
  | `herdr-core not running; ocnus starts it when a task needs it` | herdr-core does not answer. `task new` and `task start` start it. | not changed |
  | `problem`, that Herdr is not installed, with the line that installs it | `herdr-app` or `hc` is neither on your `PATH` nor in `~/.local/bin`. | non-zero |

  Then it lists each mod, layout, skill and phase profile and whether it is
  linked, and on a clone each dev profile's subagent and whether it is
  written. Before Herdr has been opened, each mod and layout is `waiting`,
  which is in order too, and a line says to open Herdr once, then run
  `ocnus update`. A settings file that is not valid settings is a
  problem it names. After the spaces, under
  `Watch on the merges: ocnus-merges, in herdr-core`, it shows
  ocnus's watch on the merges (see [Hand-offs](#hand-offs)), from the
  files it leaves and the hand-offs, and the launchd agent that brings it
  back after a restart. It never starts either one: it runs no terminal,
  starts no herdr-core and loads nothing into launchd. A card waits when its
  latest hand-off is the `pr` step's question.

  | It says | When | Its exit code |
  |---|---|---|
  | `watch`, `running`, how long ago its last pass began, and how many cards wait on their merge | herdr-core runs, and the watch began a pass in the last 3 minutes (`merges/.alive`). | not changed |
  | `watch`, `not running`, and that no card waits on its merge | No card waits, so nothing needs it but the half-hourly catch-up, which the launchd agent starts it for. | not changed |
  | `problem`, that the watch is not running, or has not begun a pass for how long, with how many cards wait, and to run `ocnus update` | Cards wait, herdr-core runs, and the watch has not begun a pass in the last 3 minutes. `update` wakes it. | non-zero |
  | `problem`, as above, saying that herdr-core is not running and to start it with `hc server start`, then run `ocnus update` | Cards wait, and herdr-core is not running. An update never starts it. With Herdr not installed, it says to install it instead. | non-zero |
  | `problem`, that `gh` needs signing in, with `gh`'s words, and to run `gh auth login` | Cards wait, and the watch's last pass, in the last 3 minutes, found `gh` signed out or its token refused (`merges/.gh`). | non-zero |
  | `note`, that the last pass could not ask GitHub, with `gh`'s words | Cards wait, and the watch's last pass, in the last 3 minutes, could not ask GitHub for another reason, such as the network. It asks again each minute. | not changed |
  | `launchd`, `written`, and the launchd agent's file | `~/Library/LaunchAgents/com.johngaynor.ocnus.merges.plist` is what `install` and `update` would write, given the `PATH` it has: `status` may run with another `PATH` than `update` did. | not changed |
  | `problem`, that the launchd agent is missing or out of date, and to run `ocnus update` | The file is not there, or differs in anything but its `PATH`, such as naming another `ocnus`. | non-zero |
  | `note`, that `launchctl` is not on this machine | The machine has no launchd, so the watch comes back after a restart only when a command wakes it. | not changed |

  Then it checks your Linear key (see
  [Seeing a space's cards](#seeing-a-spaces-cards)), by asking Linear whose
  it is, and says where the key is set and one of these:

  | It says | When | Its exit code |
  |---|---|---|
  | `works`, and whose the key is | Linear knows the key. | not changed |
  | `note`, that no Linear key is saved | Neither the env file nor your environment holds one. `task ls` and the Cards panel need one, and so does `task start` unless it is given the card's type and title; save one with `ocnus linear key`. Nothing is asked of Linear. | not changed |
  | `problem`, that Linear rejected the key | Linear does not know the key, or `LINEAR_API_KEY` does not hold a key at all. Make a new key in Linear and save it with `ocnus linear key`. | non-zero |
  | `note`, that the key was not checked, and why | Linear is out of reach, something between this machine and Linear answered for it, or `curl` or `jq` is not installed. It says nothing of the key, which may still work. Linear gets the 20 seconds every Linear command waits for it. | not changed |

  When the key works, a second line under it says whether the key can change
  cards. It is asked by a change to a card that cannot exist, which changes
  nothing: Linear refuses it to a key without Write permission, and tells a
  key with it that there is no such card. Nothing is asked about writing for
  any other key.

  | It says | When | Its exit code |
  |---|---|---|
  | `writes`, that the key can change cards | Linear said there is no such card. | not changed |
  | `problem`, that the key can read cards but not change them | Linear refused the change for want of Write permission. `task ls`, the Cards panel and `linear read` work, but `linear type`, `linear section`, `linear slices`, `linear block` and `linear move` fail, and the card skills fall back to the agent's own Linear tools. Make a key with Write permission in Linear and save it with `ocnus linear key`. | non-zero |
  | `note`, that this was not checked, and why | Linear went out of reach, something between this machine and Linear answered for it, or Linear's answer said neither. It does not say the key cannot change cards. | not changed |

  The key itself is never shown.

  Last, it says which account the agents `task new` and `task build` start
  run on, and whether an Anthropic API key is saved (see [Billing](#billing)),
  under `Billing:` and the settings file's path:

  | It says | When | Its exit code |
  |---|---|---|
  | `mode`, `subscription` or `api`, and what the agents run on | The settings file can be read. From one that cannot, a problem of its own, nothing is said of billing. | not changed |
  | `key`, that an Anthropic API key is saved, and in which file | One is saved in the env file. | not changed |
  | `key`, that none is saved, and the subscription needs none | None is saved, and billing is on the subscription. | not changed |
  | `problem`, that none is saved, so `task new` and `task build` stop before an agent starts | None is saved, and billing is on `api`. Save one with `ocnus billing key`, or go back with `ocnus billing subscription`. An `ANTHROPIC_API_KEY` you export is not a saved key. | non-zero |

  The Anthropic key is never shown either, and is not checked with Anthropic.
- **Remove one from a machine:** delete its link in `~/.config/herdr-app/mods`
  or `layouts`. The next `ocnus update` will link it again, so remove it
  from the repo to drop it everywhere.
- **A folder left behind on a clone:** a mod is linked only while its folder
  has a `mod.json`, and a skill only while its folder has a `SKILL.md`; a
  folder without one is not linked, and `ocnus status` does not list it.
  When a mod is renamed or removed upstream, `git pull` can leave its folder
  behind, holding only the `jsconfig.json` and `gpui-kit.d.ts` that
  `herdr-app check` writes and git ignores. `ocnus update` removes that
  mod's link and says so, and leaves the folder, which you can delete by
  hand. A machine installed through npm never has one, since npm replaces
  the whole package.
- **Herdr updates itself:** it replaces its own shipped mods and layouts on
  every start and leaves ours alone, because ours have different names. That
  is why the Ocnus spaces panel is the `ocnus-spaces` mod: `spaces` is
  Herdr's own, a real folder in `~/.config/herdr-app/mods`, which
  `ocnus update` leaves as it is.
- **Something broke the window:** `ctrl-alt-shift-escape` always returns Herdr
  to its own `main` layout.

## Spaces

A space is a group of repos that opens in Herdr as one space, the word Herdr
uses for it too. Only the template is in this repo. Your own spaces are in
`~/.config/ocnus/spaces` (`OCNUS_HOME` picks another
`~/.config/ocnus`), one folder each:

| In a space's folder | What it is |
|---|---|
| `SPACE.md` | What the space is and what belongs in each repo. You write this. |
| `repos` | One repo path per line. `ocnus space add` writes it; you can edit it. |
| `teams` | The keys of the space's Linear teams, one per line, `#` for comments. `ocnus space team` writes it; you can edit it. See [Seeing a space's cards](#seeing-a-spaces-cards). |
| `links/` | Generated: a link to each repo, named after its folder. |
| `tasks/` | One folder per task, holding a worktree of each repo. See [Tasks](#tasks). |
| `CLAUDE.md`, `AGENTS.md` | Generated: links to `SPACE.md`, so an agent started in the space reads it. |

A machine set up before keeps `~/.config/ocnus/projects` and `PROJECT.md`.
While it has no `spaces` folder, ocnus finds its spaces there, makes a
new one there too and moves nothing. Each of those spaces has its doc under
that name, and its `CLAUDE.md` and `AGENTS.md` link to it.

- **Make one:** `ocnus space new <name>`, then
  `ocnus space add <name> <path>` for each repo. The repo must already
  be cloned on this machine. Paths after the name add those repos as the
  space is made: `ocnus space new <name> <path>...`. Every one is
  checked first, and a path that is not a repo stops it with nothing made.
- **Make one in Herdr:** click the `+` at the top of the Ocnus spaces
  panel (on the `default` and `vibe` layouts) and choose a repo's folder.
  The New space dialog suggests a name from the folder, lists the repo, and
  can add more. Create makes the space with `ocnus space new` and shows it;
  whatever the command refuses (a name in use, a folder that is not a repo)
  is shown in the dialog.
- **Open it:** `ocnus space open <name>` rebuilds the links and shows
  the space in Herdr, making Herdr's space for it if it is not open. Herdr's
  space has the space's folder as its folder. A Herdr space with that folder
  is the space's; failing that, so is the one holding a terminal that
  herdr-core labels `ocnus.space=<name>`, as the app's space for agents
  started while it was closed does (see
  [Writing the card up](#writing-the-card-up)), so the space does not get a
  second one. That second look needs `jq`. The app has to be open: with it
  closed, `space open` says to open Herdr and run it again, and changes
  nothing, not even the links.
- **List them:** `ocnus space ls`. `--json` prints the same list as
  JSON, under the key `spaces`, with each space's folder; the Ocnus
  spaces, Cards and Steps panels read it.
- **Check them:** `ocnus status` reports a repo that has moved or gone,
  and a `SPACE.md` that is still the template. Delete the template's first
  line once you have filled it in.
- **Remove a repo:** delete its line from `repos`; the next `open` drops its
  link. To remove a space, close it in Herdr and delete its folder.
- **The linked repos are shared.** A repo in two spaces is the same clone
  in both, so switching branches in one changes it in the other.

## Tasks

A task is one piece of work in a space, usually a Linear card. Two
commands make it, in this order: `task new`, then `task start`, which the
write-up phase runs for you as soon as you approve the card. `task start`
holds a card that a card not done yet blocks (see
[Starting the work](#starting-the-work)), and ocnus's watch starts it once
that card is done (see [The chain](#the-chain)).
Two more, `task handoff` and `task log`, record and show how each step ended.
`task ls` lists the cards there are to start.

### Seeing a space's cards

```sh
ocnus task ls <space> [--json]
```

- **It lists the open cards of the space's Linear teams**, under their
  statuses, in the order Linear shows the statuses. Open means not done, not
  cancelled and not a duplicate, so a card In Progress or In Review is listed.
  Each card is its ID and its title, and under each status the card changed
  last comes first. A status with no cards is listed with a count of 0.
- **It asks Linear itself, with no agent running.** That needs two things, each
  set once:

  | Set once | With | What it is |
  |---|---|---|
  | Your Linear API key | `ocnus linear key` | Make the key in Linear, under Settings, Account, Security & access, Personal API keys. Read permission is enough to list cards and to read one with `ocnus linear read`; the card skills' writes need Write too (see [Writing the card up](#writing-the-card-up)), and so do the card's moves (see [Starting the work](#starting-the-work)). The command asks for it without showing it, checks it with Linear, and saves it. It also checks whether the key can change cards, as `ocnus status` does: a key that cannot is still saved, and a note after it says so, and that a key with Write permission fixes it. A note says too when that could not be checked. |
  | The space's teams | `ocnus space team <space> <team>...` | A team's key is what its cards' IDs start with: `ABC` for `ABC-122`. A space can name several teams, and several spaces can name the same team. With no team given, the command prints the ones that are set. |

- **The key is one of ocnus's variables, `LINEAR_API_KEY`.** `linear key`
  writes it as a line of ocnus's env file, `~/.config/ocnus/.env`,
  which only you can read. A key you export in your shell works too, and wins
  over the file. See [ocnus's variables](#ocnuss-variables).
- **The key is never shown.** It is handed to `curl` on its stdin, never as an
  argument, and no message prints it. To take it off the machine, delete its
  line from the env file.
- **`ocnus status` checks the key** each time it runs, by asking Linear
  whose it is. It says when the key works, when none is saved, when Linear
  rejects it, and when it could not be checked. For a key that works, it also
  checks whether the key can change cards, with a change that changes
  nothing. A rejected key and a key that cannot change cards make it exit
  non-zero. See
  [Keeping a machine up to date](#keeping-a-machine-up-to-date).
- **When it cannot list, it says which thing is wrong:** no key saved, a key
  Linear rejects, Linear out of reach, something between this machine and
  Linear answering for it (a proxy's or a firewall's page), a space with no
  team, a `teams` file it cannot read, a line of that file that is not a team
  key, or a team key Linear does not have.
- **The `teams` file can be edited by hand.** Keys may be in lower case, a `#`
  starts a comment, and blank lines and white space are skipped. A line that is
  still not a team key is named in the message.
- **A list it cannot fetch whole is not printed.** If Linear says it has more
  cards but not where they start, the command fails rather than list part of
  them. A card that comes on two pages is listed once, and a card in a status
  Linear did not name up front is listed under that status.
- **In the plain list, control characters in titles become spaces**, so a title
  cannot start what looks like another card or send escape sequences to your
  terminal. `--json` keeps the text as Linear gave it.
- **Your `~/.curlrc` is not read**, so a line there such as `--fail` cannot
  change what ocnus reads back. A proxy set in the environment, such as
  `HTTPS_PROXY`, is still used.
- **`--json` prints the list as one line for programs**: the space, under the
  key `space`, its teams, and each status with its `name`, its `type`
  (`triage`, `backlog`, `unstarted` or `started`) and its `cards`. Each card
  has an `id`, a `title` and a `url`, and then where it stands, which the
  plain list does not show:

  | Key | What it is |
  |---|---|
  | `parent` | The card it is a sub-issue of, as `{"id", "title", "subIssues", "done"}`, or `null` for a card with none. The parent is named whatever its status and its team: one that is done or canceled, or in a team the space does not list, is not in the list itself, and is still named here. `subIssues` is how many sub-issues the parent has, and `done` is how many of them are done. Every sub-issue counts towards `subIssues`, whatever its status and its team, a canceled one too. Only one in a completed status counts towards `done`, which is where a card is once its pull requests have merged. |
  | `place` | Where the card comes among its parent's sub-issues, from 1, in the order they were made. That is the order `ocnus linear read` lists a card's sub-issues in, so the place agrees with the `slice N of M` a brief gives. It is `null` for a card with no parent, and for one that Linear's answer about the sub-issues no longer has, as when its parent changed while the list was read. With the parent's counts, a card can be shown as `place`/`subIssues`, and its parent as `done`/`subIssues` merged. |
  | `blockedBy` | The cards that block it, each with its `id`, its `title` and its `status`, which is the `name` and the `type` of the status it is in: `[{"id", "title", "status": {"name", "type"}}]`, the form `linear read --json` gives them in. A blocker is listed done or not, and whatever team it is in. A card that is only related to it is not a blocker. A card nothing blocks has an empty list. |
  | `held` | `true` when the card is in a not-started status, such as Todo, and a card that blocks it, or that blocks its parent, is not done. That is when `task start` holds a card (see [Starting the work](#starting-the-work)): a blocker that is canceled holds it, and one that is done does not. A card in any other status is never held, whatever blocks it. |
  | `waitsOn` | For a card that is held, the blockers that are not done, its own and then its parent's, each once, in the form of `blockedBy`. Empty for a card that is not held. |
  | `blockersCut` | `true` when the card may have blockers that were not read, so that `blockedBy` and `waitsOn` may not be all of them and `held` goes by the ones that were read. That is so when Linear has more than 20 relations from other cards to the card, or to the parent of a card in a not-started status, or when Linear's answer left the card or that parent out. |

  To say this, `--json` asks Linear up to two more questions after the
  list, each only when the list has something to ask about. The first is for
  the sub-issues of every parent the cards name, all in one question. It is
  read page by page to the last sub-issue, so a place or a count never stops
  short. The second is for the blockers of the cards that another card is
  related to, and of the parents of the cards in a not-started status, 50
  cards at a time. When either fails, or cannot be read to its end, the
  command fails rather than print a list without it. When it fails it prints
  nothing on stdout.
- **Two teams' cards share a group when their statuses have the same name and
  the same type**, such as a Backlog of type `backlog` in each. A status only
  one team has is a group of its own, and so is one whose name another team
  gives to a status of another type.
- **It needs `curl` and `jq`**, and says which is missing.

### Writing the card up

```sh
ocnus task new <space> <card>
```

- **The card is its ID**, like `ABC-122`. Upper or lower case both work.
- **It opens a tab named after the card** in the space, in the space's
  folder, and starts an agent in it for the write-up phase. The
  harness is `claude`; `OCNUS_HARNESS` picks another command.
- **The Herdr app does not have to be open.** The tab is a terminal in
  herdr-core, which runs it whether or not the app's window is open:
  - **With the app open**, the app opens the tab, as it always has.
  - **With the app closed**, `task new` starts the terminal in herdr-core
    itself, with `hc run --bg --keep --no-parent`, in the space's folder,
    and prints its address and `hc attach <address>`, which shows it in the
    terminal you run that in. Its command is the one a tab the app opens
    has: your login shell (`$SHELL`, else `/bin/sh`) runs the agent, then
    takes its place, so the terminal is left with a shell when the agent
    ends. `--no-parent` keeps the agent running when the terminal you ran
    `task new` in is closed.
  - **Opening the app shows it as a tab**, since the terminal carries
    Herdr's own labels, `herdr.space=<id>` and `herdr.tab=<id>`. The space's
    id is the one a terminal of the space already has: first one labelled
    `ocnus.space=<space>`, then one whose folder is in the space's
    folder, as the app's own tabs there are. A space with neither gets a new
    id, which the app shows as a new space. The tab's id is always new.
    Finding the space's id needs `jq`; without it, the id is new.
  - **The `names` mod names them**, once the app has taken them in. The app
    calls a space or tab it makes of an id it does not know by its own names:
    a space after where its first terminal is, a tab after its place. The
    mod renames such a tab to its terminal's `ocnus.tab` label, the
    card, and such a space to its `ocnus.space` label, the space's name.
    It renames only a space or tab nobody has named, so a name you give
    stays, and asks for each name once while it runs, so one you give
    Herdr's own name again keeps it. It runs while a layout places it, and
    both of ocnus's layouts do: `default` in the tab bar, and `vibe` beside
    the brand at the top of the sidebar. The Cards panel finds a
    card's tab in the Herdr space whose folder is the space's, as it always
    has.
  - **Closing or quitting the app stops no agent.** herdr-core keeps the
    terminal running, and opening the app again shows the tab again, in the
    same space.
- **Each agent's terminal is labelled**, however it was opened:
  `ocnus.space=<space>`, `ocnus.card=<card>` and
  `ocnus.tab=<card>`, the tab's name. `hc ls --label
  ocnus.space=<space>` lists a space's agents. When the app opens the tab
  and its terminal cannot be labelled, a note says so, and the agent runs as
  it is.
- **herdr-core is started when it is not running**, with `hc server start`,
  and `task new` says so and goes on. It starts without the variables of a
  Claude Code session that `task new` was run from (see
  [ocnus's variables](#ocnuss-variables)). When Herdr is not
  installed, which is `herdr-app` or `hc` not found, it stops with Herdr's
  install line. When herdr-core does not start, it stops with what `hc` said,
  and says to run `hc server start`. Either way it stops before anything is
  opened.
- **`claude` starts with the write-up phase profile**,
  [../agents/ocnus-write-up.md](../agents/ocnus-write-up.md), linked
  into `~/.claude/agents`, on the `write-up` profile's model and effort:
  `env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN claude
  --agent=ocnus-write-up --strict-mcp-config
  --mcp-config=<repo>/agents/linear-mcp.json --model=opus --effort=xhigh`.
  `env` keeps the two variables out, so the agent runs on your Claude
  subscription (see [ocnus's variables](#ocnuss-variables)), and
  `--settings=` with a `statusLine` comes after `--effort=`, which saves
  the subscription's usage limits for the Usage section and records what
  the agent's session uses as the card's (see
  [The Usage section](#the-usage-section)). With billing on `api`, that
  `--settings=` holds an `apiKeyHelper` too, and the agent runs on the
  Anthropic API key you saved (see [Billing](#billing)).
  The profile gives the session only the tools the write-up phase uses, the
  MCP config gives it Linear's server alone, whatever your own sessions have,
  and the model and effort are the ones `~/.config/ocnus/settings.json`
  names for the `write-up` profile, which beat your own Claude Code settings
  (see [Agent settings](#agent-settings)). Claude Code asks once to sign in to
  Linear as `linear-server` on a machine where it is not signed in under that
  name. Another harness starts as it is, with no profile, model or effort.
- **The space's folder is trusted first.** Claude Code asks "do you trust this
  folder?" the first time it starts somewhere, which would leave the agent
  waiting. So `space new`, and `task new` before it opens the tab, mark the
  space's folder as trusted in Claude Code's own file (`~/.claude.json`).
  Only a space folder ocnus made is marked: never a repo, and not a
  space folder you linked in from somewhere else. Where it cannot be done
  (no `jq`, or Claude Code has never run on the machine), ocnus says so
  and Claude Code asks once.
- **The agent's first message** is [prompts/task-new.md](../prompts/task-new.md)
  with the card and space filled in. It tells the agent to start with
  `sdlc-define` and follow each skill's handoff block to the next
  (`sdlc-plan`, then `sdlc-breakdown`), in that one session, and to wait for
  your approval at the end, then start the build phase.
  With the breakdown approval off, it tells the agent that `sdlc-breakdown`
  approves a card it has no doubt about by itself, and that the agent then
  runs `task start` as for your approval (see
  [The breakdown approval](#the-breakdown-approval)). Edit that file to change
  what the agent is told.
- **Breakdown records the cards a card waits on.** `sdlc-breakdown` looks
  for every other card that the card, or one of its slices, needs merged
  first: in the card's description, Specification and Plan, and among the
  open cards of the space's teams (`task ls`), a slice of another card too.
  The Breakdown names them under the slice they block, or below a card of
  one piece; one the whole card needs goes on its first slice. It also
  looks for cards already approved and not started, in Todo, that need this
  card's work first, and the summary you approve from names both kinds.
  Nothing is recorded before you approve. Once you do, before the approval
  is recorded and `task start` runs, it records each with
  `ocnus linear block` (see the table below): the card's own blockers on
  the card, or on the slice they block, and this card, or its first slice
  that the other card needs, as a blocker of each card in Todo that needs
  it. Since `task start` holds a card while a card that blocks it is not
  done, that keeps the work in the order it needs. `ocnus linear read`
  shows a card's blockers, and the cards it blocks.
- **Your approval moves the card.** Once you approve it, and its sub-issues
  exist when it was sliced, the agent records the approval, and recording it
  moves the card in Linear to its team's first not-started status (Todo in
  Lab, Ready for Dev in PHY), and each of its sub-issues with it, by its own
  team's statuses (see [Hand-offs](#hand-offs)). A card already further
  along, done or canceled stays where it is. When a card cannot be moved, the
  approval is still recorded, and the agent tells you which card, and why.
  With the breakdown approval off, an approval the setting gave, on a card
  the agent has no doubt about, moves the card the same way, and its summary
  says that the setting gave it.
- **Your approval starts the build phase.** The approval asks `approve`,
  `change breakdown`, `change plan` or `change specification`. Once you
  approve, the agent records the approval and runs `ocnus task start` itself
  (see [Starting the work](#starting-the-work)), and the task's new tab
  opens, in the Herdr app, or in herdr-core while the app is closed, as when
  you run it yourself. For a card that was sliced, it starts the first
  sub-issue that is not already started, done or canceled. No approval holds
  the build phase back: a card you want to hold, leave unapproved, and it
  stays in Backlog. A card that another card blocks needs no holding back,
  since `task start` holds it by itself, making nothing and leaving it in
  Todo, until every card that blocks it, or the card it was sliced from, is
  done; the agent tells you which cards it named, and ocnus's watch starts
  the card once they are (see [The chain](#the-chain)). The agent passes on what `task start` says still needs you,
  such as a repo Claude Code will ask about trusting. When `task start` stops,
  the agent does not run it again: it tells you what it said and what to run
  once that is fixed. A started task adds a `start` row under the card it
  started, which for a sliced card is the sub-issue, so it is in that
  sub-issue's log. With the breakdown approval off, the agent asks you
  nothing on a card it has no doubt about: the setting's approval starts the
  card as yours does, so it runs `task start` itself. A card it has a doubt
  about still waits for your answer.
- **The write-up session is put away once the build phase starts.** The
  approval itself closes nothing. Once `task start` has opened the build tab,
  the write-up agent's session ends when its turn does, and its tab closes
  (see [Putting the write-up away](#putting-the-write-up-away)). So the
  agent passes on what `task start` said in the turn that ran it, and asks
  nothing after. When `task start` holds the card, the session is put away
  the same way, since the watch opens a new build tab once it starts the
  card. When `task start` stops, it stays open, and the agent says what to
  run next.
- **It makes no branch, worktree or task folder.** The card has no type until
  the agent has defined it, and the type is the start of the branch name.
- **It checks first.** An unknown space, something that is not a card ID,
  Herdr not installed, herdr-core not running and not starting (see above),
  no harness on your `PATH`, the skills not linked into
  `~/.claude/skills`, or, for `claude`, the write-up phase profile not linked
  into `~/.claude/agents` stops it before anything is opened. Run
  `ocnus update` to link them. So does a settings file that is not valid
  settings, for `claude`, saying what in it is wrong.
- **With a Linear key saved, it checks that Linear has the card**, so a
  mistyped ID stops it before an agent starts. It looks the card up by its
  team's key and number, so it does not check that the card is one of the
  space's teams. Only a definite no stops it: with no key saved, Linear is
  not asked, and when Linear cannot be asked (the network, a rejected key, no
  `curl` or `jq`), the card starts as before, with a note saying why.
- **The skills read and write the card through ocnus.** The agent reads
  the card with one ocnus command, and sets the type, writes each section,
  makes a sliced card's sub-issues and records the cards that block a card
  with four more, so the read and the writes go the same way on every run. A
  sixth, which `sdlc-pr` runs once its pull requests are open, moves the
  card (see [Hand-offs](#hand-offs)). The agent's own Linear tools are for
  when ocnus cannot read or write the card, and for other reads, such as a
  related card:

  | Command | What it does |
  |---|---|
  | `ocnus linear read <card> [--json]` | Prints the card whole: its ID and title, then its status, labels and parent, a line for each card that blocks it, `Blocked by: <ID>  <status>  <title>`, and for each card it blocks, `Blocks: <ID>  <status>  <title>`, done or not, then its Linear project (each when it has one) and URL, the description with its sections as written, each comment with who wrote it and when, oldest first, and each sub-issue with its ID, status and title, oldest first, in the order they were made, which is the order `linear slices` makes a card's slices in. A comment an app made is the app's. Control characters become spaces, as in `task ls`, but the description and the comments keep their line breaks. `--json` prints the same as one line for programs such as a mod, with the text as Linear gave it: `{"id", "title", "url", "status": {"name", "type"}, "type", "labels", "parent": {"id", "title"}, "blockedBy": [{"id", "title", "status": {"name", "type"}}], "blocks": [{"id", "title", "status": {"name", "type"}}], "project": {"name"}, "description", "comments": [{"author", "createdAt", "body"}], "subIssues": [{"id", "title", "status": {"name", "type"}}]}`. `type` is the card's label in the `Type` group, `labels` the names of all its labels, and `type`, `parent` and the Linear project are `null` when the card has none. `blockedBy` and `blocks` come from the card's relations of the kind blocks alone, so a card only related to another is in neither. A card with more than 100 comments, 50 sub-issues, 100 labels, or 50 relations to other cards or from them, is not printed, since what was read would pass for the whole: the command says so and exits non-zero. When it fails it prints nothing on stdout. It needs only Read permission. |
  | `ocnus linear type <card> <feat\|fix\|chore>` | Sets the card's type: its one label in the `Type` label group, the team's or else the workspace's. Any other type comes off; the card's other labels are never touched. A missing label is refused, never made. |
  | `ocnus linear section <card> <Specification\|Plan\|Breakdown\|Review> [--replace]` | Adds the section, its body on stdin, below the description. Specification, Plan and Review are folded away, in the form Linear keeps them in, `+++ ## <name>` … `+++` (one written as `>>>` is read the same); the Breakdown is left open, because you read it to approve the card. The Review, which the review step writes, comes after the Breakdown, and each later round puts its own in the last one's place with `--replace`. A section of that name already there is refused, unless `--replace` puts the new one in its place; `--replace` with none there is refused too. A body is refused when a line in it would end the section early or start a second one: a fold line, and in the Breakdown a `#` or `##` heading. A line inside a fenced code block is never taken for a section. |
  | `ocnus linear slices <card>` | Makes the card's slices, given on stdin, as its sub-issues, in order: for each slice a line `<n>. <name>`, and its description indented below it. Each is made in the card's team, with the name as its title, the description, and the card's type, its one label in the `Type` group; each but the first is marked as blocked by the slice before it. It prints a line for each slice, `Slice <n> of <total>: <ID> <name>`, saying whether it was made or was there already. A slice is there already when the card has a sub-issue with its name as its title, exactly: it is left as it is, and only its blocker is added when it lacks one. So a run that stopped partway, which says what it made and why it stopped, is finished by running it again with the same slices, and no slice is made twice. Any other sub-issue of the card is named, and left alone. It makes nothing when the slices are fewer than two, numbered out of order, of one name twice or without a description, or when the card has no type or more than one, is itself a sub-issue, has more than 50 sub-issues, or has two sub-issues of one slice's name. |
  | `ocnus linear block <card> <blocker>...` | Records in Linear that each blocker given blocks the card: a relation of the kind blocks, from the blocker to the card, as `linear slices` makes between slices. Every card is read first, so an ID Linear does not have records nothing. A blocker the card has already is skipped, one given twice is recorded once, and nothing is ever removed. It prints a line for each blocker, `<card> is now blocked by <blocker>` or `<card> is blocked by <blocker> already`. A run that stopped partway says what it recorded and why it stopped, and is finished by running it again with the same cards. It records nothing when a card ID is not one, or when a blocker is the card itself. `sdlc-breakdown` runs it once the card is approved, for the cards a card or its slices depend on, and for a card in Todo that needs this one first. |
  | `ocnus linear move <card> <approved\|started\|review\|done>` | Moves the card forward to its team's first not-started status (Todo in Lab, Ready for Dev in PHY), its first started status (In Progress), its last started one (In Review), or its first completed one (Done), picked by its kind and its place in the team's order, not by its name. `approved` moves each of the card's sub-issues after it the same way, by its own team's statuses, and is the move your approval makes. For a slice, `started` and `done` move the card it was sliced from after it the same way: `started` as `task start` does, and `done` as the merge does, only once the slice is closed and every other sub-issue of that card is closed too, done, canceled or a duplicate. While any is open the parent stays where it is, and the command names the open ones, as `ABC-100 stays in In Progress: 2 of its 3 slices are still open (ABC-123, ABC-124)`, and exits zero. A parent with more than 50 sub-issues is not moved, since one it did not read may be open, and neither is the parent of a slice that was not moved. In a team with one started status, `review` is that status. A card already there, further on, done or canceled stays where it is, and the command says so and exits zero. A move that cannot be made, such as with Linear out of reach or a key without Write permission, exits non-zero, saying which card was not moved and why; the other cards still move. |

  The five that write read back what Linear saved before they say they are
  done: one type, the one asked for; the section there once, and the text
  above it as it was; each slice made a sub-issue of the card, with the
  slice's name and the card's type, and each blocker added; each blocker
  `linear block` records, from the blocker to the card; the card in the
  status it was moved to. All five need your key to have Write permission.
  With no key saved, or a key Linear rejects, the skills read the card, and
  write the type and the sections, make the slices and record the blockers,
  with the agent's Linear tools instead, and say so in the hand-off's flags;
  the card is not moved then, and `sdlc-pr` says so. `sdlc-review` writes
  the Review with them, and `sdlc-breakdown` the Breakdown, the slices and
  the blockers, when Linear answers the write with an error too, as it does
  for a key without Write permission.

### The Cards panel

On the `default` layout, the Cards panel under the Ocnus spaces panel
shows the open cards of the space that is showing, each with a button that
writes the card up. Each card is under its status in Linear, which shows where
its work is: your approval moves a card and its sub-issues to Todo,
`task start` moves it to In Progress, opening its pull requests moves it to In
Review, and recording its merge moves it to Done, which takes it off the list
(see [Starting the work](#starting-the-work)). A sliced card follows its
slices: to In Progress when the first starts, and to Done once the last
has merged.

- **It shows what `task ls` lists**: the same statuses in the same order, each
  with its count, and the cards under them. A click on a status closes its
  group, and another opens it again. Which groups are closed is kept between
  starts of Herdr.
- **Start runs `ocnus task new <space> <card>`**, so the card's tab
  opens in the space with the agent running. One card starts at a
  time. The button reads Starting… until the command is done, and if the
  command fails, a notification shows what it said.
- **A card whose tab is open reads Open**, and a click shows that tab rather
  than starting the card a second time. A tab is the card's when it is named
  after the card's ID, as `task new` names it.
- **A card whose agent is stuck or has stopped has a mark**, a `!` before its
  button, with what `task log` says about the agent in its tooltip, such as
  agent waiting on a permission prompt (see [Hand-offs](#hand-offs)). So
  does a card whose pull requests wait on you while one is closed or in
  conflict with no agent running to wake, or while nothing is watching
  them, with what `task log` says, such as
  `acme/api#7 in conflict, no agent running`. The
  panel reads `ocnus task log <space> --json` after each read of the
  cards, every 6 seconds, and as soon as Herdr's tabs in the space change,
  so a change shows within 5 seconds while the window is visible. When
  `task log` cannot say, no card is marked.
- **When the cards cannot be listed, the panel shows why**, in the words of
  `task ls`: no Linear key saved, a space with no team, Linear out of reach.
  A Herdr space that is not one of ocnus's spaces says so.
- **It reads the cards again** when another space is shown, about once a
  minute while the window is visible, and when the refresh button above the
  list is clicked.
- **It works nothing out itself.** The space comes from
  `ocnus space ls --json`, the cards from
  `ocnus task ls <space> --json` and each card's agent from
  `ocnus task log <space> --json`, so the panel and the commands always
  agree. It needs what `task ls` needs: the Linear key and the
  space's teams.
- **On the sidebar's narrow rail**, each card shows as its number, and a click
  does what its button would. The number of a card whose agent is stuck or
  has stopped is in the mark's colour, and its tooltip says what `task log`
  says.

### The card list

On the `vibe` layout, the card list fills the top of the middle column,
above the place for Brainstorm. It shows the cards of the space that is
showing in two views, so that you can tell where each card stands, start
one and open its agent with a click, without looking for a tab or opening
Linear.

- **A toggle at its top picks the view**: Agents or Linear, each with how
  many cards it has, the running cards and the open ones. The list shows
  Agents until you click Linear, and a click on either side shows that
  view. Herdr starts it on Agents again. A list too long for its place
  scrolls there, and Brainstorm's place below it stays as it is.
- **Agents lists the cards that are running**, and no others, one row each
  however many tabs a card has. A card is running while a tab ocnus opened
  for it is open and the phase that tab is for is still going on: its
  write-up tab until the card is approved and its agent's turn there has
  ended, then its task's tab, from when `task start` records the start until
  its pull requests have merged. So when the build phase starts, the card's
  row goes on with the newer agent. A held card whose write-up tab is still
  open is not running once its agent's turn there has ended, and neither is
  a merged card whose tab has not closed yet, nor a card whose tab you closed
  while its step was under way. A card you start with `task new` is running
  as soon as its write-up tab is open.
- **Its rows come in order of need**: Stuck first, then Permission, Approve?
  and Asking together, then Merge?, then Working. Rows of the same need come
  in the order of their IDs, by number, so a row moves only when its status
  changes.
- **A row shows** the card's ID, its title and, under it, which sub-issue of
  which parent card it is, as `2/4 of LAB-30` and that card's title, or
  `no parent card`. Then a bar of seven boxes, one for each step, define,
  plan, breakdown, start, build, review and pr: the box of the step the card
  stands on, as `task log` has it, is in the colour of its status, the boxes
  before it are done, and the bar's tooltip names the step. Then its status,
  and how long it has been so, as `ocnus task log <space>` gives it, over
  the tokens the card's agents have used so far over all its steps, as
  `640k tok` or `1.2M tok` (see [Hand-offs](#hand-offs)). A card with no
  figures shows the time alone, never 0.
- **A status is the first of these that holds**, in its colour:

  | Status | Colour | The card |
  |---|---|---|
  | Stuck | Red | `task log` says its agent is stuck or has stopped: it hit an error, stopped without handing off or is not running, or a pull request of the card's is closed, in conflict or unwatched. A card whose step failed is Stuck too |
  | Permission | Amber | Its agent waits on a permission prompt in its tab |
  | Approve? | Amber | `sdlc-breakdown` asks you to approve the card |
  | Asking | Amber | It waits on you for anything else: a question its step asked, or its agent asking in its tab or waiting for a sign-in |
  | Merge? | Green or amber | Its pull requests wait on you to merge them: green once the card is ready to merge, as its dot in the Step counts section is, and amber until then |
  | Working | Blue | It is running, and none of those holds: its step is under way |

  Answering is Needs you's: a row only shows that a card is asking.
- **Linear lists every open card of the space's teams**, the cards
  `ocnus task ls <space>` lists, each under the row of its parent card,
  parents in the order of their IDs, the highest number first, and each
  sub-issue in its place, which its row starts with, as `2/4`. A parent has
  a row even when it is not running, when it is not open itself and when it
  is in another team. Its row shows only its ID, its title, its status when
  it is running, or `no agent`, and how many of its sub-issues have merged,
  as `1/4 merged`: no steps and no button. A sub-issue that is a parent too
  shows only as the head of its own sub-issues. Cards with no parent come
  last, under `No parent card`, the highest number first. A running card's
  row shows what its row in Agents shows, but for the line about its parent.
  Any other row is the first of these that fits:
  - **Not started**, with an empty bar and a Start button, for a card not
    approved yet: in Backlog, or another status before its team's first
    not-started one (a status of type `triage` or `backlog`).
  - **Held**, with its bar on start and each card it waits on, as
    `waits on LAB-9`, for a card `task ls` says is held (see
    [Starting the work](#starting-the-work)).
  - **Its bar and status as `task log` has them**, such as Stuck when its
    agent has stopped or Merge? when its pull requests wait on you, or, when
    no status holds, its status in Linear, such as Todo, in grey. A card
    that is not running is never Working.
- **Start runs `ocnus task new <space> <card>`**, as Start does in the
  Cards panel: one card starts at a time, the button reads Starting… until
  the command is done, and if it fails, a notification shows what it said.
  Once the card's tab is open, its row is a running one.
- **A row with no button is not one to start here**: a card that is
  approved or further on never has Start, and a parent's row has none.
  Starting again a card whose agent has stopped is for its tab, or for
  `task build --continue` (see [Starting the work](#starting-the-work)).
- **A click on a running card's row opens its agent**, in either view, a
  parent's row too: it sets Herdr's shared value `ocnus.open` to
  `{"space": "<space>", "card": "<card>"}`, which every mod can read. The
  opened agent (LAB-239) shows that card on the right side of `vibe`, and
  the row is marked for as long as the value names it. A row of a card that
  is not running has no click. Before the opened agent is installed, a
  click marks the row and does nothing more.
- **It updates on its own** while Herdr's window is visible, with no click
  or restart. It looks at Herdr's tabs in the space every 2 seconds, and
  reads `task log` again as soon as a tab opens, closes or is renamed, or
  one of its terminals reports another status, and every 6 seconds: an
  agent's change of state shows within 5 seconds, and a card's move to
  another step within 10, as in the Step counts section. It reads the cards
  of `task ls` again about once a minute, so a change in Linear, such as a
  new card, a merge or a blocker that is done, shows within about a minute,
  and at once when another space is shown.
- **One line stands in place of the rows** when the space that is showing is
  not an ocnus space, when the `ocnus` on the machine is too old to say
  which cards are running, when `task log` fails, in which case it is what
  `ocnus` said, with no card running, in Agents, and with no open card, in
  Linear. When the cards cannot be read from Linear, Linear says why in the
  words of `task ls`, such as no Linear key saved or Linear out of reach,
  and Agents still lists the running cards, each with its ID, its bar, its
  status and its time.
- **It works nothing out itself.** The space comes from
  `ocnus space ls --json`, the cards, with their parents, places and
  blockers, from `ocnus task ls <space> --json`, and where each card stands,
  whether it is running, its status, its colour and its place in the order
  of need, with its time and its tokens, from `ocnus task log <space> --json`
  (see [Hand-offs](#hand-offs)), joined by card ID. When `ocnus` is not on
  Herdr's `PATH`, it runs the copy the mod is linked from.

### Hand-offs

Each step of the write-up phase ends by handing off: which step it was, how it
ended (`done`, `needs-human` or `failed`) and what comes next. Breakdown, the
last of them, hands off `done` with `start` next once you approve the card,
or once the setting does, with the breakdown approval off (see below):
the next step is `ocnus task start`, which the agent runs as soon as the
card is approved. Recording that hand-off moves the card in Linear to its team's first not-started status (Todo
in Lab, Ready for Dev in PHY), and each of its sub-issues with it, by its own
team's statuses. What happened to each card is said on stderr; when one cannot
be moved, the hand-off is still recorded, the note names each card that was
not moved and why, and the agent tells you. Each card that was not moved is
added to the hand-off's flags too, after any the agent gave, so `task log`
shows it under the breakdown row, as `flags:`; an approval that moves every
card adds nothing. The build phase hands off too. The
build step, which the `sdlc-build` skill runs in a started task, hands off as
`build`, `done` only when the tests pass, with `review` next. So does the
review step after it, which the `sdlc-review` skill runs: it hands off as
`review`, `done` with `pr` next when every Done when item is met, or with
`build` next, naming each item that is not. Once it has sent the work back, it
asks you instead, as `needs-human`, whether to build again. So does the pr
step after that, which the `sdlc-pr` skill runs: it hands off as `pr`. Once
every pull request for the card is open, it moves the card in Linear to its
team's last started status (In Review) with
`ocnus linear move <card> review`; in a team with one started status the
card stays in it. When the card cannot be moved, it still goes on, and says
so, and why, in its hand-offs. With the pull requests open it waits as
`needs-human`, with their links, while you merge them, and runs no watch of
its own, so you don't have to tell it they have merged. A change you ask for
in the tab instead goes on the task's branch and into the same pull
requests, and it waits as `needs-human` again. Telling it they have merged
has it record your answer and wait as `needs-human` again, saying that
ocnus's watch records the merge within a minute; it records no merge
itself. Once GitHub says every pull request for the card has merged,
ocnus's watch on the merges (see below) records that as your answer,
`answered`, so the log shows how long the pull requests waited on you, and
then `done` with `merged` next. Recording that hand-off moves the card in
Linear to its team's first completed status (Done), whatever recorded it. A
card that is done or canceled already stays as it is. For a slice, it then
moves the card it was sliced from to Done too, once every one of that card's
sub-issues is closed; while any is open, that card stays where it is and the
note names the open ones. With
archiving on (see [Archiving merged cards](#archiving-merged-cards)), it then
archives the card in Linear, and every other done, canceled or duplicate card
of the space's teams, a sliced card with its slices once all of them are
closed; a card that is not archived is a note naming it and why, and the
hand-off is recorded either way. When a pull
request is closed without merging, ocnus's watch wakes the agent, which
records that as the answer and asks you whether to stop, and the card is not
moved. When one is in conflict with its default branch, ocnus's watch
wakes the agent, which records that the same way and brings it up to date
without asking you: it merges the default branch in, never by a rebase, fixes what the
tests find, commits the merge and hands off `done` with `review` next. The
review step checks each Done when item again, with the merge, and hands back
to `pr`, which pushes only the branch that moved, never forced, adds a
**Brought up to date:** line to its pull request's description, with the files
that conflicted and what the fix changed, and waits as `needs-human` again. It
asks you about a conflict, as `needs-human` naming the pull request and the
files in conflict, only when the tests cannot be made to pass or the fix would
change what a Done when item says, and pushes nothing until you answer. What
happened to the card is said on stderr, so the block printed is the one
recorded; when the card cannot be moved, the hand-off is still recorded, and
the note says why. Right after the merge, ocnus's watch finishes the
task with `ocnus task finish` (see
[Finishing a task](#finishing-a-task)): its worktrees, its branch in each repo
and its folder go, and then its tab closes. When that would lose work, it
removes nothing, and the watch leaves the task as it is, with everything it
named on the merge's flags. Then the watch starts the cards the merged card
was blocking that are ready (see [The chain](#the-chain)). A pull request closed without merging finishes
nothing either: the agent asks you whether to stop. When it cannot push or open a pull
request, such as when `gh` is not signed in or a repo has no remote, it hands
off `failed` with the reason. `merged` is where a card ends: it is only ever
next, and `task handoff` refuses it in the `step:` line, which names the step
a hand-off is for. It does the same with `start`, since only `task start`
records that step. The agent records each hand-off itself, with the block on
stdin:

```sh
ocnus task handoff <space> <card> <<'EOF'
step: define
status: done
next: plan
summary: Set the type to fix. The Specification has six Done when items.
EOF
```

```sh
ocnus task log <space> [<card>]
```

You see what waits on you, and answer it, with two more:

```sh
ocnus task asks <space> [--json]
ocnus task answer <space> <card> <question> <answer>
```

- **The command holds the rules.** It refuses a block with a missing line, an
  unknown status or step, a line that doesn't belong to that status, or a
  value that runs onto a second line, and says what to fix. A block from an
  agent that started before the step's line was called `step:` is refused
  once, with `step:` to write in its place. Run it with no block to see the
  rules.
- **It is a command because wording wasn't enough.** An agent going from one
  skill straight into the next writes nothing in between, but it does run
  commands.
- **`task new` records the start,** so the time each step took can be read
  from the hand-offs alone.
- **`task start` records a start too,** as `start` in the log, with `build`
  next, so the build phase's first step is timed from it and not from your
  approval. It is the step breakdown named, so the log reads
  `breakdown  done, then start` and then `start  done, then build`. A
  hand-off recorded before the step was called `start` keeps the name it was
  recorded with, `setup`. Like the start of the write-up phase it shows as
  started, with no time, but it begins no new run: the Steps panel shows the
  write-up phase and the build phase of a card together. Its flags are the
  notes `task start` printed that still need you, joined by `; `, such as
  where the branch's type and title came from, a repo Claude Code will ask
  about trusting, a terminal it could not label, or a card it could not move
  in Linear. So `task log` shows them under the start row, as `flags:`, and in
  `--json`, whoever ran `task start`, once the tab that printed them has
  gone. A `task start` with no such notes records no flags.
- **ocnus's watch records the merge.** It is the only watch on the
  pull requests: no agent runs one of its own. It is one
  terminal in herdr-core, called `ocnus-merges`, running
  `ocnus task merges`; `hc attach ocnus-merges` shows it. It has no
  labels, so the app shows no tab for it and the host recorder does not count
  it as an agent, and no parent, so it goes on when the tab that woke it
  closes. `task handoff` wakes it once it records a `pr` `needs-human`, and
  `task new`, `task start`, `task build` and `ocnus update` wake it too,
  the last for cards that were waiting before it was there. So does a launchd
  agent, `~/Library/LaunchAgents/com.johngaynor.ocnus.merges.plist`,
  which `ocnus install` and `update` write and load: launchd runs
  `ocnus task merges --wake` once it is loaded, as at login, and every
  minute after, so after a restart the watch is back within a minute of
  herdr-core starting, however herdr-core was started, and a watch that died
  comes back the same way. herdr-core cannot bring it back itself: `--keep`
  puts a shell in place of a lost program and never runs it again. Each wake
  starts it only while a card waits on its merge, or once its half-hourly
  catch-up is due (see [The chain](#the-chain)), and herdr-core is running:
  it never starts herdr-core, and while one runs a second is not started.
  Every minute, it reads the store for each card, in any space, whose latest
  hand-off is `pr`
  `needs-human`, however long ago, and asks GitHub about the pull requests of
  every such card in one call, with `gh api graphql`, however many cards wait
  and in however many spaces and repos (past 100 worktrees, in calls of 100).
  It names each worktree's repo by its `origin` on GitHub, and only a
  branch's newest pull request counts. The same call asks whether each can
  be merged and what its checks came to, which is how a pass knows that a
  card is ready to merge (see
  [The Step counts section](#the-step-counts-section)). A
  repo that GitHub answers with an error, or a worktree whose origin is not on
  GitHub, leaves only its own card as it is, and `task log` says why. It
  records the card's merge, as your answer
  (`merged on GitHub, seen by ocnus's watch`) and then `done` with
  `merged` next, naming each pull request, once every one has merged and the
  agent is not busy: the task's tab is closed, its shell is back in the
  foreground, or its agent is idle, its turn over, which needs no turn from
  it. It leaves the card alone while a pull request is open, closed without
  merging or in conflict, and while the agent is busy or runs a program that
  reports no status, which a later pass looks at again; it pushes nothing.
  Recording the merge moves the card to Done, and a card that could not be
  moved is added to the merge's flags, so `task log` shows why. Then it
  finishes the task, which no agent does: it ends an idle agent in the tab
  with `/exit`, as `task close`
  does, never killing it, then runs `task finish`. A task it cannot finish is
  left as it is, with `task not finished: …` on the merge's flags (see
  [Finishing a task](#finishing-a-task)). Then it starts each card the merged
  card was blocking that is ready, and adds each card it started, and each
  one it left with why, to the merge's flags (see [The chain](#the-chain)).
  It runs itself again after each minute, so each check
  runs the ocnus the machine has then, and ends once no card waits.
  `ocnus task merges --once` checks once. A worktree's copy of ocnus
  refuses it, since it records.
- **ocnus's watch wakes an agent for a closed or conflicting pull
  request.** When a pull request of a card waiting on its merge is closed
  without merging, or in conflict with its default branch, a pass wakes the
  card's agent. A closed one comes first. What it does depends on what is in
  the task's tab: an agent that is idle, or whose turn is done, is sent a
  message with `hc send`, which starts with `ocnus-merges:`, names the
  pull request and what was seen, and tells it to bring it up to date, or to
  ask you whether to stop, as `sdlc-pr` says; with the agent exited
  and the tab's own shell in the foreground, the shell is sent
  `ocnus task build <space> <card> --continue '<message>'`, which starts
  `claude` again on the card's build session, with its build profile, model
  and effort. A busy agent, a program that reports no status, and a closed tab
  get nothing: a later pass looks again. The agent then brings the pull
  request up to date, or asks you about the closed one, as `sdlc-pr` says;
  the watch records nothing and pushes nothing for it. It wakes the agent
  once for each closed or conflicting pull request, noting each wake that hc
  took, a line each (`conflict <url>` or `closed <url>`), in
  `~/.config/ocnus/merges/<space>/<card>.woke`; a send hc refuses is made
  again at the next pass. Later passes that see it still so wake no one. A
  line is dropped once its pull request shows another state, and the file
  goes once the card no longer waits, as once the agent has recorded what it
  was woken for: so a new conflict, after the pull request was brought up to
  date, wakes it again. It never wakes the agent for a pull request it saw
  itself and is asking you about: one it
  recorded the `pr` step's answer for, `closed on GitHub, …<url>` or
  `in conflict on GitHub, …<url>`, since the card's latest hand-off of
  another step. A card that was waiting before this came in is woken the
  same way, once `ocnus update` wakes the watch.
- **Nothing is recorded after the merge.** Once a card's merge is recorded,
  `task handoff` refuses any block for the card, saying that the merge is
  recorded already, until `task new` starts the card again. The check is
  part of recording the row, so the merge is recorded once, and the agent
  records nothing more and runs no `task finish`.
- **It records your answers too.** When you reply to a question, the agent
  records a hand-off with `status: answered` and what you said in a few
  words. `task log` shows how long each step took, and the time a question
  waited on you as a line of its own, counted in no step. A question with no
  answer yet shows how long it has been waiting. A step that followed a
  question with no recorded answer is marked as including the wait.
- **`task asks` lists the questions that wait on you,** oldest first, for a
  space: what a board needs to show each one as buttons. A question has one
  of four kinds:

  | Kind | What it is | Its options |
  |---|---|---|
  | `approval` | A `needs-human` hand-off of the breakdown step whose first option starts with `approve`: `sdlc-breakdown` asking you to approve the card | The skill's: `approve`, `change breakdown`, `change plan`, `change specification` |
  | `merge` | A `needs-human` hand-off of the pr step whose first option is `merged`: `sdlc-pr` waiting for you to merge the card's pull requests | `merge`, in that option's place, then the skill's: `a change you want made`, `stop here` |
  | `choice` | Any other `needs-human` hand-off: the agent's own list | The ones the agent recorded |
  | `permission` | Claude Code asking to allow a tool, in the tab of an agent `task new` or `task build` started | `allow`, `refuse` and, when the prompt came with suggestions for it, `allow from now on` |

  The first three are a card's latest hand-off, for as long as that is
  `needs-human`, read from the store as `task log` reads it, and the
  question's id is that row's number. So an answer the agent records, or a
  newer question, makes the id stale. A permission prompt's id is `p` and
  eight hex digits. Each line of the list has the card, the kind, the id and
  when it was asked, then, indented, the text, a `summary:` when the agent
  recorded one, `pull requests:` for a merge, and `options:`, separated by
  ` | `. A question whose agent is not running ends its line with
  `agent not running`. With none waiting it says so. `--json` prints one
  line, `{"space": "<space>", "questions": [...]}`, the list empty when none
  waits, each question with:

  | Field | What it holds |
  |---|---|
  | `id` | The question's id, a string: what `task answer` takes |
  | `card`, `kind`, `text` | The card, one of the four kinds, and what is asked. A permission prompt's text names the tool and what it would do, such as `Allow Bash to run: npm test` or `Allow Edit on the file: /repo/app.ts` |
  | `options` | The options, a list of strings |
  | `at`, `seconds` | When it was asked, in UTC, and how many seconds ago |
  | `summary` | The summary the agent recorded with the question, or null |
  | `words` | Whether it can be answered in your own words: false for a permission prompt |
  | `running` | Whether the card's agent is running, in its tab: false with the tab closed, or its own shell alone in it |
  | `pulls` | For a merge only: the links of its open pull requests, one in conflict among them, as ocnus's watch last saw them (`~/.config/ocnus/merges/<space>/<card>.pulls`), or before its first pass the links in the question's own text |
  | `tool` | For a permission prompt only: the tool's name |

  It reads the store, those files and Herdr, and changes nothing, so a
  worktree's copy of ocnus runs it. It needs `sqlite3` and `jq`.
- **`task answer` answers one question,** the one the list showed under
  that id, with no one typing in the agent's tab. How depends on the kind:

  | Kind | An option | Your own words |
  |---|---|---|
  | `approval`, `choice` | Sent to the card's agent with `hc send`, as if typed in its tab | Sent the same way |
  | `merge` | `merge` merges each open pull request on GitHub; any other option is sent to the agent | Sent to the agent |
  | `permission` | Left for the prompt's hook, which closes the prompt with it | Refused, naming the options |

  An answer sent to the agent goes to the terminal of the card's tab whose
  turn has ended, the write-up phase's tab until the work starts, then the
  task's. An agent still ending its turn is waited for, for 30 seconds. The
  agent then records the answer itself, as when you answer in the tab, and
  `task answer` records nothing. Words after the first are joined, and any
  control character but a line break is refused. For `merge`, one
  `gh api graphql` call asks, for the branch of each of the task's
  worktrees, its newest pull request's state, GitHub's `mergeStateStatus`
  for it, the commit at its head, and the repo's `viewerDefaultMergeMethod`,
  the method GitHub's merge button would use for you there. Only when every
  open one is `CLEAN`, `HAS_HOOKS` or `UNSTABLE` is each merged, with one
  `mergePullRequest` each, by that method and only at that commit; then the
  watch is woken, which records the merge and finishes the task as it does
  when you merge on GitHub. One that is `DIRTY` (in conflict), `BLOCKED` (a
  required check or review), `BEHIND`, a draft, closed without merging, or
  not worked out yet stops it with none merged, and it names each and why.
  It never forces a merge past what protects a branch and never turns on
  auto-merge. A repo with no pull request on the task's branch, or one
  already merged, is passed over. It exits zero only once the agent has
  taken the answer (`hc` has sent it and the terminal shows the agent
  working, or at a prompt it has come to since), the hook has taken the
  option, or every open pull request has merged. It sends and merges
  nothing, says why and exits non-zero when:

  | When | What it says |
  |---|---|
  | The question was answered already, in the tab or by an earlier answer | that it no longer waits |
  | The agent has asked another question since | the same, with the newer question's id |
  | The agent is not running: its tab is closed, or holds its own shell alone | that an answer goes to a running agent. `merge` still merges |
  | The agent is at a prompt in its tab, hit an error, runs a program that reports no status, or is still working after 30 seconds | which |
  | `hc` refuses the send, or the agent does not start on the answer within 15 seconds | that; in the second case the text may still be in its prompt box |
  | A permission prompt's terminal is no longer blocked, or its hook has gone | that it no longer waits |
  | A permission prompt's hook does not take the option within 15 seconds | that the option was withdrawn, so nothing is allowed or refused later |
  | It is run from inside the session of an agent ocnus started | that only you answer |

  An agent's session is one whose `CLAUDE_CODE_AGENT` names one of the phase
  profiles, or that has `OCNUS_SPACE` or `OCNUS_CARD`, which `task build`
  sets and the env file cannot. A worktree's copy of ocnus refuses it,
  as it does `task hold`.
- **A permission prompt is seen through a Claude Code hook.** `task new` and
  `task build` start `claude` with a `PermissionRequest` hook for every
  tool, in the one `--settings=` they give it: the command
  `ocnus task hold <space> <card>`, with a week to wait. Claude Code runs
  it beside the prompt, with the tool and its input on stdin, and takes the
  decision it prints as the prompt's answer. The hook writes the question to
  `~/.config/ocnus/asks/<space>/<card>/<id>.json`: its id, the card, when
  it was asked, the tool, the text, whether the prompt came with suggestions
  for allowing it from now on, its own process and its terminal, from
  `HC_TERMINAL_ID`. Nothing else of what it was handed is kept, and the
  file is readable by you alone, since the text copies a command. Then it
  looks every second: at `hc`, for whether its terminal is still blocked,
  and for an answer. `task answer` leaves the option beside the question, as
  `<id>.answer`. The hook takes it, by renaming it, and prints `allow`,
  `allow` with the prompt's own suggestions as `updatedPermissions`, or
  `deny` with a message that you refused it, and no `interrupt`, so the
  agent goes on with its turn. Once its terminal is no longer blocked, the
  prompt was answered in the tab or the agent has gone: the hook ends with no
  decision and removes its file. So the list shows a prompt only while its
  file is there, its hook is alive and `hc` says its terminal is blocked. A
  hook that was killed leaves its file, which is not listed, and the card's
  next hook removes it. Whatever goes wrong, the hook prints nothing and
  exits zero, which leaves the prompt in the tab as it was. It presses no
  keys in the tab: a key would answer whatever prompt is there by then. What
  the hook cannot see:

  | Prompt | Why |
  |---|---|
  | `AskUserQuestion`, a question the agent asks mid-step, and `ExitPlanMode`, a plan to approve | Claude Code takes no answer to them from a hook, so the hook leaves them alone |
  | Any other prompt of Claude Code's, such as a sign-in | It runs no such hook for them |
  | A prompt of a harness other than `claude` | It has no such hook |
  | A prompt of an agent started before the hook was given, or not by `task new` or `task build` | It has no hook until one of them starts it again |
  | A prompt in a terminal that is not herdr-core's, or on a machine without `jq` or `hc` | The hook cannot ask about its terminal, so it ends at once |

  `task log` still says that such an agent waits in its tab. When an agent
  has two permission prompts at once, each has a hook and a question of its
  own. One of them answered in the tab stays listed until the terminal is
  no longer blocked, and an answer to it does nothing, since Claude Code has
  closed that prompt already.
- **It records when the setting approved a card, not you.** With the
  breakdown approval off (see [The breakdown approval](#the-breakdown-approval)),
  breakdown's `done` block with `start` next ends with `approved: setting`
  when the setting approved the card, and `task log` shows it as a line under
  the breakdown row:

  ```
  2026-11-30T10:41:53Z  breakdown  done, then start       2m 10s
      summary: Approved by the setting, with the breakdown approval off, to start now. One piece.
      approved: by the setting (ocnus approval --breakdown off), not the human
  ```

  No one was asked, so there is no `needs-human` or `answered` row for that
  approval. Your approval is your `answered` row, and its block has no
  `approved:` line. `--json` gives each step an `approved`, `"setting"` or
  null. `task handoff` takes the line only on breakdown's `done` block with
  `next: start`, only as `setting`, and only while the settings file is
  valid settings with the breakdown approval off, as it is when the block is
  recorded. Anything else it refuses, saying that you approve the card then,
  and records nothing. A store made before the line has no column for it:
  `task log` reads it as it is, changing nothing, and the next hand-off
  recorded in it adds the column.
- **With no card, it lists the space's cards.** `task log <space>` shows
  every card in the space that has hand-offs, newest first by its latest
  one, with where it stands (waiting on you, failed, the step it finished
  and the one that comes next, or merged once its pull requests have), for
  how long, and what its agents have used in all (see below). A card with
  no hand-offs is not listed: `task ls` lists the cards in Linear.
- **It says what each step's agents used,** in tokens and in dollars, from
  `~/.config/ocnus/cost.db`, which each agent's status line adds to as it
  works (see [The Usage section](#the-usage-section)). Under each row of a
  card's log is a `tokens:` line: what its agents used in the step that row
  ended, the turns after the row before it, as
  `378k in (88% from cache), 42k out, ≈$1.09 at API prices`, or
  `not recorded`. Then come `so far in <step>:`, what the step the card is
  in has used since its latest row, and `in all:`, the card's total, which
  says `not the whole card` and how many steps are not recorded when it
  leaves one out. A card with nothing recorded says
  `tokens: not recorded for this card` once. The list gives each card's
  total after its time, as `685k tokens, ≈$1.09 at API prices`, or
  `tokens not recorded`.
  - **`--json` gives each of `steps` a `tokens` and a `cost`**, each null
    when not recorded. `tokens` is
    `{"total", "input", "output", "cache_read", "cache_write", "cache_share", "short", "text"}`:
    `total` is the four added, `cache_share` the cache read over the input,
    cache read and cache write together, from 0 to 1, `short` as `420k` or
    `1.2M`, and `text` as `378k in (88% from cache), 42k out`. `cost` is
    `{"usd", "spent", "kind", "text"}`: `usd` is the cost Claude Code
    reported, at API prices, `spent` the part of it from sessions on an
    Anthropic API key, `kind` `api-prices`, `spend` or `both`, and `text`
    `≈$1.09 at API prices`, `$1.09 spent on the API key`, or
    `≈$1.09 at API prices, $0.40 of it spent on the API key`. Which it is
    goes by the account each agent ran on, not by what `ocnus billing`
    says now. A step that used nothing says what the card's other steps
    say.
  - **The card's view adds `current` and `spent`.** `current` is
    `{"step", "tokens", "cost"}`: what the step the card is in has used
    since the latest row, null once the card has merged. `spent` is
    `{"tokens", "cost", "partial"}`: the rows' and `current`'s figures
    added, null when none is recorded, with `partial` true when a row or
    `current` is not recorded. The rows and `current` add up to `spent`, in
    tokens and in millionths of a dollar. Each of the list's `cards` has
    `tokens`, `cost` and `partial`, that same total, from one query for the
    space.
  - **Which rows are recorded.** A row's figures are recorded when a session
    of its phase had its first reading in the row's run and no later than
    the row: the build phase's for `build`, `review` and `pr` rows, the
    write-up phase's for `define`, `plan` and `breakdown` rows. A `new` or
    `start` row goes by the row after it. So a step whose agent ran before
    this version shows as not recorded, never as 0. The write-up agent's
    turns after `task start` has recorded its row count on that row, and the
    build phase's agent's turns after its merge is recorded count on the
    merge's row.
  - **The figures stay.** They are sums, by session, by the hand-off each
    turn came after, by day and by account, so they are still given once
    the card has merged, its task is finished and Claude Code no longer
    keeps the session's transcript. `task log` attaches the file read-only,
    in a worktree's copy too, and without it every row is not recorded.
- **It says when a card's agent is stuck or has stopped,** with the Herdr
  app open or closed. A card's agent is the one running its current phase.
  That is the write-up phase, in the tab named after the card, until the
  work starts, then the build phase, in the task's tab, named after its
  folder. The card's latest hand-off says which, and the tab is found by its
  name in the space. The space's tabs are read from herdr-core, which runs
  each tab's terminal whether or not the app is open: each terminal that
  `task new` or `task start` opened is labelled with the space and its tab.
  While the app is open, its tabs in the space are read too, so a tab opened
  before ocnus labelled its terminals is still found. For each terminal
  in the tab, `hc` says what the agent last reported. When the tab has
  several, the most urgent counts. What `task log` says:

  | When | It shows |
  |---|---|
  | The agent is blocked, on any card | agent waiting on a permission prompt, agent asking a question in its tab, agent waiting for a sign-in, or agent waiting on you in its tab when hc does not say which |
  | The agent hit an error, on any card | agent hit an error |
  | A step is under way, and the agent's turn has ended without a hand-off | agent stopped without handing off |
  | A step is under way, and the tab is closed, or its shell is back in the foreground: the agent has exited or never started | agent not running |
  | The pull requests wait on you, ocnus's watch saw one closed without merging, and no agent is running to wake: the tab is closed, or its shell is back in the foreground | `acme/api#7 closed without merging, no agent running`, naming each one closed |
  | The same, with one in conflict with its default branch | `acme/api#7 in conflict, no agent running`, naming each one in conflict |
  | The pull requests wait on you, and nothing can watch them: ocnus's watch is not running, or it cannot ask GitHub | `nothing watching its pull requests:` and why: `herdr-core not running`, `Herdr's hc not installed`, `ocnus's watch not running`, or what `gh` said, such as that it needs signing in |

  A step is under way when the latest hand-off is an answer, or `done` with
  a step an agent runs next. A card waiting on you, failed, approved and not
  yet started, or merged has none, so it shows as before unless its agent is
  blocked or hit an error. The exception is a card whose pull requests wait
  on you, its latest hand-off the `pr` step's question: then it shows what
  can see them, as the last three rows say. That holds with the agent idle
  in its tab too, except for a pull request closed or in conflict, which
  ocnus's watch wakes an idle agent for. While ocnus's watch is
  watching and no pull request is closed or in conflict, it shows as
  before. `task log` learns what ocnus's watch saw from the files
  each pass leaves: `~/.config/ocnus/merges/.alive`, the time its
  latest pass began, and `~/.config/ocnus/merges/<space>/<card>`, the
  time and what it saw of the card's pull requests: `closed` or `conflict`
  with each such pull request's URL, `failed` and why GitHub could not be
  asked, `ready` once every one of them is open and ready to merge, `open`
  while one is open and that does not hold, `merged`, or `none`. For `task
  asks`, a pass also keeps each pull request it saw, a line each, its state
  then its link, in `~/.config/ocnus/merges/<space>/<card>.pulls`, which
  goes with the others once the card no longer waits. Beside them, a pass
  whose call to GitHub failed leaves `~/.config/ocnus/merges/.gh`, for
  `ocnus status`: the time, `sign-in` when `gh` needs signing in or else
  `failed`, and `gh`'s words. The next pass whose call works, or that asks
  GitHub nothing, removes it, and it goes with the others once no card
  waits. `~/.config/ocnus/merges/.ready`, the time the watch's last
  catch-up began, stays. A watch that has not
  begun a pass in the last 3 minutes is not running, and what it saw longer
  ago than that is not counted. For 15 seconds after `task new` or `task start`
  records its start the agent is still starting, so it is not yet called
  stopped or not running. A program in the tab that reports nothing, or a
  terminal hc cannot answer for, says nothing either way. The plain list
  shows it in place of where the card stands, with how long it has been so,
  counted from when the agent's status last changed, or else from the
  latest hand-off, and for the pull requests always from the latest
  hand-off. A card's own log ends with `now:` and the same.
  `--json` gives each card an `agent`: null, or its `state` (`blocked`,
  `error`, `stopped`, `not running`, `closed`, `conflict` or `unwatched`),
  its `kind` (`permission`, `question`, `auth` or null), its `tab` (null
  when closed), its `label`, `for`, `seconds` and `pulls`: the URLs of the
  pull requests its label names, an empty list for any state but `closed`
  and `conflict`. The card's own `state`, `for` and `seconds` keep
  their meaning. With no card, `--json` gives `counts` too, beside `cards`:
  the seven steps in order, each with its `step`, its `count`, how many
  cards stand on it, its `marks`, one for each of those cards (`stuck`,
  `needs-human`, `ready` or `working`, most urgent first, and none at
  `start`), and its `text`, the count as the Step counts section shows it,
  such as `2 held` at `start` (see
  [The Step counts section](#the-step-counts-section)). Each of its
  `cards` has what the card list shows of it too (see
  [The card list](#the-card-list)):

  | Key | What it is |
  |---|---|
  | `stand` | The step the card stands on, as the counts place it, so the card's row and its dot are on the same step: the step that comes next after one that is done, or the step that asked, was answered or failed. `null` once its pull requests have merged |
  | `running` | `true` while a tab ocnus opened for the card is open for the phase going on: the tab its agent is looked for in, until the card has merged. At `start`, the card is approved, and it is running only while its write-up agent is working, blocked or has hit an error. `false` with no tab to look in |
  | `word` | Its status in the card list, the first of these that holds: `Stuck` (any agent state but `blocked`, or a step that failed), `Permission` (`blocked` on a permission prompt), `Approve?` (breakdown's question for the approval), `Asking` (`blocked` otherwise, or any other question but the wait for the merge), `Merge?` (the pr step's wait for the merge) and `Working` (the card is running). `null` when none holds. The approval and the merge are told as `task asks` tells them |
  | `mark` | The word's colour, as the marks of `counts` name them: `stuck` for Stuck, `ready` for a Merge? that is ready to merge, `working` for Working, and `needs-human` for the rest; `null` with no word |
  | `need` | The word's place in the order of need: 0 for Stuck, 1 for Permission, Approve? and Asking, 2 for Merge? and 3 for Working; `null` with no word |

  None of it is stored: it is read from Herdr and those
  files each time, and no row or step's time changes with it. With `jq`
  missing, every card shows as before. With `hc` missing, or with neither
  herdr-core able to list its terminals nor the app open and able to list
  its tabs, every card shows as before but one whose pull requests wait on
  you, for which no agent is running then.
- **It records each agent's Claude Code session.** `task new` and
  `task build` choose the ID of the session they start `claude` in, give it
  as `--session-id=<ID>`, the last flag before the first message, and record
  it, with the card, its phase (`write-up` or `build`) and the harness, in
  the store's `sessions` table, which the first such start makes. A build
  agent started again gets a session of its own, and a row. Another harness
  gets no flag, and its row has no session. A session that cannot be recorded,
  with no `sqlite3` or a store that cannot be written, is a note, and the
  agent starts all the same. `task build --continue` continues the card's
  newest build session by its ID, with `--resume=<ID>`, while Claude Code
  keeps its transcript, and records no row; with none recorded it is given
  `--continue`, as before. `task log <space> <card> --json` gives the card's
  `sessions`, oldest first, each with its `session` ID, its `phase` and `at`,
  when it was started, for the rows that have a session: `[]` for a card
  with none, with no store, and for a store made before sessions were, which
  `task log` leaves as it is. The list with no card has none.
- **`task brief` gives the brief of a card's agent, without a word to it.**

  ```sh
  ocnus task brief <space> <card> [--json] [--refresh]
  ```

  The card's newest session, its latest row in `sessions`, is the agent's:
  `claude` makes the brief in a copy of it, as
  `claude -p --resume=<ID> --fork-session --no-session-persistence --tools= --strict-mcp-config --model=haiku --effort=low --output-format=json`,
  run in the space's folder, where it finds the session whatever folder the
  agent ran in, the task's included once `task finish` has removed it. The
  copy is a session of its own that is never saved, with no tools and no MCP
  servers, so the agent's transcript and its tab are left as they were. Its
  prompt, on stdin, starts `/brief ocnus task brief <space> <card>`, which
  the `brief` skill's section for such a copy reads, then what the agent
  would read for a brief in its tab, read by ocnus: `task log <space>
  <card>`, `ocnus linear read` for the card and for its parent, and
  `git log --oneline <default branch>..HEAD` in each of the task's
  worktrees while its folder is there. A part that cannot be read says why,
  and the brief is still made. `claude` starts as the agents do, without
  `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN`, with the `apiKeyHelper` on
  `api` (see [Billing](#billing)), and without the variables of a Claude Code
  session that ran the command. `OCNUS_BRIEF_MODEL` names another model.
  ocnus takes the text after `**Task:**`, `**So far:**` and `**Now:**` out
  of the answer, each part one line, and drops what comes before Task and
  after Now's line, such as the agent's question asked again. It keeps the
  card's last brief in the store's `briefs` table, with the hand-off and the
  session it was made at, and gives it again, with no model call, until the
  card has another hand-off or another agent, or `--refresh` is given; a
  brief that cannot be kept is still given, with a note. In words it prints
  a line naming the card, its agent's phase, when the brief was made and
  whether it is the kept one, then `Task:`, `So far:` and `Now:`, a line
  each. `--json` prints one line, with `space`, `card`, `phase` (`write-up`
  or `build`), `session`, the session's ID, `at`, when the brief was made, in
  UTC as `task log --json` gives times, `kept`, true for the kept brief,
  `task`, `so_far`, `now` and `why`. With no brief, `task`, `so_far`, `now`
  and `at` are null, `why` says why, and the command exits 1, as it does in
  words, with the reason on stderr: no session of the card's agent is
  recorded, its agent runs in another harness, Claude Code no longer keeps
  the session's transcript, the `brief` skill is not installed, billing is on
  `api` with no key saved, `OCNUS_BRIEF_MODEL` is not a model, or Claude Code
  could not make it, when `claude` exits non-zero, marks its answer as an
  error or gives no brief with all three parts, with what it said. Each of
  them but the last is found before any model call. A worktree's copy of
  ocnus refuses `task brief`, since it is a model call and keeps the brief.
- **They are kept in `~/.config/ocnus/ocnus.db`,** a SQLite file
  beside your spaces, on this machine only, each one with its space. It
  needs `sqlite3`, which macOS ships; `OCNUS_SQLITE` picks another
  command. Without it `task new` still starts the agent, the hand-offs are
  not recorded, and `ocnus status` says so.
- **The card stays in Linear.** The store records how a step ended, not what
  was written.
- **The Steps panel shows it in Herdr.** Select a card's tab, the one `task
  new` opened, and the panel lists that card's steps: the time of day, what
  the step did, how long it took, and its summary. A wait on you stands out,
  and so does a question still waiting. It shows the latest run of a card
  written up more than once. With no card's tab selected, it lists the
  space's cards instead, and a card waiting on you stands out. A card
  whose pull requests have merged shows as merged. Click a card
  to see its steps, even when its tab is closed, and "All cards" to go back;
  selecting another tab goes back too. The panel draws what
  `ocnus task log <space> [<card>] --json` prints, which names the space
  under the key `space`, and works nothing out itself, so the two always
  agree. When `task log` says a card's agent is stuck or has stopped, or
  that a pull request of the card's is closed or in conflict with no agent
  running, or that nothing is watching its pull requests, the
  list shows that in place of where the card stands, with how long it has
  been so, and the card's steps end with a line that starts `now` and says
  the same, both in the colour of a wait on you. A card with no agent state
  shows as before.
- **The panels show a change in an agent's state within 5 seconds.** While
  Herdr's window is visible, the Steps and Cards panels look at Herdr's tabs
  in the space every second or two, and read `task log` again as soon as a
  tab opens, closes or is renamed, or one of its terminals reports another
  status. They also read it again every 6 seconds.

### The Step counts section

On the `default` layout, the Step counts section sits in the sidebar right
above Usage, under a line like the one above Usage, and is about as small:
how many cards are at each step in the space that is showing, and how each
card's agent is doing, so you can see where the work stands, and what needs
you, without opening a tab.

- **Seven rows, one for each step**, in two columns: `define`, `plan`,
  `breakdown` and `start`, then `build`, `review` and `pr`. A row has a dot
  for each card that stands on its step, and how many there are: `0`, with
  no dots, when there are none.
- **A card stands where `ocnus task log <space>` has it**: on the step
  that comes next after one that is done, or on the step that is asking
  while it waits on you; and so on the step that was answered, or that
  failed. Each card is counted once. A card whose pull requests have merged
  is on no row, and neither is a card with no hand-offs.
- **A dot's colour says how its card is doing:**

  | Colour | The card |
  |---|---|
  | Amber | Needs you: it is waiting on you, or its agent is blocked on a prompt in its tab |
  | Blue | Its agent is working: its step is under way |
  | Green | Is ready to merge, at `pr`: its pull requests are all open, none is in conflict, and every check on them has passed |
  | Red | `task log` says its agent is stuck or has stopped: it hit an error, stopped without handing off or is not running, or a pull request of the card's is closed, in conflict or unwatched. A card whose step failed is red too |

  The first of these that holds gives the colour: an agent blocked on a
  prompt is amber, whatever else holds; any other state `task log` gives
  the agent (see [Hand-offs](#hand-offs)), or a step that failed, is red; a
  card waiting on you is green when it is ready to merge and amber
  otherwise; and anything else is blue. A row's dots come most urgent
  first: red, amber, green, then blue.
- **Green takes the place of amber at `pr`.** A card whose pull requests
  wait on you to merge them is amber until they are ready, and green once
  they are. ocnus's watch on the merges asks GitHub about them once a
  minute, so a card turns green within about a minute of its last check
  passing, and amber again within a minute of a new commit whose checks are
  running. A pull request with no checks, as in a repo that has none, has
  nothing to wait for and counts as passed. A review that the repo's rules
  ask for is not a check, so green does not say that GitHub will let you
  merge. The card is amber while a check is running or has failed, while
  GitHub has not yet said whether a pull request can be merged, once one of
  several has merged, and when the watch has not seen the card in the last 3
  minutes. It stays amber, too, when GitHub will not say what a pull
  request's checks came to, as when `gh`'s token may not read them.
- **`start` has no dots**, since no agent runs that step. Its row says how
  many cards are held there, as `2 held`: approved, with their work not yet
  started. `task start` has recorded no start for them, as while a card that
  blocks one is not done yet (see [Starting the work](#starting-the-work)).
  Once it records the start, the card is on `build`.
- **A row with more dots than fit** shows the ones that fit and `+N` for the
  rest. Its count still says how many there are in all.
- **It updates on its own** while Herdr's window is visible, with no click
  or restart. It looks at Herdr's tabs in the space every 2 seconds, and
  reads the counts again as soon as a tab opens, closes or is renamed, or
  one of its terminals reports another status: a change in an agent's state
  shows within 5 seconds, as in the Cards and Steps panels. It also reads
  them again every 6 seconds, so a card's move to another step shows within
  10.
- **One line stands in place of the rows** when the space that is showing is
  not an ocnus space, when the counts cannot be read, in which case it is
  what `ocnus` said, and when the `ocnus` on the machine is too old to give
  them. A read that failed is tried again. The rest of the sidebar works as
  before. On the sidebar's rail, the section draws only its line.
- **It works nothing out itself.** It draws the `counts` that
  `ocnus task log <space> --json` prints, so the section and `task log`
  always agree. When `ocnus` is not on Herdr's `PATH`, it runs the copy the
  mod is linked from. Each entry of `counts` is a step: its name, how many
  cards stand on it, a mark for each of them, and the text to show:

  ```
  "counts":[{"step":"define","count":0,"marks":[],"text":"0"},…,{"step":"start","count":2,"marks":[],"text":"2 held"},{"step":"build","count":3,"marks":["stuck","needs-human","working"],"text":"3"},…]
  ```

  A mark is `stuck`, which shows red, `needs-human`, amber, `ready`, green,
  or `working`, blue.
- **It needs `jq` to say how an agent is doing.** Without it, `task log`
  reads no agent and no pull request, so a card is amber when it waits on
  you, red when its step failed, and blue otherwise.

### Starting the work

One branch for an approved card, checked out as a git worktree of the repos
the task needs, and shown as a tab in its space.

```sh
ocnus task start <space> <card> [--type <type> --title <title>] [<repo>[:<group>[,<group>...]] ...]
```

- **The card is its ID**, like `ABC-122`, as for `task new`. The write-up
  phase runs this command as soon as you approve the card. For a card that was sliced, it uses the first
  sub-issue that is not already started, done or canceled. When no Linear key
  is saved, or Linear rejected the key, the command has that card's type and
  title too.
- **Linear names the branch.** `task start` asks Linear for the card, with
  the key `linear key` saved (see
  [Seeing a space's cards](#seeing-a-spaces-cards)), and makes the branch
  `<type>/<card-id>-<short-name>`. The type is the card's label in the `Type`
  group, which the write-up phase sets. The short name is the first four words
  of the card's title, in lowercase with hyphens, leaving out a, an and the,
  and anything a branch name cannot hold. "Insert the task here" gives
  `feat/abc-122-insert-task-here`.
- **The type and title given name it when Linear cannot.**
  `--type <type> --title <title>`, given anywhere after the card, before or
  among the targets, name the branch the way Linear's would:
  `--type feat --title 'Insert the task here'` gives
  `feat/abc-122-insert-task-here`. They are used only when no key is saved,
  or when Linear cannot be asked: it rejects the key, it is out of reach,
  `LINEAR_API_KEY` does not hold a key, or `curl` or `jq` is missing. A note
  says why Linear was not used. With a key Linear accepts, Linear's type and
  title name the branch even when others are given, and a note names each
  given one that differs, with what Linear has. The title goes between single
  quotes, with each `'` in it written as `'\''`, as the write-up phase
  writes it, so that the shell takes it as it is.
- **It stops before it makes anything** when Linear has no such card or the
  card has no type yet (write it up first with `task new`), and, with no type
  and title given, when no key is saved or Linear cannot be asked. It says
  what to do: with no key, that the card can be started with `--type` and
  `--title`. A given type that is not a branch type, only one of the two, a
  flag with no value, or an option it does not know stops it too, before
  Herdr or Linear is asked. A branch in place of the card is refused too,
  with a note that `task start` takes the card now.
- **It holds a card that a card not done yet blocks.** Linear's answer about
  the card names the cards that block it, and those that block the card it
  was sliced from. While any of them is not in a completed status, such as
  Done, `task start` makes no branch, worktree or tab, sends Linear no change,
  so the card stays in Todo, and exits non-zero. It names each such card,
  with its status and the card it blocks:

  ```
  ocnus: ABC-122 is held: a card that blocks it is not done yet, so no task was made for it.
    blocker   ABC-121, in In Progress, blocks ABC-122
    blocker   ABC-90, in Todo, blocks ABC-100, the card ABC-122 was sliced from
  ABC-122 stays in Todo. ocnus's watch starts it once the cards that block it are done.
  ```

  ocnus's watch starts the card once they are done (see
  [The chain](#the-chain)); with the chain off, the last line says so, and
  to run `task start` again then. It puts the card's write-up session away
  too (see [Putting the write-up away](#putting-the-write-up-away)). A card
  that is only related to another, or a blocker that is done, holds nothing.
  When Linear is not asked, because the type and title are given and no key
  is saved or Linear cannot be asked, the card starts with a note that its
  blockers were not checked. A card, or the card it was sliced from, with
  more than 50 relations in Linear starts with a note that a card that
  blocks it may not have been checked.
- **Targets say what the task works on.** Each one names a repo of the
  space by its folder name, and optionally groups inside it:

  | After the card | The task gets |
  |---|---|
  | nothing | every repo of the space, each with its whole setup |
  | `app:athlete` | the `app` repo, set up for its `athlete` group |
  | `app:athlete,coach` | `app`, set up for both groups |
  | `app:athlete billing` | two repos: `app` for `athlete`, and all of `billing` |

  A repo that is not named gets no worktree and no setup; read it through the
  space's `links/`. A group is the repo's own word for a part of itself
  (see [What a repo provides](#what-a-repo-provides)): lowercase letters,
  digits and dashes. ocnus passes it on and does not check that the repo
  knows it. A repo whose folder name has a colon in it cannot be named as a
  target.

- **The branch follows [Conventional Branch](https://conventionalbranch.org).**
  A card's type is `feat`, `fix` or `chore`. A type label that is not one of
  the spec's types (`feature`, `feat`, `bugfix`, `fix`, `hotfix`, `release`,
  `chore`, `ai`, `claude`, `codex`, `copilot` or `cursor`) stops it.
- **Everything after the type names the task.** `feat/abc-122-insert-task-here` makes
  the folder `tasks/abc-122-insert-task-here` and a tab of that name.
- **Each of the task's repos gets a worktree** at `tasks/<task>/<repo>`, on the new branch,
  cut from the remote's default branch after a fetch. A repo that cannot be
  fetched starts from what is local, with a warning.
- **The repos' own checkouts are not touched.** They stay on whatever branch
  they were on.
- **Where the tab starts:** in the worktree when the task has one repo; in
  the task folder when it has several. That folder has `CLAUDE.md` and
  `AGENTS.md` links to the space's `SPACE.md`.
- **The Herdr app does not have to be open**, as for `task new` (see
  [Writing the card up](#writing-the-card-up)). The tab is a terminal in
  herdr-core either way:
  - **With the app open**, the app opens the tab, named after the task, as it
    always has.
  - **With the app closed**, `task start` starts the terminal in herdr-core
    itself, as `task new` does: with `hc run --bg --keep --no-parent`, in the
    folder the tab would start in, in the same login-shell wrapper, and with
    Herdr's own `herdr.space` and `herdr.tab` labels, so that opening the app
    shows it as a tab of the space, which the `names` mod names after the
    task, as for `task new`. It prints the terminal's address and
    `hc attach <address>`.
  - **Its terminal is labelled** `ocnus.space=<space>`,
    `ocnus.card=<card>` and `ocnus.tab=<task>`, the tab's name,
    however it was opened. That is how `task finish` finds it with the app
    closed.
  - **herdr-core is started when it is not running**, and `task start` says
    so and goes on. When Herdr is not installed, or herdr-core does not
    start, it stops before it makes anything, as `task new` does.
  - **When no tab can be opened** once the task is made, because the app
    could not open one or herdr-core could not start the terminal, the task
    is kept: `task start` exits non-zero, saying where the task is, why, and
    the line to run in a terminal there to start its agent.
- **The agent starts in the tab.** The tab's command is
  `/bin/sh -c '<setup> && ocnus task build <space> <card>'`, with the
  setup part only when setup runs, so the agent starts on the card with no
  one typing there, nothing is typed into a shell, and the agent does not
  start before setup has finished. The tab is left with your shell once the
  agent ends. `task build` starts the agent for the build
  phase in its harness (`OCNUS_HARNESS`, or `claude`) in the folder it is
  run in, with the first message in
  [prompts/task-build.md](../prompts/task-build.md). `claude` starts with the
  build phase profile,
  [../agents/ocnus-build.md](../agents/ocnus-build.md), and Linear's
  server alone, on the account billing sets, as `task new` starts the write-up
  phase's: the tools the build phase uses, on the model and effort the
  settings file names for the `build` profile. The first message has it build
  the card with `sdlc-build`, then
  check that work with `sdlc-review`, and go back to the build step when the
  review step sends it back. When the review step finds every item met,
  `sdlc-pr` pushes the branch and opens the pull requests, and waits for you
  to merge them, running no watch of its own. ocnus's watch on the
  merges asks GitHub every minute, however long the pull requests have been
  open, and wakes the agent when one is in conflict with its default branch,
  which the agent then brings up to date, or closed without merging, which it
  asks you about. Telling the agent in the tab that they have merged has it
  say that ocnus's watch records the merge within a minute, and do
  nothing more. Once every one has merged, ocnus's watch records the
  merge with `merged` next and finishes the task with `task finish`, which
  ends the agent and closes the tab, and the run is over. No agent merges a
  pull request. `task build`
  refuses to run outside the card's own task folder, with no harness on your
  `PATH`, with the skills not linked, or, for `claude`, with the build phase
  profile not linked or a settings file that is not valid settings. If the agent stops, run the same command again in the
  tab. `task build <space> <card> --continue <message>` continues the card's
  build session instead, with the message, after the build profile's flags.
  That is the session of the build agent it started last, by the ID it gave
  `claude`, with `--resume=<ID>`, or `claude`'s last session in the task,
  with `--continue`, when none is recorded or Claude Code no longer keeps its
  transcript (see [Hand-offs](#hand-offs)). ocnus's watch types it into the
  tab's shell to wake an agent that has exited, so that it comes back with its
  profile, model and effort, which a bare `claude --continue` would lose. Another harness
  refuses `--continue`, starting nothing.
- **The card moves to In Progress.** Once the tab is open, `task start` moves
  the card in Linear to its team's first started status: picked by its kind
  and its place in the team's order, not by its name, so it is In Progress in
  a team that calls it that and Doing in one that calls it Doing. A card only
  moves forward: one already further along, such as In Review, stays there,
  and one that is done or canceled is never moved; the output says why. The
  move needs your key to have Write permission. When no key is saved,
  Linear cannot be reached, or it refuses the move, the task is still made
  and open, and the output says that the card was not moved, and why. The
  note is kept in `task log` too, under the start row (see
  [Hand-offs](#hand-offs)). Move it by hand then. For a slice, the card it
  was sliced from moves the same way, after it, on a `card` line of its own,
  and one that cannot be moved is a note too.
  Once every pull request is open, `sdlc-pr` moves it to In Review, and once
  every one has merged, recording the merge moves it to Done (see
  [Hand-offs](#hand-offs)).
- **Claude Code asks once to trust a repo it does not know.** With one repo,
  the tab starts in its worktree, and a worktree takes the trust of its repo's
  own checkout, not of the space's folder above it. When Claude Code's file
  (`~/.claude.json`) has not trusted the repo yet, `task start` says that
  Claude Code will ask once in the tab. ocnus never answers that question
  for a repo. With several repos the tab is in the task folder, inside the
  space's folder that `space new` trusted, so there is nothing to ask.
- **Setup is off for now**, while the local environment each task gets is
  worked out. The output says it was not run. Set `OCNUS_SETUP=1` (see
  [ocnus's variables](#ocnuss-variables)) to turn it on. The next
  two points describe it when it is on, and groups in targets only matter then.
- **Setup runs in the tab.** For each repo that has a `setup` recipe (see
  [What a repo provides](#what-a-repo-provides)), `just setup`, followed by
  the target's groups if it named any, is the first part of the tab's
  command, so `task start` returns within a second or two and you watch the
  install where you will work. With several repos they run one after
  another, and one that fails stops the rest, and the agent with them. A repo
  without the recipe is skipped and named in the output.
- **Setup never fails the task.** The task and its tab are there either way.
  Without `just`, the output says setup was skipped.
- **Nothing is made unless everything can be.** A task or branch of that name
  that already exists, a missing repo, Herdr not installed, or herdr-core not
  running and not starting stops it first, and a worktree that fails partway
  is undone.
- **The write-up session is put away.** Once the build tab is open, and the
  start is recorded, `task start` starts `task close` for the card's write-up
  tab, the one `task new` named after the card, and, for a sub-issue, for the
  tab of the card it was sliced from, its parent in Linear (see
  [Putting the write-up away](#putting-the-write-up-away)). It does so only
  for a tab of that name open in the space, in the app or in herdr-core, and
  says so in a `write-up` line. A card with no write-up tab open starts as
  before. When Linear cannot be asked, as with no key saved, `task start`
  cannot know the parent, so the parent's write-up tab stays open. When
  `task start` stops before this, whether before it made the task or because
  no tab could be opened for it, the write-up session stays open.
- **When the work has merged**, the agent runs `task finish` itself, which
  removes the task and closes its tab, or ends its terminal with the app
  closed (see [Finishing a task](#finishing-a-task)).

### Putting the write-up away

Once a card's build phase has started, its write-up session has nothing left
to do. Nor has it once `task start` has held the card for a card that blocks
it: all there is to know of a held card is in Linear, its status and its
blockers, and the watch opens a new build tab once it starts the card. One
command ends the session and closes its tab. `task start` runs it itself, so
you run it only for a write-up session it left open.

```sh
ocnus task close <space> <card>
```

- **`task start` runs it detached**, as
  `hc run --bg --no-parent --rm --name ocnus-close-<card> -- ocnus task close <space> <card>`,
  with the card in lower case in the name, as `ocnus-close-abc-122`, in
  the space's folder, once the build tab is open, or once it has held the
  card and said so. A `task start` that stops for any other reason starts
  none. Its terminal has none of
  ocnus's or Herdr's labels, so the Herdr app shows no tab for it and
  `host` counts no agent for it, and `--rm` removes it once it has ended. It
  is not a child of the tab it was started from, so it goes on when that tab
  closes. When an `ocnus-close-<card>` terminal is already waiting, hc
  refuses the name, and `task start` says one is already waiting. When it
  cannot be started, a note says so: close the tab yourself then.
- **It finds the card's write-up tab** as `task log` finds a card's agent
  (see [Hand-offs](#hand-offs)): the tab named after the card, among the
  terminals in herdr-core labelled `ocnus.space=<space>` and
  `ocnus.tab=<card>`, and among the app's tabs in the space's folder while
  the app is open. With no such tab open, it says there is nothing to put
  away. Another space's tab of the same name is not the card's.
- **It waits for the agent's turn to end.** For each terminal in the tab, it
  reads what hc says the program is doing. While the agent is working, it
  waits with `hc wait`. While it is blocked on a person or hit an error, it
  checks every 5 seconds. It waits however long that takes.
- **Then it ends the session with `/exit`**, sent with `hc send`, and checks
  every second, for up to 30 seconds, until the tab's own shell is back in the
  foreground with no status. The tab's command is the login-shell wrapper that
  `task new` gives it, so a shell is left there once the agent exits.
- **Then it closes the tab**, as `task finish` closes a task's: with the app
  open, the tab named after the card, with `tab.close`; then, with the app open
  or closed, each terminal still labelled for it in herdr-core, with `hc kill`,
  which covers a tab the app shows under another name. Opening the app after
  that shows no tab for it.
- **The clean exit archives the session in the Claude app.** With Remote
  Control on, Claude Code archives its session in the Claude app's list as it
  exits. `hc kill` hangs up and then escalates, which can skip that, so it
  never ends a live agent: when the agent has not exited 30 seconds after
  `/exit`, or a terminal in the tab runs a program that reports no status, or
  that hc cannot answer for, it ends nothing and leaves the tab open, saying
  so, and exits non-zero. The session's transcript is not touched, so
  `claude --resume` still opens it.
- **Only the card's own write-up tab** is put away. The build tab, other
  cards' write-up tabs and the terminal `task start` was run in stay open.
- **It refuses to run in the write-up tab itself** (`$HC_TERMINAL_ID` is one
  of its terminals), where it would wait on its own turn. It changes nothing
  then.
- **It needs `jq` and `hc`**, and stops before it changes anything without
  either, or when neither herdr-core nor the app can list the space's tabs.
  It changes no file on the machine.

### Finishing a task

Once a task's pull requests have merged, one command ends it. ocnus's
watch runs it once it has recorded the merge, and no agent runs it (see
[Hand-offs](#hand-offs)). So you run it only for a task the watch left, such
as one it refused.

```sh
ocnus task finish <space> <card>
```

- **ocnus's watch ends an idle agent first.** When the agent in the
  task's tab is idle, its turn over, the watch ends it as `task close` ends
  one (see [Putting the write-up away](#putting-the-write-up-away)): `/exit`,
  then up to 30 seconds for the tab's own shell to come back. It never kills
  an agent, and never waits on one that has started a turn since it looked.
  Once no agent runs in the tab, it runs `task finish` as below, with the
  Herdr app open or closed. With the tab closed, or the agent already exited,
  it sends nothing. When the agent does not exit, has started a turn, or a
  program in the tab reports no status, or when `task finish` refuses, the
  task is left as it is, and the merged row's flags say what is in the way,
  as `task not finished: its agent did not exit` or `task not finished:`
  followed by what `task finish` named, its lines joined by `; `. So
  `task log <space> <card>` shows it under the row. The watch does not try
  again: run `task finish` yourself once you have dealt with it.

- **It removes what `task start` made**: each of the task's worktrees, the
  task's branch in each repo, and the task's folder with its `CLAUDE.md` and
  `AGENTS.md` links. Then it closes the task's tab, the one named after the
  task in its space.
- **Run it anywhere, the task's own tab included.** It works from the space's
  folder, so it can remove the worktree it was run in. Closing the tab is the
  last thing it does, so from the task's own tab everything else is done, and
  said, before the tab closes. When it is the space's last tab, Herdr asks
  first, since closing it closes the space. When `jq` is missing or no such
  tab is open, it says so and leaves the tab.
- **With the Herdr app closed, it ends the task's terminals** in herdr-core
  instead: each live one labelled `ocnus.space=<space>` and
  `ocnus.tab=<task>`, as `task start` labels it, with `hc kill`, and the
  one it runs in last (`$HC_TERMINAL_ID`), since ending that one ends the
  command. It names each one as it ends it. When none is labelled for the
  task, or `hc` or `jq` is missing, it says so and ends nothing.
- **It finds the task from the card**, as the folder `tasks/<card>-…` that
  `task start` made, without asking Linear. A card with no task on this
  machine stops it, and nothing is changed.
- **It checks every repo of the task before it removes anything**, and
  removes nothing when that would lose work. It names every problem in every
  repo in one go, then says that nothing was removed:

  | It stops for | It names |
  |---|---|
  | Changes that are not committed: staged, unstaged or untracked | each file, as `git status` shows it |
  | Commits on the branch that are not in the remote's default branch, pushed or not, such as a fix pushed to the branch after its pull request merged | each commit |
  | Git-ignored files that the repo's setup does not make again (see [What a repo provides](#what-a-repo-provides)), such as `.env` or notes in an ignored `docs/` | each file |
  | Anything in the task folder outside its worktrees | each one |
  | A worktree that is locked, or not on the task's branch | the worktree |

- **Merged means in the default branch's history**, where a merge commit puts
  a pull request's commits. A pull request merged by squash or rebase leaves
  them out, so its task is refused, which loses nothing.
- **It fetches each repo first.** A repo that cannot be fetched is checked
  against what is local, with a warning, which can only make it refuse.
- **Ignored files the repo's setup makes again**, such as `node_modules`, are
  removed with the worktree without a word. Without `just`, or in a repo with
  no `made-by-setup` recipe, every ignored file counts as work, and it says
  why.
- **It forces nothing.** `git worktree remove` keeps git's own refusal, and
  the branch is deleted only while it is still on the commit that was
  checked.
- **It leaves the rest alone**: the branch on the remote, the card in Linear
  and the card's hand-offs, so `task log` still shows the card.
- **To throw away a task it refuses**, remove it by hand: in each repo run
  `git worktree remove --force <space folder>/tasks/<task>/<repo>` and
  `git branch -D <branch>`, then delete the task's folder and close its tab.

### The chain

A card that `task start` held starts by itself once the cards that block it
are done: ocnus's watch starts it, with `task start`, as you would, so you
do not come back for it. That is the chain. It is on until you turn it off
(see [Starting blocked cards](#starting-blocked-cards)).

```sh
ocnus task ready <space>
```

- **At a merge, the watch starts the cards the merge frees.** Once it has
  recorded a card's merge and finished its task (see [Hand-offs](#hand-offs)),
  it asks Linear once for the cards that card was blocking: the ones its
  relations of the kind blocks name. When the merge closed the card it was
  sliced from, as the merge of a card's last open slice does, the cards that
  card was blocking come with them. It runs
  `ocnus task start <space> <card>` for each one that is ready.
- **A card is ready when four things hold.** It is in a not-started status,
  where your approval puts it (Todo in Lab, Ready for Dev in PHY), so a card
  in Backlog is never started. Its team is in a space's teams. Its
  description has a Specification and a Plan, as `ocnus linear section`
  writes them; a heading inside a code block does not count. And every card
  that blocks it, or the card it was sliced from, is in a completed status: a
  canceled blocker still holds it. A card under another parent card is ready
  by the same four.
- **A sliced card starts through a slice.** A ready card that has sub-issues
  starts through the first one, in the order they were made, that is not
  started, done or canceled, as breakdown picks one. That slice has to be
  approved, with a Specification and a Plan of its own, and `task start`
  still holds it while a card that blocks it is not done. A slice that waits
  in its own right is judged as a card of its own, so the watch runs no
  `task start` for one it can see is not ready.
- **It starts in the space of its team**: the merged card's own space when
  that space's teams hold the card's team, or else the one space that lists
  the team. A card whose team more than one other space lists is left, since
  the watch cannot tell which one you mean.
- **It starts from what is merged.** `task start` fetches each repo and cuts
  the branch from its default branch on `origin`, so the card starts from
  the default branches as they are after the merge. There is no limit on how
  many cards start at once.
- **`task log` shows what it started and what it left.** Each card started,
  and each card left, with why, goes on the merge's flags, in Linear's order:

  ```
  flags: ABC-123 was started; ABC-131 was started, the first open slice of ABC-130; ABC-124 was not started: ABC-121, in In Review, still blocks it; ABC-125 was not started: it has no Plan
  ```

  A card that is started, done or canceled already does not wait, so it is
  not named. The flags hold 2,000 characters, and end with `...` when there
  was more to say.
- **What it cannot be sure of, it leaves, and says so.** A card with more
  than 20 relations in Linear, or whose parent has, may have a blocker that
  was not read, and a card with more than 20 sub-issues a slice that was not
  read. A card that has a task in the space already, or whose merge is
  recorded there, is not started again, whatever Linear says of it. A
  `task start` that stops is named with what it said. When the merged card
  has more than 10 relations of its own, the flags say that some cards were
  not looked at, and when Linear cannot be asked, that none were looked for.
  None of this stops the merge from being recorded.
- **The catch-up starts what a merge missed.** A start is missed when `task
  start` stopped, Linear could not be asked, the chain was off, or the last
  blocker was closed with no merge to see, such as by hand in Linear.
  `ocnus task ready <space>` asks Linear for the cards of the space's
  teams that are in a not-started status, 20 to a question, with their
  blockers, and starts each one that is ready, by the same rules, in
  that space. It prints a line for each card started and each card left,
  with why, and exits non-zero when a card that was ready could not be
  started. It needs herdr-core, a team for the space and a Linear key, and
  says which is missing.
- **The watch runs the catch-up every half hour.** Each pass runs it for
  every space that has a team once its last one began 30 minutes ago or
  more, which `~/.config/ocnus/merges/.ready` says. So Linear is asked
  once for each space each half hour, while no more than 20 of its cards
  wait, not each minute, and a ready card
  starts within about half an hour, whatever freed it. With no card waiting
  on its merge, the launchd agent's wake starts the watch for a catch-up
  that is due, and the watch ends once it has run it. The watch names no
  space, so it leaves a card whose team more than one space lists. What it
  found is in its terminal, which `hc attach ocnus-merges` shows while it
  runs, and is recorded nowhere: a card that starts records its own start.
- **With no Linear key saved, the watch looks for no card**, at a merge or at
  the catch-up, and says nothing of it.
- **A worktree's copy of ocnus refuses `task ready`**, since it starts
  cards.

## Agent settings

Each of the four profiles, the two phase profiles and the two dev profiles,
runs on a model and an effort of its own, kept in
`~/.config/ocnus/settings.json` (`OCNUS_HOME` picks another
`~/.config/ocnus`). It is not Herdr's `settings.json`, nor Claude Code's.

```sh
ocnus profile ls [--json]
ocnus profile set <profile> <model|effort> <value>
```

| Profile | Kind | What starts on it | How the values reach it |
|---|---|---|---|
| `write-up` | phase profile | the agent `task new` starts, for the write-up phase | `--model=` and `--effort=` on its `claude` command |
| `build` | phase profile | the agent `task build` starts, for the build phase | the same |
| `reviewer` | dev profile | the `ocnus-reviewer` subagent, for work on ocnus itself | written into its file in `~/.claude/agents` |
| `verifier` | dev profile | the `ocnus-verifier` subagent, the same | the same |

- **`install` makes the file**, with every profile on Opus at `xhigh` effort,
  and `update` makes it again when it is missing. Neither changes a file that
  is there, even one that is not valid settings.
- **`profile ls` shows each profile's model and effort**, and what starts on
  it. `--json` prints them as one line for programs, with the models and
  efforts there are to choose from; the settings button reads it.
- **`profile set` changes one value**, and the file then holds it. It takes a
  model that is one of claude's aliases (`fable`, `opus`, `sonnet`, `haiku`)
  or a full model name like `claude-opus-5-5` or `claude-opus-5-5[1m]`, an
  effort of `low`, `medium`, `high`, `xhigh` or `max`, and one of the four
  profiles. Anything else is refused, saying what it takes, and the file is
  left as it was. With no file yet, it makes one that names every profile.
- **The next agent starts with it.** A change reaches the next `task new` or
  `task build`, not an agent that is already running. `--model=` and
  `--effort=` beat the phase profile's own `model:` and your own Claude Code
  settings; only `CLAUDE_CODE_EFFORT_LEVEL` beats the effort.
- **A profile or a value the file leaves out is Opus at `xhigh`**, and so is
  every profile when there is no file.
- **A file that is not valid settings stops `task new` and `task build`**
  before an agent starts, and says what in it is wrong: not JSON, a profile
  that is not one of the four, or a model or effort it does not take.
  `profile ls` and `profile set` stop the same way, and `ocnus status`
  reports it as a problem. Fix the file, or move it aside to go back to the
  defaults.
- **The dev profiles, the reviewer and the verifier, are written, not
  linked.** A subagent runs on the model and effort in its own file, and the
  Agent tool cannot give it an effort. So a clone of ocnus writes
  [../.claude/profiles/](../.claude/profiles/)`ocnus-reviewer.md` and
  `ocnus-verifier.md` into `~/.claude/agents`, with `model:` and
  `effort:` from the settings file and a comment naming the source, at
  `install`, at `update`, and at each `profile set` for one of them. It
  replaces or removes only a file with that comment: one of your own of the
  same name is left alone, and named. `ocnus status` lists each as
  `written`, `stale`, `missing` or `skipped`. Their names start with
  `ocnus-`, so they do not take the place of a `reviewer` of your own. An
  npm install writes neither, since only a clone works on ocnus.
- **It needs `jq`.** Without it `profile` stops and says so, and `task new`
  and `task build` stop only when there is a file to read.
- **Another harness**, named by `OCNUS_HARNESS`, starts with no model or
  effort, as before, and the file is not read.

### The settings button

On the `default` layout, the tab bar is a row: Herdr's tabs, which take the
room and drag the window as before, then the settings button at the right end.

- **The button is a cog.** Hover it to see that it opens ocnus's
  settings; a screen reader says the same.
- **A click opens a popup** with a row for each of the four profiles: its
  name, its model and its effort. Hover a name to see what starts on it.
- **A click on a model or an effort lists the choices**: claude's aliases,
  and the profile's own model when it is a full name, or the five efforts.
  Picking one runs `ocnus profile set`, then reads the profiles again, so
  the popup shows what the file now holds and `ocnus profile ls` agrees.
  The next `task new` or `task build` starts with it.
- **Below the profiles, a row for each of five settings**, each with its
  two values and the one it is set to marked: the breakdown approval, on or
  off ([The breakdown approval](#the-breakdown-approval)), Start blocked
  cards, which is the chain, on or off
  ([Starting blocked cards](#starting-blocked-cards)), archiving, on or off
  ([Archiving merged cards](#archiving-merged-cards)), test runs, share or
  queue ([Test runs one at a time](#test-runs-one-at-a-time)), and billing,
  subscription or API key ([Billing](#billing)). With nothing in the settings
  file, they show the defaults: the approval on, the chain on, archiving off,
  the test runs sharing and billing on the subscription. Hover a name to see
  what it does.
- **A click on the value a setting is not set to sets it**, with
  `ocnus approval --breakdown on|off`, `ocnus chain on|off`,
  `ocnus linear archive on|off`, `ocnus tests share|queue` or
  `ocnus billing subscription|api`.
  Then the popup reads the profiles and the settings again, all at once, so
  it shows what the file now holds, and the command says the same. The rest
  of the file stays as it was.
- **What ocnus refuses shows in the popup**, in its words, such as a
  settings file that is not valid settings, and the file is left as it was.
  A message that several reads gave shows once. A setting ocnus could not
  read shows neither value, and cannot be clicked.
- **It works nothing out itself.** The profiles, their values and the choices
  come from `ocnus profile ls --json`, and a change is made with
  `ocnus profile set`. The five settings come from
  `ocnus approval --json`, `ocnus chain --json`,
  `ocnus linear archive --json`, `ocnus tests --json` and
  `ocnus billing --json`, and are set with
  those commands. The mod reads no file, so the button and the command
  always agree. When `ocnus` is not on Herdr's `PATH`, it runs the copy
  the mod is linked from.

### Archiving merged cards

The settings file also says whether a merged card is archived in Linear, as
`"archive": true` or `false` beside `"profiles"`. Linear's free plan makes no
new card once 250 are not archived, and a done card stays in its team's lists
until Linear's own auto-archive takes it, months later.

```sh
ocnus linear archive [on|off|--json]
```

- **It is off until you turn it on.** With no `"archive"` in the file, or no
  file, archiving is off, and `install` and `update` never write one. With it
  off, a merged card stays in Done, and the merge asks Linear nothing more.
- **`linear archive` says whether it is on.** `--json` prints the same as one
  line for programs, with the file it is kept in:
  `{"file":"…/settings.json","archive":false}`, so a mod can read it.
- **`linear archive on` and `linear archive off` set it**, and leave the
  profiles as they are. Anything else is refused, saying what it takes, and
  the file is left as it was. With no file yet, `on` or `off` makes one that
  names every profile on the defaults. An `"archive"` that is not `true` or
  `false` makes the file not valid settings, which `linear archive`,
  `profile`, `task new`, `task build` and `ocnus status` all say.
- **With it on, recording a merge archives closed cards.** Once the merge's
  hand-off has moved the card to Done, the card is archived, and then every
  other card of the space's teams that is in a completed or canceled status,
  such as Done, Canceled or Duplicate. Each is one `issueArchive` call, without
  `trash`: an archived card still opens by its ID, and can be restored from its
  team's archive. Every page of closed cards is listed before one is archived,
  up to 50 pages of 100; past that, the next merge archives the rest.
- **A sliced card is archived with its slices, once all are closed.** A card
  with a parent or sub-issues belongs to a family: the parent and its
  sub-issues. Since archiving a card archives its sub-issues with it, a family
  is archived only when the parent is closed and is no one's sub-issue, every
  one of its sub-issues is closed and has none of its own, and it has at most
  50 of them. Then each slice is archived, and then the parent. The merged
  card's family is asked about after the merge's moves, so the merge of a
  parent's last open slice, which closes the parent, archives the whole
  family. The other closed cards are taken a family at a time: Linear is
  asked about each family once, in one more question, however many of its
  cards are listed, and a slice whose parent is open is left without asking.
  A family that stays has a note for each of its cards listed, saying why,
  such as `ABC-20 was not archived in Linear: it has 1 of its 2 slices still
  open (ABC-21)`.
- **Archiving never stops the merge.** The hand-off is recorded first, and a
  card that is not archived is a note on stderr naming it and why: no Linear
  key saved, a key without Write permission, Linear out of reach, a card
  that is not in a closed status, or a family with a card still open. The
  first call Linear refuses or cannot answer ends the archiving for that
  merge, naming the card it was on, even part way through a family, since
  every card after it would fail the same way, and the next merge goes on
  with it. A last line says how many other closed cards were archived,
  counting each card of a family.
- **In Herdr, the settings button shows it and turns it on or off** with a
  click, through these commands (see [The settings button](#the-settings-button)).
- **In a worktree**, `./cli/ocnus linear archive`, alone or with `--json`,
  reads as the installed copy does; `on` and `off` are refused.

### Test runs one at a time

The settings file also says how the runs of ocnus's own tests on this
machine, `npm test` in a clone of ocnus or a worktree of one, use its
processors, as `"tests": "share"` or `"queue"` beside `"profiles"`.

```sh
ocnus tests [share|queue|--json]
ocnus tests ls [--json]
```

- **They share until you choose otherwise.** With no `"tests"` in the file,
  or no file, the runs share, and `install` and `update` never write one.
  Sharing, runs going at the same time run one case per processor between
  them, through `test-runs` in `~/.config/ocnus`.
- **`tests` says which is set.** `--json` prints the same as one line for
  programs, with the file it is kept in:
  `{"file":"…/settings.json","tests":"share"}`, so a mod can read it.
- **`tests share` and `tests queue` set it**, leaving the profiles and
  `"archive"` as they are. Anything else is refused,
  naming both, and the file is left as it was. With no file yet, either makes
  one that names every profile on the defaults. A `"tests"` that is not
  `"share"` or `"queue"` makes the file not valid settings, which `tests`,
  `profile`, `linear archive`, `task new`, `task build` and `ocnus status`
  all say.
- **With `queue`, a run waits its turn.** A run that starts while another is
  going prints that it is waiting, and how many runs are ahead of it, again
  each time that number changes, and starts no case until none that started
  before it is going. Then it takes the processors as a run that shares does,
  so that alone it has them all. Runs that wait start in the order they
  started, and a run with `OCNUS_TEST_JOBS` set waits its turn too, then
  runs that many cases at a time.
- **A run stopped part-way lets the next one start.** After Ctrl-C, the run
  waiting behind it starts at once, though a case the stopped run had going
  runs to its end and keeps its processor until then. After `kill -9`, the
  run waiting finds that the one ahead has gone, and starts.
- **Each run reads the setting as it starts**, with `jq` alone, so a run that
  is already going, or waiting, keeps to what it started with. A run that
  does not find `"queue"` there, with no file, no `jq` or a file that is not
  valid settings, shares.
- **`tests ls` lists the runs going**, from `test-runs` in
  `~/.config/ocnus`, in the order they started, which is the order the
  waiting ones get their turns, under the setting's sentence as `tests` says
  it. A line names its run's card, such as `LAB-241`, when the run was
  started in a task's folder, in a worktree there or in the folder itself,
  and its folder's name otherwise, such as `ocnus` for a clone. Then it says
  how the run is going, in one of four words: `sharing` the processors,
  `waiting` its turn, `its turn`, for the first run going with `queue`,
  which has the processors, or `OCNUS_TEST_JOBS`, for a run with that set.
  Last come how long ago the run started, its wait for a turn included, such
  as `13m 02s ago`, and how many processors it holds now out of the
  machine's, such as `5/10 processors`: one for each case it has going, so a
  run with `OCNUS_TEST_JOBS` set can hold more than there are.
- **`old mode` marks a run started before the switch** that still goes the
  way it started, since a run reads the setting only as it starts. With
  `queue`, it is a run sharing the processors, or running with
  `OCNUS_TEST_JOBS`, beside a run that started before it; with `share`, a run
  still waiting its turn. A run that waited its turn under `queue` and now
  has the processors reads `its turn`, and is not marked. The mark changes
  nothing: it says why a run still shares, or waits, after the switch.
- **With no run going, `tests ls` says so in one line**, with the setting's
  sentence. A run whose process has gone, as after `kill -9`, has no line,
  and its entry stays in the pool until a test run removes it: `tests ls`
  only reads. When it cannot read the settings or the pool, or has no `jq`,
  it says why in one line, as `tests` does, and exits non-zero.
- **`tests ls --json` prints the same as one line** for programs:
  `{"file":"…/settings.json","tests":"queue","cpus":10,"note":null,"runs":[…]}`,
  with `note` `"No test runs going"` when there are none. Each run is
  `{"number","pid","name","card","folder","state","doing","mark","tip","age","slots","holds"}`:
  `card` is null outside a task, `state` is `share`, `wait`, `jobs` or
  `turn`, and `doing` gives its words, `mark` is `"old mode"` or null, and
  `tip` says what the mark means, `age` is how long ago the run started, as
  text, and `holds` is its `slots` out of `cpus`, such as `"5/10"`.
- **In Herdr, the settings button shows it and switches it** between share
  and queue with a click, through these commands (see
  [The settings button](#the-settings-button)).
- **In a worktree**, `./cli/ocnus tests` and `./cli/ocnus tests ls`, each
  alone or with `--json`, read as the installed copy does; `share`, `queue`
  and `run` are refused.
- **`tests run <command>` is something else**: it runs a test command,
  whole suite or part, in any repo, and records the test run in the host's
  readings while recording is on (see [Recording the host](#recording-the-host)).
  The build phase's skills run every test command through it. A run of
  `npm test` through it shares the processors, or waits its turn, as it
  does run alone.

### The breakdown approval

The settings file also says whether breakdown, the last step of the write-up
phase, asks you to approve each card, as `"approval": {"breakdown": true}` or
`false` beside `"profiles"`. It is an object so that a later approval gets a
key beside `breakdown`.

```sh
ocnus approval [--json | --breakdown on|off]
```

- **It is on until you turn it off.** With no `"approval"` in the file, or no
  file, or an `"approval"` that leaves `breakdown` out, it is on, and
  `install` and `update` never write one. With it on, breakdown asks you to
  approve the card and waits for your answer, as in
  [Writing the card up](#writing-the-card-up).
- **`approval` says whether it is on.** `--json` prints the same as one line
  for programs, with the file it is kept in:
  `{"file":"…/settings.json","approval":{"breakdown":true}}`.
- **`approval --breakdown off` and `approval --breakdown on` set it**, and
  leave the profiles, `"archive"` and `"tests"` as they are. Anything else is
  refused, saying what it takes, and the file is left as it was. With no file
  yet, either makes one that names every profile on the defaults. An
  `"approval"` that is not an object, that names an approval other than
  `breakdown`, or whose `breakdown` is not `true` or `false`, makes the file
  not valid settings, which `approval`, `profile`, `linear archive`, `tests`,
  `task new`, `task build` and `ocnus status` all say.
- **With it off, breakdown approves a card it has no doubt about.**
  `sdlc-breakdown` runs `ocnus approval --json` when it gets to the
  approval, so the setting as it is then is the one it goes by, not the one
  when the card was started. With it off, it writes the Breakdown, makes the
  sub-issues when the card is sliced, records its `done` hand-off as an
  approval, whose summary and `approved: setting` line say the
  setting gave it (see [Hand-offs](#hand-offs)), and runs
  `ocnus task start` itself, without asking. Recording it moves the card
  as your approval does. `task handoff` refuses that line while the approval
  is on, so a card the setting did not approve cannot be logged as one.
- **A doubt still waits for you.** With it off, breakdown still asks, and
  waits, when it has a doubt to raise: a card it cannot cut that is large, one
  with more than six slices, which looks like several cards, or a sub-issue
  that looks too big to stay one piece. The questions define and plan ask
  earlier in the write-up wait for you too. When breakdown cannot read the
  setting, such as when the file is not valid settings, it asks you, and
  says why.
- **In Herdr, the settings button shows it and turns it on or off** with a
  click, through these commands (see [The settings button](#the-settings-button)).
- **In a worktree**, `./cli/ocnus approval`, alone or with `--json`,
  reads as the installed copy does; `--breakdown on` and `--breakdown off`
  are refused.

### Billing

The settings file also says which account every agent `task new` and
`task build` start runs on, as `"billing": "subscription"` or `"api"` beside
`"profiles"`: your Claude subscription, or an Anthropic API key you save for
ocnus. Claude Code sessions you start yourself keep their own login
either way.

```sh
ocnus billing [--json | api | subscription]
ocnus billing key
```

- **It is the subscription until you choose otherwise.** With no
  `"billing"` in the file, or no file, it is the subscription, and `install`
  and `update` never write one. On the subscription, `claude` starts through
  `env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN`, so it runs on the
  subscription you signed in to with `/login` (see
  [ocnus's variables](#ocnuss-variables)).
- **`billing key` saves an Anthropic API key**, as the line
  `ANTHROPIC_API_KEY=…` in ocnus's env file, as `linear key` saves the
  Linear key: it asks for the key without showing it, or reads it from stdin,
  and never takes it as an argument. Every other line of the file is kept,
  and the file is left readable by you alone. A linked env file, or one in a
  git repo, is left alone, and it says which line to add yourself. It takes
  only a key that starts `sk-ant-`, followed by letters, digits, `-` and `_`,
  and does not check it with Anthropic.
- **`billing` says which is set**, and whether a key is saved, never the key
  itself. `--json` prints the same as one line for programs, with the file it
  is kept in: `{"file":"…/settings.json","billing":"subscription","key":true}`.
- **`billing api` and `billing subscription` set it**, and leave the
  profiles, `"archive"`, `"tests"` and `"approval"` as they are. Anything else
  is refused, saying what it takes, and the file is left as it was. With no
  file yet, either makes one that names every profile on the defaults.
  `billing api` with no key saved says that `task new` and `task build` stop
  until one is. A `"billing"` that is not `"subscription"` or `"api"` makes
  the file not valid settings, which `billing`, `profile`, `linear archive`,
  `tests`, `approval`, `task new`, `task build` and `ocnus status` all
  say.
- **On `api`, the agent runs on the saved key.** `claude` starts with
  `--settings={"hooks":{…},"apiKeyHelper":"OCNUS_HOME='…' '<repo>/cli/ocnus'
  billing key --print","statusLine":{…}}` after its profile's flags: one
  `--settings=` holds the helper, the `statusLine` (see
  [The Usage section](#the-usage-section)) and the hooks: the one behind
  the agent's permission prompts and, while the host is recorded, those
  that mark its time. Claude Code runs the helper to get the key, and
  takes a key from it ahead of the `/login` sign-in, so its `/status` shows
  the API key, and it starts without asking whether to use it. The key is in no argument given to `claude`, `hc` or
  `herdr-app`, and in no agent's environment: `billing key --print` prints it
  to Claude Code alone, read from the env file. `env` still keeps an exported
  `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` out, since either would come
  before the helper.
- **On `api` with no key saved, `task new` and `task build` stop** before an
  agent starts, and say to run `ocnus billing key`.
- **A change reaches the next agent started.** One already running keeps the
  account it started on: the helper prints the saved key whatever is set when
  Claude Code asks, and an agent started on the subscription has no helper.
  What its session uses is recorded as on the account it started on, so
  `task log` says which each cost is: at API prices, or spent on the key.
- **The profiles' model and effort hold either way.** The
  `ocnus-reviewer` and `ocnus-verifier` subagents bill as the session
  they run in. Another harness, named by `OCNUS_HARNESS`, starts as it
  always has.
- **A Claude Code signed in to a Console API key** with `/login` uses that key
  whatever billing says, since Claude Code takes it ahead of anything
  ocnus sets.
- **`ocnus status` shows it**, below the Linear key: which is set, and
  whether a key is saved. On `api` with no key saved, it lists that as a
  problem, saying to run `ocnus billing key`, and exits non-zero (see
  [Keeping a machine up to date](#keeping-a-machine-up-to-date)).
- **In Herdr, the settings button shows it and switches it** between
  subscription and API key with a click, through `billing subscription` and
  `billing api` (see [The settings button](#the-settings-button)). The key is
  saved in a terminal, with `ocnus billing key`: the button never asks
  for it. Switched to API key with no key saved, the next `task new` or
  `task build` stops until one is, and `ocnus status` says so.
- **In a worktree**, `./cli/ocnus billing`, alone or with `--json`, reads
  as the installed copy does; `api`, `subscription`, `key` and `key --print`
  are refused.

### Starting blocked cards

The settings file also says whether the chain is on, as `"chain": true` or
`false` beside `"profiles"`: whether ocnus's watch starts each card once
the cards that block it are done (see [The chain](#the-chain)).

```sh
ocnus chain [on|off|--json]
```

- **It is on until you turn it off.** With no `"chain"` in the file, or no
  file, it is on, and `install` and `update` never write one.
- **`chain` says whether it is on.** `--json` prints the same as one line for
  programs, with the file it is kept in:
  `{"file":"…/settings.json","chain":true}`.
- **`chain off` and `chain on` set it**, and leave the rest of the file as it
  is. Anything else is refused, saying what it takes, and the file is left as
  it was. With no file yet, either makes one that names every profile on the
  defaults. A `"chain"` that is not `true` or `false` makes the file not
  valid settings, which every command that reads the file says, and
  `ocnus status` too.
- **With it off, the watch starts no card.** After a merge, it asks Linear
  nothing about the cards the merge frees, and it runs no half-hourly
  catch-up. A card `task start` held waits in Todo until you start it, and
  `task start` says so as it holds one. `ocnus task ready <space>` still
  starts every ready card when you run it. Turned on again, the watch's next
  catch-up, once its last one is half an hour old, starts what became ready
  meanwhile.
- **The watch reads the setting at each merge and at each pass**, so a change
  holds from the next one.
- **In Herdr, the settings button shows it as Start blocked cards**, and
  turns it on or off with a click, through these commands (see
  [The settings button](#the-settings-button)).
- **In a worktree**, `./cli/ocnus chain`, alone or with `--json`, reads
  as the installed copy does; `on` and `off` are refused.

### The Usage section

On the `default` layout, the Usage section sits in the sidebar above Memory
and CPU, and is as small: how much of your Claude subscription's usage limits is
used, and when each resets, so you can pace the agents without leaving
Herdr.

```sh
ocnus usage [--json]
```

- **Two rows, one for each limit**: `5-hour` and `Weekly`, each with how much
  of it is used, as a percentage and a bar, and when it resets, in this
  machine's time: the clock alone on the same day, as `3:40pm`, the weekday
  too within six days, as `Tue 9am`, and the date further away. A bar
  changes colour from 75% used, and again from 90%.
- **The reading comes from the agents ocnus starts.** Claude Code hands a
  status line command the subscription's limits each time it updates the
  status line, which it does as the agent works. On either account,
  `task new` and `task build` start `claude` with a `statusLine` in
  `--settings=` that runs `ocnus usage record <space> <card> <phase>
  <account>`, which saves the two limits, and when it read them, to
  `~/.config/ocnus/usage.json`, and adds what the session has used to
  `~/.config/ocnus/cost.db`, as that card's, for `task log` (see
  [Hand-offs](#hand-offs)). The account is what billing is on as the agent
  starts. It prints nothing, so the agents' status line is blank, and it
  takes the place of a status line of your own in those agents alone. A
  status line with no limits in it, as before an agent's first answer or
  on an API key, leaves the last reading as it was. It sets no
  `refreshInterval`: a timer would save an idle agent's old limits as a new
  reading.
- **What a session used is counted from its transcript.** Each time, `usage
  record` reads the whole lines Claude Code has added to the session's
  transcript since the last time, and to its subagents' transcripts, and
  counts each model turn's input, output, cache read and cache write tokens
  once, whatever number of lines its message was written on. The cost is
  the rise in `cost.total_cost_usd`, which Claude Code hands it with the
  limits. A session's first reading counts nothing it did before, as when it
  was continued or copied. A reading is saved whole, in one transaction,
  and only when no other reading of the session was saved since it began.
  Without `jq` or `sqlite3`, or when the file cannot be written, nothing is
  recorded and the agent works as before.
- **So it is as fresh as the last turn of an agent ocnus started**, and
  matches Claude Code's own `/usage` then. While no agent works it ages: a
  reading older than ten minutes says how old it is, as `read 12m ago`, and
  a limit whose reset has passed since shows no number, and when it reset.
  Claude Code sessions you start yourself are not read, since their settings
  are your own.
- **With no reading, one line says so** in place of the numbers: no reading
  yet, as before the first agent on the subscription has answered, a file
  that cannot be read, or both limits reset since the last reading. The rest
  of the sidebar works as before.
- **On `api` there is none**: an agent on an Anthropic API key has no usage
  limits to hand its `statusLine`, so the section keeps the last reading,
  ageing. `ocnus usage` says billing is on the API, and what the agents
  ocnus started on an API key have spent: today, from midnight, with the
  card that has spent the most today and how much, and this week, from
  Monday at midnight, both in this machine's time, with how many cards the
  week's spend is for and how many of them have merged, their latest
  hand-off `done` with `merged` next. It goes by the day each reading was
  saved on. Work an agent did on the subscription is in none of it. The
  section does not show it.
- **It reads every 30 seconds** while the window can be seen, with
  `ocnus usage --json`, and works nothing out itself: each reset time, the
  reading's age and the line to show with no numbers come from the command.
  When `ocnus` is not on Herdr's `PATH`, it runs the copy the mod is linked
  from. `--json` prints one line for programs:
  `{"file":"…/usage.json","read_at":…,"age":"3m","stale":false,"five_hour":{"used":42,"resets_at":…,"reset":false,"resets":"3:40pm"},"seven_day":{…},"note":null,"spend":null}`.
  `spend` is null on the subscription, and on `api`
  `{"today":{"usd","text","top":{"space","card","usd","text"}},"week":{"usd","text","from","cards","merged"}}`,
  where `top` is null with nothing spent today and `from` is Monday's date.
- **It needs `jq`.** Without it `ocnus usage` stops and says so, and an
  agent's `usage record` saves nothing.
- **In a worktree**, `./cli/ocnus usage`, alone or with `--json`, reads as
  the installed copy does, the cost file attached read-only; `usage
  record` is refused, with an agent's words or without.

## Recording the host

ocnus can keep a record of how hard the host, the machine it runs on,
works while its agents are open. Then whether the machine holds the work
back can be read afterwards, without watching it happen. It is off until you
turn it on, and works on macOS only.

```sh
ocnus host                    # whether recording is on, and what it has
ocnus host on                 # turn recording on
ocnus host off                # turn it off, and delete every reading
ocnus host report [<period>]  # how often CPU, memory and disk were at their limit, what used the most, and where the steps' time went
ocnus host report --card <space> <card> --json  # what the host recorded while each of a card's steps ran, as JSON for programs
ocnus tests run <command>     # run a test command, and record the test run
```

- **On and off.** `host on` makes `~/.config/ocnus/host/`, with the
  readings in `readings.db` there, and recording is on while that folder is
  there. It checks first that the machine is a Mac, and that `sqlite3`, `jq`
  and Herdr's `hc` are installed. `host off` stops the recorder and deletes
  the folder, every reading with it, each agent's share and the work it
  names, the test runs and their shares, and the marks of the agents' time,
  their splits and the waits on the model, included. The hand-offs are kept elsewhere, in `ocnus.db`, so
  `host off` never touches one. Each says so when recording is already on
  or off.
- **The recorder** is one terminal in herdr-core, called `ocnus-host`,
  running `ocnus host record`. `hc attach ocnus-host` shows it.
  `host on`, `task new`, `task start` and `task build` start it while
  recording is on, so it starts with the first agent. hc lets one live
  terminal hold a name, so there is never a second one. An agent never waits
  on it: when it cannot start, the agent starts anyway, and nothing is said.
  Its terminal has no `herdr.space` label, so the Herdr app never shows it as
  a tab, and no parent, so it goes on when the tab that started it closes.
- **Only while an agent is open.** Before each reading it asks herdr-core for
  the terminals labelled with one of your spaces, and counts an agent open
  while its terminal's shell has a child: once the agent ends, its tab holds
  a login shell alone. With none open, it exits without a reading. It also
  exits when the host folder has gone, and when `hc kill` hangs it up.
- **Ocnus's agents apart from the rest.** Every process under a
  terminal labelled with one of your spaces is ocnus's: its shell,
  whether an agent is running there or its tab holds its shell alone, the
  agent, and everything the agent runs, such as a test run. A reading keeps
  their CPU and memory apart from everything else on the host, which is one
  number each, and the recorder's own CPU apart from both. A process that
  leaves its terminal, such as one launchd takes over when its parent exits,
  counts in the rest from then on, as a task's containers do.
- **Each agent's share, and its work.** With each reading go the shares of
  the terminals labelled with one of your spaces, one each: the CPU and
  memory of every process under that terminal, the agent and every command
  it started, such as a test run, included. A process is under the first
  terminal that reaches it, so none counts toward two, and the shares add up
  to the reading's `cpu_agents` and `mem_agents_mb`. A tab that holds its
  shell alone has a share too, marked as not open. Each share names its
  terminal's work, from what herdr-core and the hand-offs say:
  - **its card**, the terminal's `ocnus.card` label, which `task new`
    and `task start` give it, when that is a card ID;
  - **its phase**, the write-up phase when its tab, its `ocnus.tab`
    label, is named after the card, as `task new` names it, and the build
    phase otherwise, as `task start` names the tab after the task;
  - **the step that card is in**, from its latest hand-off in its space: the
    step it names as next when it is done, and its own step otherwise. It is
    left empty when it is not one of the phase's steps, as for a write-up tab
    still open once `task start` has started the build phase.

  hc is asked for a terminal's labels once, with its process. The step is
  read once a reading, with one `sqlite3` that opens `ocnus.db`
  read-only, so the recorder never changes a hand-off, and never makes the
  store when there is none.
- **Working or waiting.** Each reading counts the agents open as working
  or as waiting, and each share says whether its agent was working. An
  agent is working while it takes its turn, and waiting while it is open
  but its turn has ended, it waits on you in its tab, it hit an error, or
  it has reported no status. That is the status herdr-core gives its
  terminal, `working` or else `idle`, `done`, `blocked`, `error` or none,
  read from the same list of each space's terminals the recorder asks hc
  for before every reading, so it asks hc for nothing more. A tab that
  holds its shell alone is not open, so it is neither, whatever its status.
- **Each agent's time, split in three.** While recording is on, `task new`
  and `task build` start `claude` with Claude Code hooks in `--settings=`,
  which mark the agent's time, for the first start and for
  `task build --continue`. They are in the one `--settings=` that holds the
  agent's `statusLine` (see [The Usage section](#the-usage-section)), and
  on `api` its `apiKeyHelper` too. Each hook runs
  `cli/host-mark <mark> <file>`, which appends one line, `<mark> <time>`, to
  the file, with the time in seconds since 1970, to the millisecond, from
  `perl`'s `Time::HiRes`. The file is
  `~/.config/ocnus/host/marks/<space>/<card>.<phase>`, one for each
  card's phase, which every session of that phase appends to; the space's
  folder is made with the flag. Another harness gets no hooks, and neither
  does an agent while recording is off or with no `perl`.

  | Mark | Claude Code's hooks | What follows it |
  |---|---|---|
  | `start` | `SessionStart`, as the session starts or is continued | The rest, with no tool running |
  | `prompt` | `UserPromptSubmit` | Waiting on the model, with no tool running |
  | `pre` | `PreToolUse` | On the host, while one tool or more runs |
  | `post` | `PostToolUse`, `PostToolUseFailure` | Waiting on the model, once no tool runs |
  | `ask` | `PermissionRequest` | The rest, until the next tool's end: the human is asked |
  | `stop` | `Stop`, `StopFailure`, `SessionEnd` | The rest, with no tool running |

  - **`host-mark` holds nothing of the work.** It never reads its stdin,
    where Claude Code gives a hook the prompt, the reply, or what a tool was
    called with and gave back, so none of it can reach the file. It prints
    nothing, since what a `SessionStart` or `UserPromptSubmit` hook prints
    goes into the agent's context, and it always exits 0, since a
    `PreToolUse` hook that exits 2 stops the tool. It writes only while the
    file's folder is there, so after `host off` it writes nothing, and only
    the six marks above. One run takes about 10 ms.
  - **The split.** With each reading, for each terminal whose agent is open
    and has a card and a phase, one `awk` replays that phase's marks file
    from its start, so the recorder keeps nothing between readings, and
    splits the seconds the reading covers. Each `pre` raises a count of
    tools running, and each `post` lowers it, never below 0: while it is
    above 0, the agent is on the host. At 0, from a `post` or a `prompt`, it
    waits on the model. An `ask` is the rest until the next tool's end, and
    `start` and `stop` are the rest. A `prompt`, `start` or `stop` puts the
    count at 0, so a session ended in the middle of a tool leaves none
    running. The step is the share's, and the rest is the reading's seconds
    less the other two, so the three add up to the time the agent was open.
    An agent with no marks file, as one started in another harness or while
    recording was off, has no split, nor does a tab that holds its shell
    alone.
  - **Known limits.** No hook marks a permission being given, so a tool
    that asked for one is the rest from the ask to its end. Auto mode's
    check on a tool call counts as time on the host, and so does all the
    time a subagent works, which is one tool call of its agent's. A tool
    whose end is never marked counts as on the host until the next
    `prompt`, `start` or `stop`.

  Each split is a row of the table `splits`:

  | Column | What it holds |
  |---|---|
  | `at` | The `at` of its reading |
  | `card`, `phase`, `step` | The agent's work, as its share names it |
  | `host_secs` | The seconds of the reading the agent was on the host, to the millisecond |
  | `model_secs` | The seconds of the reading it waited on the model, to the millisecond |

  - **Each wait on the model.** The same `awk` gives each wait on the model
    that ended in the reading's seconds, after the reading before and by
    this one. A wait starts as the agent comes to wait on the model, with a
    `prompt`, or a `post` that leaves no tool running, and ends as it stops
    waiting, with a `pre`, an `ask`, a `start` or a `stop`. As the file is
    replayed from its start, a wait that began before the reading keeps its
    real start, and one that spans readings is written once, by the reading
    it ends in. One that ends where no reading is taken, as while the
    machine sleeps, or has not ended by the last reading, as when the
    agent's tab is closed while it waits, is not written. Its work is the
    split's.

  Each wait is a row of the table `model_waits`, in the same transaction as
  its reading:

  | Column | What it holds |
  |---|---|
  | `card`, `phase`, `step` | The agent's work, as its split names it |
  | `started`, `ended` | When the wait started and ended, in seconds since 1970, to the millisecond |
- **Nothing starts with the machine.** No launchd agent, login item or cron
  job starts the recorder, and its terminal has no `--keep`, so nothing
  brings it back after a restart. It starts again with the next agent. (The
  launchd agent that `install` writes wakes only ocnus's watch on the
  merges.)
- **A reading every 10 seconds** holds numbers only, each worked out from
  the change since the reading before:

  | Column | What it holds |
  |---|---|
  | `at`, `secs` | When it was taken, in seconds since 1970, and the seconds before it that it covers |
  | `agents` | How many agents were open |
  | `working`, `waiting` | How many of those were working, taking their turn, and how many were waiting: their turn had ended, they waited on you, they hit an error, or they had reported no status; empty in a reading from before they were counted |
  | `cpu_busy`, `cpu_system` | The share of all cores' time that was busy, and the share spent in the system |
  | `cpu_p`, `cpu_e` | How busy the performance and the efficiency cores were, on a Mac that has both; empty on one that has not |
  | `cpu_self` | The CPU recording itself used, every tool it ran included, as a share of all cores |
  | `cpu_agents`, `cpu_rest` | The share of all cores' time that ocnus's agents used, everything in their terminals included, and the share everything else used; the recorder's own is in neither |
  | `mem_pressure` | macOS's memory pressure: 1 normal, 2 warning, 4 critical |
  | `mem_used_mb`, `compressed_mb` | Memory used, as Activity Monitor's Memory Used counts it, and the memory the compressor holds |
  | `mem_agents_mb`, `mem_rest_mb` | The memory ocnus's agents hold, as the sum of their processes' resident memory, and the rest of the memory used |
  | `swap_used_mb`, `swap_ins`, `swap_outs` | Swap in use, and the pages swapped in and out |
  | `disk_read_kb`, `disk_write_kb` | What every disk read and wrote |
  | `disk_free_pct` | The share of the disk holding your home folder that is free |
  | `net_in_kb`, `net_out_kb` | What the network interface in use took in and sent; empty when it is not the one in use the reading before |
  | `net_wifi` | 1 when the interface in use is the Wi-Fi, 0 when it is another, such as a wired one; empty when the host is offline |
  | `net_resent_pct` | The share of the TCP bytes sent that had to be sent again |
  | `wifi_rssi`, `wifi_noise` | The Wi-Fi's signal and noise, in dBm; empty when the host is not on Wi-Fi |
  | `on_battery`, `low_power` | 1 when the host runs on its battery, and when Low Power Mode is on, 0 when not |
  | `thermal` | macOS's thermal state: 0 nominal, 1 fair, 2 serious, 3 critical, when the host slows itself down to cool |
  | `cores` | How many cores the reading counted, so that a share of all cores' time can be made CPU time again |

  Offline, every network column is empty, and power and heat are still
  read. A value that cannot be read is empty, and the rest of the reading is
  kept.

  Each share is a row of the table `shares`:

  | Column | What it holds |
  |---|---|
  | `at` | The `at` of its reading |
  | `card` | The card the agent works on, as `LAB-150`; empty when its terminal's label is not a card ID |
  | `phase` | `write-up` or `build`; empty with no card |
  | `step` | `define`, `plan` or `breakdown` in the write-up phase, `build`, `review` or `pr` in the build phase; empty when the card is in none of its phase's steps |
  | `open` | 1 when its agent was open, 0 when its tab held its shell alone |
  | `working` | 1 when its agent was working, 0 when it was waiting or not open; empty in a share from before they were told apart |
  | `cpu` | The share of all cores' time its processes used, as `cpu_agents` counts it |
  | `mem_mb` | The memory its processes held, as `mem_agents_mb` counts it |

  It comes from macOS's own tools, run as you: `ps` for the agents'
  processes and their memory, one `osascript` that asks the kernel for each
  core's ticks and for the CPU time of each of the agents' processes, with
  that of the children it has waited for, so that a test run's short-lived
  processes count, and asks macOS for the Wi-Fi interface's signal and noise,
  the thermal state and Low Power Mode, `vm_stat`, `sysctl`, `ioreg` and
  `df`, `scutil --nwi` for the interface in use, `netstat` for its bytes,
  `nettop` for each process's TCP bytes sent and sent again, `pmset` for the
  power source, and bash's own count of the CPU the recorder has used. A gap
  of over 30 seconds, such as the machine sleeping, gives no reading: the
  next one starts from the new sample.
- **Each test run.** The build phase's skills run every test command
  through `ocnus tests run`, whole suite or part, as in
  `ocnus tests run npm test`, in ocnus and in every other repo of a
  space. It runs the command as it is: its output goes straight through, it
  gets the stdin, and it exits as the command did. While recording is on,
  with a card named and in one of the space's repos, it records the test
  run. Otherwise, or without `sqlite3`, `perl` or macOS's `time`, it runs the
  command and records nothing.
  - **Its card and repo.** `task build` names the card and the space to its
    agent, as `OCNUS_CARD` and `OCNUS_SPACE`, so that every command
    the agent runs has them; the env file cannot set them. The repo is the
    one whose git common dir the folder it runs in has, so a run in the
    task's worktree, in the repo's own checkout or in a worktree made to
    check a test on the default branch is that repo's, named by its folder.
  - **What it measures.** It runs the command under macOS's `time -l`, as a
    job, which says how long it took, to 0.01 s, the CPU it and everything
    it waited for used, and the largest process's peak memory, whatever the
    run's length, so a run between two readings is there too. While the job
    runs, `ps` every second adds up the memory of all its processes, and the
    most it held at once is the larger of that and time's peak. bash leaves
    Ctrl-C ignored in a job it starts, so `perl` puts it back, and the job
    stops as the command run alone would.
  - **The fingerprint of its command.** Before the job starts,
    `/usr/bin/shasum -a 256` hashes the command's arguments, each ended by a
    NUL, and the first 15 hex digits of the hash, as a number, are the run's
    `cmd`. The same arguments give the same number, and the
    command's text cannot be read back from it. It is all that is kept of
    the command line. `shasum` runs as part of watching the run, so its CPU
    is in the run's `watch_secs`; without it, `cmd` is empty and the run is
    still recorded.
  - **Its row** goes in the table `test_runs` as it starts, and gets its end
    and its figures when the job ends, or on Ctrl-C, `TERM` or a hangup,
    which go on to the command first. A run whose process has gone with no
    end, as after `kill -9`, is ended by the recorder at its next reading, as
    cut short, with the CPU the recorder counted of it as its CPU, or none
    when it counted none.

  | Column | What it holds |
  |---|---|
  | `card`, `repo` | The card, as `LAB-150`, and the repo, by its folder's name |
  | `started`, `ended` | When it started and ended, in seconds since 1970; no end while it runs |
  | `secs` | How long it took, to 0.01 s |
  | `cpu_secs` | The CPU its command, and everything that command waited for, used; for a run cut short, what the recorder counted of it, and empty when it counted none |
  | `mem_mb` | The most memory its processes held at once |
  | `watch_secs` | The CPU watching it used, which counts as recording's own |
  | `pid` | Its job's process, by which the recorder tells a run that has gone |
  | `cut` | 1 when the recorder ended it, 0 otherwise |
  | `cmd` | The fingerprint of its command; empty in a run from before they were kept |
- **Each test run's share.** With each reading go the shares of the test
  runs going then, one each. The recorder reads the test runs with no end
  from `test_runs` before it walks the processes, and a run's share is the
  CPU and memory of its job and every process under it, worked out as a
  terminal's share is. A process is under the first run that reaches it,
  and only a process under a terminal counts, so a run's share is part of
  its agent's share, never beside it, and a run with no process under a
  terminal has no share. A process that exited counts once: its time is
  taken away again from the run only when the process that waited for it
  is in that run.
  - **The rest of a run that ended.** A run that ends between two readings
    used CPU after the first of them, and by the second none of its
    processes is left to show it. So the reading after its end gives it the
    rest: the CPU its row says it used,
    less what the readings counted of it, never below 0, with the most
    memory it held at once as its memory. It gets the rest once, and a run
    that starts and ends between two readings gets all its CPU that way. A
    run that was going at the reading before with nothing counted of it,
    as one under no terminal, gets no rest.
  - **What was counted** of each run going is kept in the recorder's
    sample file until the next reading, as numbers: what the readings gave
    it, on top of what its processes had used by the first sample that saw
    them, when that gave no reading, as the first of the recorder's run
    does. A run that was going before the recorder started does not count
    that time in the reading after its end. A run the recorder cuts short
    gets what was counted of it as its CPU.

  Each run's share is a row of the table `run_shares`:

  | Column | What it holds |
  |---|---|
  | `at` | The `at` of its reading |
  | `run` | The `id` of its run in `test_runs` |
  | `cpu` | The share of all cores' time its processes used, as `cpu_agents` counts it; in the reading after its end, the rest of its CPU |
  | `mem_mb` | The memory its processes held; in the reading after its end, the most it held at once |
- **What a reading never holds**: another app's name, a command line, a
  file's contents, a window title, a prompt or a reply, and no address, host
  or site reached, or the network's name: the Wi-Fi is never asked which
  network it has joined. The agents' processes are known by number alone,
  and a process outside their terminals counts only in the rest: not even
  its number is written down, and the recorder never asks for its time.
  `nettop` lists every process with its bytes; their names are dropped as
  they are read, and their numbers and bytes are kept in the recorder's
  memory until the next reading, never in a file. Whatever else a tool
  prints is never kept. Every column is a number but the card, phase and
  step of a share, a split and a wait on the model, and a test run's card
  and repo, and those hold only the values
  ocnus gives them: a card ID, `write-up` or `build`, one of that
  phase's steps, and the name of one of the space's repos. Any other value,
  such as a label that is not a card ID, is left empty. The space's name and
  the tab's are never kept, and nothing of a test run's command line but its
  fingerprint, nor its folder or its branch: time's file holds numbers, and
  goes with the run. A marks file holds a mark and a time a line, and
  nothing of what the agent was given or did; its space and card are only
  in its path.
- **Safe on a work computer.** It needs no admin rights and runs no `sudo`,
  `powermetrics` or `wdutil`: the CPU time it asks for is that of your own
  processes alone. It sends nothing off the machine: the network it reads
  is the traffic already there. Readings older than 90 days are deleted,
  with their shares, their splits and their test runs' shares, the waits on
  the model that ended then, the test runs that started then, and the marks
  files untouched for 90 days, when
  the recorder starts and every hour of readings. A reading takes about a quarter of a
  second of CPU, and watching a test run about 20 ms of CPU a second while
  it runs, for one `ps` and the sums, and about 20 ms once, for the
  fingerprint of its command, so recording uses well under 1% of the CPU,
  all cores together, and `host report` says how much it used, watching
  the test runs included.

`host report` takes the period it reports on:

| Period | Covers |
|---|---|
| none | The last 7 days, as `7d` does |
| `<n>d`, `<n>h` | That many days or hours back from now, like `7d` or `12h` |
| `2026-11-29` | That day, from midnight in your time zone; today ends now |
| `2026-11-01..2026-11-29` | Those two days and every day between them |

Anything else, such as a day that does not exist like `2026-02-30`, is
refused. It says how much of the period was recorded and how much was
missing, then, for each of CPU, memory and disk, how long and how much of the
recorded time it was at its limit. A line for each day follows, with the same
figures.

- **At its limit** means the CPU was at least 90% busy across all cores,
  memory pressure was at warning or critical, or under 10% of the home
  folder's disk was free.
- **Time with no reading is shown as missing, never as idle.** That is the
  time no agent was open, as well as when the machine slept or recording was
  off. A period with no readings at all says so.

Then come the steps, the phases and the test runs that used the most:

- **The 10 steps and the 10 phases that used the most CPU time** in the
  period, and **the 10 of each that held the most memory at once**. Each is
  one card's own, such as LAB-150's build step or its write-up phase. A
  step's CPU time is its shares' CPU, as a share of all cores, over the part
  of each reading in the period, on that reading's cores, and a phase's is
  its steps' together. Its memory is the most its shares held in one
  reading. Beside each is how long it ran: the recorded time it was in.
- **The 10 test runs that used the most CPU time**, of those that started in
  the period, and **the 10 that held the most memory at once**, each named by
  its card, its repo and when it started, with how long it ran. A run the
  recorder cut short says so, and is ranked by the CPU the recorder counted
  of it, or by its memory alone when it counted none; one still going says
  that in place of its time.
- **With no step, phase or test run in the period**, as when no agent was
  tied to a card, the report says so in place of the lists. With some, a
  list that has none says `none recorded`.

Then comes where the steps' time went:

- **All agents**: their time on the host, waiting on the model and the
  rest, from the splits in the period, each reading's split counted for the
  part of the reading in the period, as the report counts a reading. With
  it is how long they were open, which the three add up to.
- **The 10 steps open longest**, each one card's own, such as LAB-152's
  build step, with the same: how long its agents were open with a split,
  and its three parts, each to the second.
- **How many steps had no split**: steps open in the period with no split,
  as of an agent started in another harness or while recording was off.
  With no split in the period, or a store made before the splits, the
  report says no step was split.

```
The host from 2026-11-22 17:20 to 2026-11-29 17:20 (7d)
  recorded   9h 41m of 7d 00h
  missing    6d 14h, shown as missing, not idle: no reading was taken then
  CPU        at its limit 2h 03m, 21.2% of the recorded time (at least 90% busy across all cores)
  memory     at its limit 0s, 0.0% of the recorded time (memory pressure at warning or critical)
  disk       at its limit 0s, 0.0% of the recorded time (under 10% free on the disk holding the home folder)
  recording  used 0.22% of the CPU, all cores together, on average

By day:
  ...

Steps that used the most CPU time:
  LAB-150 build step       CPU time 1h 12m, ran 2h 40m
  LAB-149 review step      CPU time 22m 05s, ran 51m 10s
Steps that held the most memory at once:
  LAB-150 build step       memory 3412 MB, ran 2h 40m
  LAB-149 review step      memory 1890 MB, ran 51m 10s
Phases that used the most CPU time:
  LAB-150 build phase      CPU time 1h 31m, ran 3h 48m
  LAB-151 write-up phase   CPU time 9m 40s, ran 1h 05m
Phases that held the most memory at once:
  LAB-150 build phase      memory 3412 MB, ran 3h 48m
  LAB-151 write-up phase   memory 1204 MB, ran 1h 05m
Test runs that used the most CPU time:
  LAB-150 ocnus 2026-11-29 14:02 CPU time 6m 10s, ran 2m 05s
  LAB-149 ocnus 2026-11-28 10:41 CPU time 5m 58s, ran 2m 01s
Test runs that held the most memory at once:
  LAB-150 ocnus 2026-11-29 14:02 memory 1830 MB, ran 2m 05s
  LAB-149 ocnus 2026-11-28 10:41 memory 1795 MB, ran 2m 01s

Where the steps' time went:
  all agents               open 3h 31m: on the host 1h 02m, waiting on the model 1h 49m, the rest 40m 00s
  LAB-150 build step       open 2h 40m: on the host 51m 20s, waiting on the model 1h 22m, the rest 26m 40s
  LAB-149 review step      open 51m 10s: on the host 10m 40s, waiting on the model 27m 00s, the rest 13m 30s
  1 step had no split, as an agent's time is split only when it starts in Claude Code while recording is on
```

`ocnus host report --card <space> <card> --json` gives what the host
recorded while each of a card's steps ran, as one line of JSON for a
program, such as one that draws the CPU under a card's timeline, so that a
slow step can be set beside how busy the host was then. The report in words
takes no card, and this form takes no period. At the top of the JSON:

| Key | What it holds |
|---|---|
| `space`, `card` | The space and the card asked for, the card ID in upper case |
| `recording` | `true` while recording is on, `false` while it is off |
| `steps` | Each time the card was in a step, oldest first; `[]` for a card with no hand-offs |

Each of the `steps`:

| Key | What it holds |
|---|---|
| `run` | Which run of the card it is in, as `task log --json` numbers them: each `task new` starts one |
| `step` | The step's name, such as `plan` |
| `start`, `end` | When the card came into the step and when it left it, in UTC, in the form of `at` in `task log --json`, as `2026-11-29T09:10:00Z`; for the step the card is in now, `end` is now |
| `seconds` | The seconds from `start` to `end`, the time the step waited on you included |
| `open` | `true` for the step the card is in now, `false` for one that has ended |
| `readings` | How many readings have seconds inside the step; `0` when none was taken in it |
| `recorded` | How many of the step's seconds those readings cover; the rest of `seconds` has no reading |
| `points` | The readings, oldest first, 60 at most; `[]` when there are none |

Each of a step's `points`:

| Key | What it holds |
|---|---|
| `start`, `end` | The time the point stands for, in UTC: a reading's own, as far as it is inside the step, or, in a step that is thinned, one of the step's 60 equal parts |
| `seconds` | The recorded seconds the point stands for: the reading's seconds inside the step, or, in a step that is thinned, those of every reading in the part |
| `cpu_busy` | The share of all cores' time that was busy, as a percentage to one decimal, from the readings' `cpu_busy` |
| `mem_used_mb` | The memory used, in MB, from the readings' `mem_used_mb` |
| `mem_pressure` | `normal`, `warning` or `critical`, from the readings' `mem_pressure` |

- **A step** is each time the card was in it: hand-offs of one step in a
  row, from the hand-off before the first of them to the last. They are the
  times `task log` gives, from the same view of the hand-offs, so the two
  cannot disagree, and the time the step waited on you is inside it. A card
  that went from its build step to its review step and back has two entries
  for its build step. `task new` and `task start` take no time in
  `task log`, so they have no entry, and the time between your approval and
  `task start` is in no step.
- **The step the card is in now** runs to now and is `open`, with its
  readings so far. It is the step whose question waits on you or was just
  answered, or the step the latest hand-off names as next, when an agent
  runs it: `task new` names define, and `task start` the build step. A card
  that is approved and not yet started, one whose step failed, and one
  whose pull requests have merged are in no step, so none of their steps is
  open.
- **The figures are the whole host's**, as each reading holds them, and
  not the card's own share: another card's test run that kept the CPU busy
  shows in this card's step too. A reading that starts before the step or
  ends after it counts only for its seconds inside the step, as the report
  counts a reading in a period, so a reading that two steps share is in
  both.
- **A step with 60 readings or fewer** comes back reading by reading, a
  point each.
- **A step with more is thinned** to 60 points at most. Its time is cut
  into 60 equal parts, to the second, and each part with a reading in it
  gives one point, with the part as its `start` and `end`. Its `cpu_busy`
  and `mem_used_mb` are the average over the part's recorded seconds, each
  reading counted for its seconds in the part, and its `mem_pressure` is
  the worst in it. Every reading counts toward a point and none is dropped:
  the points' `seconds` add up to the step's `recorded`. A reading that two
  parts share counts toward each, for its seconds in it.
- **Time with no reading has no point**, so it is never given as idle or as
  0. In a step given reading by reading, the time between two readings that
  do not meet has no point. In a thinned step, a part with no reading gives
  no point, and one recorded for some of its seconds says how many in its
  `seconds`. A step with no reading at all, such as one from before
  recording was turned on, has `readings` 0, `recorded` 0 and no points. A
  figure that no reading in a point had is `null`, never 0.
- **With recording off**, `recording` is `false`, and the steps are still
  listed, each with no readings, since `host off` deleted them. Either way
  it is JSON a program can read, so it can show "not recorded" in place of
  an empty chart: for a card when `recording` is `false`, for a step with
  `readings` 0, and for the time between two points.
- **At any point in a card's life.** The steps come from the hand-offs and
  the readings alone, so the form answers while a step is under way, and
  after the card's pull requests have merged and its task is finished, for
  as long as the readings are kept: 90 days. A card with no hand-offs is
  not refused: it has no steps, as in `task log --json`.
- **A request it cannot make sense of is refused**, with a message on
  stderr that says what was wrong, exit 1 and nothing on stdout, so that a
  program never reads words as JSON: `--card` without a space and a card,
  `--card` without `--json`, `--json` without `--card`, a period or any
  other word beside them, a space that does not exist, a card that is not a
  card ID, and hand-offs or readings that cannot be read.

Its one line, cut short and set out over several: a define step given
reading by reading, a build step of an hour thinned to parts of a minute,
with 3 minutes of it not recorded, and a review step under way with no
reading yet.

```
{"space":"my-space","card":"LAB-150","recording":true,"steps":[
 {"run":1,"step":"define","start":"2026-11-29T09:00:00Z","end":"2026-11-29T09:00:40Z","seconds":40,"open":false,"readings":4,"recorded":40,"points":[
  {"start":"2026-11-29T09:00:00Z","end":"2026-11-29T09:00:10Z","seconds":10,"cpu_busy":35.5,"mem_used_mb":11803,"mem_pressure":"normal"},
  {"start":"2026-11-29T09:00:10Z","end":"2026-11-29T09:00:20Z","seconds":10,"cpu_busy":39.8,"mem_used_mb":11806,"mem_pressure":"normal"},
  ...]},
 ...
 {"run":1,"step":"build","start":"2026-11-29T09:10:00Z","end":"2026-11-29T10:10:00Z","seconds":3600,"open":false,"readings":341,"recorded":3410,"points":[
  ...
  {"start":"2026-11-29T09:34:00Z","end":"2026-11-29T09:35:00Z","seconds":60,"cpu_busy":75.0,"mem_used_mb":12748,"mem_pressure":"normal"},
  {"start":"2026-11-29T09:38:00Z","end":"2026-11-29T09:39:00Z","seconds":60,"cpu_busy":91.8,"mem_used_mb":13904,"mem_pressure":"warning"},
  ...
  {"start":"2026-11-29T10:09:00Z","end":"2026-11-29T10:10:00Z","seconds":50,"cpu_busy":92.2,"mem_used_mb":14089,"mem_pressure":"warning"}]},
 {"run":1,"step":"review","start":"2026-11-29T10:10:00Z","end":"2026-11-29T12:00:00Z","seconds":6600,"open":true,"readings":0,"recorded":0,"points":[]}]}
```

- **In a worktree**, `./cli/ocnus host`, `./cli/ocnus host report` and
  `./cli/ocnus host report --card <space> <card> --json` read as the
  installed copy does; `on`, `off` and `record` are refused.

## What a repo provides

ocnus knows nothing about how a repo is built or run. A repo says so
itself, in a [justfile](https://just.systems) at its root, with recipes that
have the same names in every repo. ocnus only knows the names.

| Recipe | What it must do | Used by |
|---|---|---|
| `setup` | Make a fresh checkout ready to work in: install dependencies and anything else a new worktree lacks. Safe to run twice. Called with group names (`just setup athlete coach`), make ready only what those groups need, and fail with a clear message for a group the repo does not have. | `ocnus task start`, when `OCNUS_SETUP=1` |
| `made-by-setup` | Print what `setup` makes again, as patterns like `.gitignore`'s, one per line, such as `node_modules/`. Print nothing else, and change nothing. | `ocnus task finish`, which removes the git-ignored files these match with the worktree, and stops for any other ignored file |

```just
setup:
    npm install

# What setup makes again, so a task can throw it away.
made-by-setup:
    @echo node_modules/
    @echo dist/
```

- **`made-by-setup` says which ignored files are not work.** A task's
  worktree is checked out from the branch, so the recipe is the branch's own.
  It runs in the worktree, and its `@` keeps `just` from printing each line
  before it runs. A pattern that matches a folder matches everything in it;
  a folder it matches only part of is checked file by file. A repo without
  the recipe can still finish a task with no ignored files in it.

- **Only a justfile at the repo's own root counts**: `justfile`, `Justfile` or
  `.justfile`. One in a folder above is never used.
- **A repo with several codebases names its own groups**, such as `athlete`
  for a web app with the API and database it needs. A target like
  `app:athlete` reaches the recipe as `just setup athlete`. A repo with one
  codebase needs none: its `setup` takes no arguments.
- **`ocnus status` notes** each repo with no justfile or no `setup`
  recipe. A note is not a problem: tasks in that space still start, without
  setup.
- **`just` has to be installed** on the machine. Without it, tasks start
  without setup and `ocnus status` says so.
- **Say in the repo's docs how a fresh checkout is made ready.** While setup
  is off, the `sdlc-build` skill reads the repo's `CLAUDE.md`, `AGENTS.md` or
  `README` to learn what to install before it runs the tests, and installs
  that into the task's worktree. It installs only: it starts no app, server
  or database, and asks you when the tests need one running or a tool
  installed on the machine.

## ocnus's variables

ocnus reads a few environment variables. Each can be exported in your
shell, or written as a `NAME=value` line in ocnus's env file,
`~/.config/ocnus/.env`.

| Variable | What it sets |
|---|---|
| `LINEAR_API_KEY` | Your Linear API key. `ocnus linear key` writes this line for you. |
| `ANTHROPIC_API_KEY` | The Anthropic API key every agent runs on with billing on `api` (see [Billing](#billing)). `ocnus billing key` writes this line for you. Read from the file alone: an `ANTHROPIC_API_KEY` you export is never taken for it. |
| `OCNUS_HARNESS` | The harness: the command `task new` and `task build` start the agent with. `claude` when it is not set, which starts with a phase profile. Another harness starts as it is, with no profile. |
| `OCNUS_SQLITE` | The command that records hand-offs. `sqlite3` when it is not set. |
| `OCNUS_BRIEF_MODEL` | The model `task brief` has `claude` make a new brief on, at low effort. `haiku` when it is not set. A value that is not a model stops `task brief` before any model call. |
| `OCNUS_SETUP` | `1` makes `task start` run each repo's `setup` recipe. Off when it is not set, for now. |
| `HERDR_APP_HOME` | Herdr's folder. `~/.config/herdr-app` when it is not set. |
| `CLAUDE_CONFIG_DIR` | Claude Code's folder, where skills and phase profiles are linked and the dev profiles written, and where `task brief` finds the transcript of an agent's session. `~/.claude` when it is not set. |
| `OCNUS_HOME` | ocnus's own folder. `~/.config/ocnus` when it is not set. Export only: it says where the env file is, so the file cannot set it. |
| `OCNUS_LIVE` | `1` lets the copy of ocnus in a git worktree of its repo change the machine, for that run (see [Changing things](#changing-things)). Export only, best on the command line: the file cannot set it, so it is never left on. |
| `OCNUS_SPACE`, `OCNUS_CARD` | The space and the card `task build` names to its agent, so that every command the agent runs has them, and `ocnus tests run` records its test runs as that card's (see [Recording the host](#recording-the-host)). Set by `task build`: the file cannot set them, so a test run outside an agent's tab is never named a card. |

- **Use the file for anything a Herdr mod's run of ocnus needs.** Herdr
  starts a command without your shell's exports, so a variable set only in your
  shell profile is missing there. The file is read every time, wherever
  ocnus is started from.
- **A variable you export wins** over its line in the file, unless it is
  empty: an empty one counts as not set.
- **Of two lines for a name, the last is used**, so a line added at the end
  takes over.
- **The file is read, never run.** A line that is not `NAME=value` is skipped,
  and nothing in a value is expanded. These are allowed: `export` before the
  name, spaces around the `=`, one pair of quotes around the value, and a `#`
  comment after a value that has no quotes. Only ocnus's own variables are
  taken from it: the ones in the table, and any other whose name starts with
  `OCNUS_`. A line for anything else, such as `PATH`, is ignored.
- **The keys stay with ocnus.** The other variables are passed on to
  the programs ocnus starts, so they find the same folders it does. The
  Linear key from the file is not: it reaches only `curl`, on its stdin. Nor
  is the Anthropic key: it reaches only Claude Code, from
  `ocnus billing key --print`, which an agent's `apiKeyHelper` runs.
- **An agent's `claude` runs on your Claude subscription**, unless billing is
  on `api` (see [Billing](#billing)). `task new` and
  `task build` start `claude` through `env -u ANTHROPIC_API_KEY -u
  ANTHROPIC_AUTH_TOKEN`. Either variable, exported in your shell, would put
  the agent on the API instead of the subscription you signed in to with
  `/login`, since Claude Code takes them before that sign-in. They are taken
  out as `claude` starts, not by ocnus: `task new`'s agent starts in a
  login shell that reads your shell profile again, and that profile may
  export them. `CLAUDE_CODE_OAUTH_TOKEN`, a subscription token, reaches it as
  it is. Another harness starts with every variable, as it always has.
- **A Claude Code session's variables stay out of Herdr.** Run from inside
  Claude Code, as an agent runs it, ocnus has that session's variables,
  such as `CLAUDECODE` and `CLAUDE_CODE_CHILD_SESSION`. It runs `hc` and
  `herdr-app` without any variable whose name starts with `CLAUDE`, apart from
  `CLAUDE_CONFIG_DIR`, which reaches them as it is. Every other variable
  reaches them unchanged. This is because any `hc` command starts herdr-core
  when it is not running, and herdr-core keeps the environment it was started
  with until it is stopped. A `claude` in one of its terminals that sees
  `CLAUDE_CODE_CHILD_SESSION` says transcript saving is off and saves none, so
  a later `claude --continue` in that tab has nothing to resume.
  - An `hc` command that you or an agent run inside Claude Code, not through
    ocnus, can still start herdr-core with them. That is Herdr's to fix.
  - herdr-core started that way keeps them until it starts again. To give it
    a clean environment, run `hc server restart --fresh` from a terminal
    outside Herdr. Its terminals keep running.
- **Keep the file to yourself.** It holds your keys. `linear key` and
  `billing key` make it readable only by you; if you make it by hand, run
  `chmod 600 ~/.config/ocnus/.env`. A file ocnus cannot read stops every
  command, with a message saying so, rather than being skipped, and so does
  anything at `.env` that is not a file, such as a folder.
- **A linked env file, or one in a git repo, is left alone.** If `.env` is a
  link, for example into a dotfiles repo, or ocnus's folder is inside a git
  repo, as it is when GNU Stow links the whole folder into one, `linear key`
  and `billing key` save nothing and say so, so that the key does not land in
  that repo. Add the `LINEAR_API_KEY` or `ANTHROPIC_API_KEY` line yourself,
  once the repo ignores the file.

## Changing things

- Work from a git clone, not the npm install: clone the repo and run
  `cli/ocnus install` from it. A clone links Herdr to the working files and
  updates with `git pull`. If the machine was set up through npm first, remove
  the old links in `~/.config/herdr-app/mods` and `layouts` before installing
  from the clone, because existing links are never replaced.
- Edit files in the clone, not in `~/.config/herdr-app`: the links mean they
  are the same files.
- Herdr does not notice edits made through a link straight away. Run
  `ocnus update --no-pull` to refresh it without pulling.
- Run `herdr-app check herdr/mods/<name>` after editing a mod. The
  `jsconfig.json` and `.d.ts` files it writes into the mod's folder are
  git-ignored, and go with a task's worktree when the task finishes.
- A worktree's copy of the CLI, `./cli/ocnus` in a git worktree of this
  repo, runs only the commands that read: `help`, `status`, `space ls`,
  `space team <name>`, `profile ls`, `linear archive` (alone or with
  `--json`), `tests` (alone or with `--json`), `billing` (alone or with
  `--json`), `usage` (alone or with `--json`), `task ls`, `task log`,
  `task asks`, `host` and `host report`. Any other command stops
  before it changes anything, and says to run plain `ocnus` for a card's
  own steps, to write a test case to try the command, or to run it for real
  with `OCNUS_LIVE=1 ./cli/ocnus …`. Plain `ocnus` is never
  stopped.
- Herdr's shipped layouts and mods are read-only. To build on one, clone it
  (`herdr-app do layout.clone '{"name":"main","as":"<name>"}'`) and move the
  clone here.
