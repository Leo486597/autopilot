# autopilot

GitHub issues that run themselves, on Claude Code and GitHub Actions. An issue gets labelled, a Claude worker builds it
into a PR, a fresh Claude judge checks the PR against the issue and merges it. The owner is pinged only for what only
they can decide.

```mermaid
flowchart TD
  new["Issue opened by the owner"] --> assigned{"Assigned to someone?"}
  assigned -- yes --> human["Left to that person"]
  assigned -- no --> classify["triage: a model sets title and labels"]
  classify --> kind{"Buildable kind?"}
  kind -- no --> human
  kind -- yes --> slot{"A worker slot free?"}
  slot -- no --> sweep["Waits: the next worker to finish, or the daily sweep"]
  sweep --> slot
  slot -- yes --> worker["claude: a worker builds it<br/>draft PR, proof, self-review, ready"]
  worker -- "money, credentials, hard to undo" --> ask["needs: owner<br/>up to 3 questions"]
  ask -- "owner replies on the issue" --> worker
  worker -- "PR ready" --> judge["judge: asked, only that, safe, small, current<br/>plus the project's own checks"]
  judge -- "FAIL, first or second" --> worker
  judge -- "FAIL, third" --> owner["needs: owner + ping"]
  judge -- "UNSURE" --> vote{"2 of 3 fresh voters merge?"}
  vote -- no --> owner
  judge -- PASS --> merged["Merged, issue closed"]
  vote -- yes --> merged
```

- Each project keeps three thin workflow files that call the reusable workflows here, one settings file, and its label
  list. Everything else (the logic, the prompts) lives here and updates by tag.
- A project changes behaviour through settings, its own `CLAUDE.md`, prompt additions and two command hooks.
- Also included: a daily sweep, auto-merging `BASE` into PRs that a merge left conflicting, a project board kept in
  sync, a review list of what merged without the owner, and releases that start once a locked milestone is done.

**Settings that keep the loop moving**, each off (`0`) until a project sets it to `1` in `.github/autopilot.env`:

- **`TRUST_SAME_REPO_PRS`**: the worker may run code (node, pnpm, tests) on a PR whose branch is in the project's repo
  - such a branch can only be pushed by collaborators and the app, so the PR's code is the project's own
  - off: claude-code-action denies those commands when the PR's author isn't confirmed to have write access, the app included
  - a fork PR and a run on an issue stay as they are
- **`CARRY_PASS`**: a PASS carries over a merge of `BASE` into the PR when the PR's own diff is unchanged
  - own diff: from its merge-base with `BASE` to its head, compared by `git patch-id --verbatim`
  - unchanged, and every check green after up to 10 min: the judge posts "PASS carried from <sha>", skips the model, and merges
  - changed, a check red or still running, or GitHub won't give the diff: the model judges as usual
  - a check that hasn't started yet doesn't count: set `CHECKS_WORKFLOW` or `REQUIRED_CHECK` so the judge waits for CI
- **`FIX_ALL_PRS`**: a judge FAIL on a PR a person opened goes to the worker, as on an agent's PR
  - back to draft and `@claude fix`, up to twice; a third FAIL goes to the owner
  - off: the FAIL card stays on the PR for whoever opened it

**See it run:** [autopilot-example](https://github.com/Leo486597/autopilot-example), a tiny project on this flow.

- [Issue #2](https://github.com/Leo486597/autopilot-example/issues/2) there ran itself.
- The agents built it into [PR #3](https://github.com/Leo486597/autopilot-example/pull/3) and merged it.

**Set up, customize, upgrade:** [AGENTS.md](AGENTS.md). It is written for the coding agent that will do the setup, so
the quickest path is to point yours at it: _"set up https://github.com/Leo486597/autopilot in this repo, following its
AGENTS.md"_.

Needs: a GitHub App for the agents to act as, and a Claude token (`claude setup-token`). [MIT licence](LICENSE).
