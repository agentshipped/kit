# readonly-reviewer

A reviewer subagent that can read, search and list, and nothing else. It cannot edit a file or run a command, so a
review cannot change the code it reviews.

The whole agent is [eight lines](agents/reviewer.md):

```
---
name: reviewer
description: Read-only code reviewer. Use after any change touching more than one file.
tools: Read, Grep, Glob
---
Report findings as file:line - problem - why.
Do not edit files.
Say 'no findings' when there are none.
```

```
/plugin marketplace add agentshipped/kit
/plugin install readonly-reviewer@agentshipped
```

## Use it

Ask for it by name, `@agent-readonly-reviewer:reviewer`, or just ask Claude Code to review the last change with the
reviewer agent. Its description also lets Claude pick it after a change that touches more than one file.

## Example prompts

- `Use the readonly-reviewer agent to review src/index.js and src/store.js.`
- `Have the reviewer agent check which routes in src/index.js have no test.`
- `Give the reviewer agent the diff of my uncommitted changes and list its findings.` The agent cannot run git, so
  the main session hands it the diff.

Tried on a small Express demo repo with Claude Code 2.1.316.

## Measured

In the video, four passing tests sat on top of two planted bugs: a list route that accepted a limit one past its
maximum, and a delete of an unknown id that answered 200. The reviewer reported both from the diff. Two regression
tests went red, then green, the suite grew from four tests to six, and a second review said `no findings`.

## Without the plugin

Save [`agents/reviewer.md`](agents/reviewer.md) as `.claude/agents/reviewer.md` in your repo. There it is called
`reviewer`, and a project agent wins over a plugin agent of the same name.

## Other stacks

Nothing in it names a language. The tools line is the part that carries over: read, search, list; no edit, no
shell.

## Shown in

- [I planted two bugs behind four passing tests. A read-only agent found both](https://youtu.be/PlZRT3prO0g) · E030 · 2026-12-06 · [write-up](https://dev.to/agentshipped/a-read-only-subagent-found-2-bugs-behind-4-green-tests-129f)
