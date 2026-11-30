---
name: brief
description: Catch the human up on a session in no more than five lines, in three parts (the original task, what has happened so far and what you are working on right now). Use this whenever the human says "brief" or `/brief`, in any Claude Code session, whatever you are doing or waiting on, and at every needs-human stop in a step skill, which opens with a brief. It records nothing, is never an answer to a question, and never stops a run.
---

# Brief

When the human comes back to a long session, nothing in it says what the session is for or how far it has got. A brief says so in a few lines, so that they can answer or steer the session without scrolling back through it or opening the card.

A brief is not a step. It changes nothing, records nothing and ends nothing: once it is given, the session goes on as it was.

## The brief

No more than five lines, in three parts, each starting with its name in bold:

- **Task:** the original task, in one line.
- **So far:** what has happened so far, in one to three lines.
- **Now:** what you are working on right now, in one line.

Write each line in plain words, for someone who knows the work but has been away from it. Leave out what the human can't act on, such as which files you read. Give no more than the five lines: they can ask for more.

```
- **Task:** ABC-122, a Download CSV button on the orders page, under parent card ABC-100 Orders, in the Linear project Shop.
- **So far:** Written up, approved and started. The build step made the export in api and the button in web, in two commits, and the tests pass.
- **Now:** Checking the work against the card's Done when, item 2 of 3.
```

## Where each part comes from

### In a session entourage started for a card

The session's first message names a Linear card and an entourage space, and has you record each hand-off for them. After a long run your memory of how it started may be gone, but the card, its log and its commits are not. So read them again for each brief, rather than going from memory:

- **Task:** `entourage linear read <card>` gives the card's ask, in its title and its original description above the Specification, and, on lines of their own at the top, its parent card and its Linear project. Name the card, what it asks for, and its parent card and Linear project when it has them. When `entourage linear read` can't read the card, because no Linear key is saved or Linear rejected the key, read it with the Linear tools.
- **So far:** `entourage task log <space> <card>` gives each step recorded so far and how it ended. Once the task has started, the commits on the task's branch give what the build phase has made: `git log --oneline origin/<default branch>..HEAD` in each of the task's worktrees. What you say has happened agrees with both. Name the steps that are done and what came of them, not every row.
- **Now:** this comes from you: the step you are in and what you are doing in it, or the question you are waiting on.

### In any other session

- **Task:** the session's first request, in a line.
- **So far:** what the conversation has done, and the commits it made, in `git log`, when you are working in a repo.
- **Now:** what you are doing, or the question you are waiting on.

## A brief records nothing

A brief is not a hand-off, and not an answer. Never run `entourage task handoff` for one: not for the brief, and not for the word "brief". So `entourage task log` and the Steps panel read after a brief as they did before it, and a card that was waiting on the human still shows it is waiting. Write nothing on the card for it either.

## After a brief

A brief never stops a run. Once it is given, go on as you were:

- **You were waiting on a `needs-human` question.** "brief" is never an answer, and nor is `/brief`. Give the brief, with the question as what is happening now, and record nothing. Then ask the same question again, ending your message with the block the command printed when you recorded the question, without recording it again, and wait for the answer. When the human's message gives an answer as well as asking for a brief, give the brief, then take the answer as the step skill says.
- **You were in the middle of a step.** Give the brief, then carry on with the step where you left it, without waiting for a reply.
- **In any other session.** Give the brief, then go on with what you were doing, or ask again what you were asking.

## At a needs-human stop

Every `needs-human` stop in the six step skills, the `sdlc-*` ones, opens with a brief, as their section "The handoff block" says. It has the same three parts, and **Now:** is the question you are asking. It goes above the hand-off block in your message, and is in the session only: the hand-off you record holds what it always has.

```
- **Task:** ABC-122, a Download CSV button on the orders page, in the Linear project Shop.
- **So far:** Wrote the Specification and the Plan. The card is one piece.
- **Now:** Asking you to approve ABC-122 as written up, and whether to start its build phase now.
```
