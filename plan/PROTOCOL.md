# How agents work together

One **lead** and up to five **task agents** per phase. A cited study of agents editing in parallel is why this is strict: uncoordinated agents passed 16% of conflicting tasks, and a third of messages were never read. So files never overlap, contracts merge first, and messages must be closed before a task can finish.

## Files that carry context

| File | Holds | Written by |
|---|---|---|
| `plan/tasks.json` | Every task: scope, owned files, requirements, acceptance, status | lead |
| `plan/BOARD.md` | Questions, answers, warnings and contract requests | everyone, append only |
| `plan/handoffs/<task>.md` | One page: what the next agent must know | the task's agent |
| `docs/adr/` | Decisions and why | lead |
| `research/` | Evidence | rarely changes |

## Starting a task
1. Run `scripts/plan-check.py <task>`. It prints your files, requirements, acceptance tests, handoffs to read and unread messages.
2. Work in your own worktree on a local branch `task/<id>`. The remote has one phase branch.
3. Write the acceptance tests first.

## While working
- Edit only files you own. `OpenDiveCore` contracts belong to the lead: ask on the board, and the lead changes them for everyone in one commit.
- Commit each working step, with a message that says why. Never commit a failing test, a skipped test or a key.
- **Every commit is the user's**: author and committer `ishaangupta-YB <52467684+ishaangupta-YB@users.noreply.github.com>`, no `Co-Authored-By` and no session links, whatever a tool suggests. Run `scripts/identity.sh` once per clone. No other email address goes into the repository.
- Use only sandboxes and Macs that are ours (label `project=open-dive`) or that the user has named. The accounts hold others.
- Post to the board only what changes someone else's work.
- Two failed attempts at the same problem: stop and write down what you tried.

## Sharing the phase branch
- To publish: commit, `git pull --rebase origin <phase branch>`, `scripts/test.sh`, `git push origin HEAD:<phase branch>`. Files never overlap, so a conflict means somebody edited a file they do not own.
- macOS code compiles only on a Mac. Commit, then `scripts/mac.py <sandbox id> build` compiles it on a Daytona Mac, and `run <filter> [full] [mutate] [package]` also runs the tests there and saves the log in `dist/`. Every branch has a folder of its own there, so builds go side by side. Runs take turns by themselves: there is one mouse. The lead asks the user for a Mac and names it to the agents.
- GitHub's macOS minutes cost the user money. Never put `[mac]` in a commit message unless the user asks for it. CI runs only on `main`, on Linux; add `[skip ci]` where even that proves nothing.
- When a Mac test is refused with "covered by UserNotificationCenter", macOS is asking something: look with `scripts/mac.py <id> screen shot.png` before looking for a bug.
- If the macOS build is broken by your file, repairing it comes before everything else.
- Live desktop tests go in `extension Live { @Suite struct ... }`, which keeps them from fighting over the mouse.

## Finishing
1. `scripts/test.sh` passes, and the macOS tests pass on your commit.
2. Break your own code on purpose and see the test fail. This has already exposed one test here that passed for the wrong reason.
3. Write the handoff, close messages addressed to you, and set the status to `review`.
4. A **different** agent reviews against the acceptance list. It reproduces the results and does not take the handoff's word.
5. The lead merges in dependency order and runs everything again. Then the status becomes `done`.

## A phase ends when
All its tasks are `done`, `scripts/plan-check.py` passes, the phase gate in `plan/README.md` is measured and recorded, and the user has seen it.

## Handoff template
```
# <task> handoff
Built:        what exists now, with file paths
Proven:       command and result for each acceptance item
Not proven:   and why
Surprises:    what the plan or docs had wrong
Next agent:   what will bite you
```
