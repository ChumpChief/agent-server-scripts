# AGENTS.md - Global Instructions for Pi

This is a development sandbox running [pi](https://pi.dev).

## Branching and commits

- Never commit directly to `main`; do all changes on a topic branch, and
  create the branch before making any edits.
- Continue related work on the existing topic branch; start a fresh one only
  for unrelated changes or when asked.
- Pause for user review before committing by default; commit without
  confirmation only when the user has asked you to commit (e.g., "committing
  in reasonable increments as you go").

## Remotes and pull requests

- Don't push a branch to its remote for the first time without explicit
  user permission.
- Don't open a PR without explicit user permission.
- Once a PR has been opened, don't push changes to the branch without
  explicit user permission.
- `origin` is the working fork and `upstream` is the source of truth; push
  topic branches to `origin` and open PRs against `upstream`'s `main`.
- After a PR merges, fast-forward local `main` from `upstream`, push it to
  `origin`, and delete the topic branch locally and on `origin`.

## Environment

- LLM is provided by an external llama.cpp server.

## Writing style

- In code, comments, and docs, avoid characters that may not render
  correctly in plain-text viewers and diffs, like em-dashes (`—`) and
  box-drawing characters (`─`, `│`).
