---
name: Upstream sync
about: Move this fork to a newer alloy-rs/evm2 commit
title: "Sync with alloy-rs/evm2 <short sha>"
labels: []
---

## Target

- Current base and pin: `<base>`, `<pin>`
- Target: alloy-rs/evm2 `main` at `<sha>` (<date>)
- Fork branch and pull request: `<branch>`, #<n>
- Engine pin change in megaeth-labs/mega-evm: <link>

## Before rebasing

- [ ] Forward sweep: every upstream commit after the current base has a verdict (taken with this sync,
      picked onto the current series, watch, does not reach the engine, or low).
- [ ] Each carried patch (listed in `next/evm2-fork.md` of megaeth-labs/mega-evm) is kept, dropped
      because upstream has it, or rewritten.
- [ ] Our pull requests to upstream: merged ones drop our copy of the change.

## The new series

- [ ] A new branch at the target commit. On it, regenerate the repository commits first: the
      organization's code owners, dropping upstream's CI and automation (including any workflow
      upstream added since the last sync), and the README notice.
- [ ] The regenerated repository commit keeps the fork's workflow (`.github/workflows/fork.yml`) and
      its scripts (`.github/fork/`).
- [ ] The patch series re-applied on top, conflicts resolved.
- [ ] The fork's own tests and the JIT build pass.
- [ ] The engine on the new pin gives the same gate results as on the old pin, line for line, and
      the same Mega EEST result.

## Landing

- [ ] The sync pull request's fork CI is green: the fork jobs, and the engine jobs run by hand with
      `engine-ref` set to the engine branch that moves the pin, whose lockfile names the new versions
      of the fork's crates.
- [ ] The branch merges `main` with `-s ours` (its tree stays the new series), then a reviewed pull
      request merges it into `main` with a merge commit, so `main` keeps every earlier pin.
- [ ] The engine pins a commit reachable from `main`, and `next/evm2-fork.md` describes the new series.
