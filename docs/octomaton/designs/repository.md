# Where Octomaton's source lives

**Decision**: since 2026-12-18, Octomaton's source lives on cobranch.app, in repository
[`kfirs/octomaton`](https://cobranch.app/kfirs/octomaton). People change it there, through branches that Cobranch
merges. GitHub's `arikkfir-org/octomaton` is a read-only mirror of it.
Cobranch pushes every branch and tag to the mirror within seconds. Since 2026-12-22 Cobranch's deliveries publish the
images of `main` and the versions, and Octomaton runs no pipeline of its own.

## Context

Octomaton has two parts, and only the first moves here.

1. **The product.** This repository: the code, `deploy/` and the docs. Anyone can take a version and run it in a
   cluster of their own.
2. **The hub's installation.** Root `octomaton` of `kfirs/infra` delivers one version of it into the hub
   ([the hub's installation](https://cobranch.app/kfirs/infra/blob/main/docs/designs/octomaton.md)). Other hosts run
   their own installations, with their own delivery. Nothing about them changes.

The owner moved the hub's repositories from GitHub to cobranch.app. Fin moved first, the same day.

## Design

```mermaid
flowchart LR
  P[A person or an agent] -->|push a branch| CB[cobranch.app<br/>kfirs/octomaton]
  CB -->|jobs ci/go, ci/manifests, images, links, pages| J[Branch checks]
  CB -->|delivery from main| I[image roots:<br/>images by short SHA]
  I --> AR[Artifact Registry]
  CB -->|merge into main| CB
  CB -->|mirror: every branch and tag| GH[GitHub<br/>arikkfir-org/octomaton]
  CB -->|delivery of a v* tag| V[environment release:<br/>images by version]
  CB -->|delivery from main| D[bucket root pages:<br/>the docs site]
  V --> AR
  AR --> H[Hosts: the hub's kfirs/infra,<br/>and every other host]
  CB -->|deploy/ at a version| H
  GH -->|deploy/ at a version, for the hub until ENG-601| H
```

| What | Where | How |
| --- | --- | --- |
| The source of truth | `kfirs/octomaton` on cobranch.app, public | Branches, reviews and merges happen there |
| Branch checks | `cobranch.yaml`, jobs `ci/go` and `ci/manifests` | `ci/go` runs `make test build`. `ci/manifests` renders and validates `deploy/` and `deploy/logs/`. Both run on every push, and `main` requires both, with `images` (Images, below) and `links` and `pages` (Docs, below) |
| Merging into `main` | `cobranch.yaml`, `branches.main` | The five jobs pass, and one person or agent other than the pusher approves |
| The mirror | GitHub `arikkfir-org/octomaton`, public | Cobranch's GitHub App alone writes it. Root `github` of `kfirs/infra` declares it a mirror, so it has neither of the source repositories' rulesets |
| Images | `cobranch.yaml`, job `images` and image roots `octomaton` and `octomaton-logs` | Job `images` builds both with ko on every branch push, without pushing, and keeps each as an artifact; `main` requires it. Environment `production`, of `main` alone, publishes those artifacts under the commit's short SHA, `${commit.short}`, its first seven characters as the Makefile's `VERSION` cuts it ([the grant](https://cobranch.app/kfirs/infra/blob/main/docs/terraform/gcp.md#user-content-iam)). Pipeline `main` of `.octomaton.yaml`, which published them from the mirror, was removed once one commit's images from both were compared |
| Versions | `cobranch.yaml`, environment `release` and image roots `octomaton-version` and `octomaton-logs-version` | A pushed tag `v*.*.*` without a suffix, of a commit `main` reached, is delivered to `release`, which copies the commit's images under the tag ([versioned releases](releases.md)). Pipeline `tag` of `.octomaton.yaml`, which did it from the mirror, is gone, with the file and `.tekton/` |
| Docs | `cobranch.yaml`, jobs `links` and `pages`, bucket root `pages` | `links` checks the pages' links on every branch push before the merge, against the branch's own pages composed with every other repository's published ones, so a branch may link a page it adds, and `pages` keeps `docs/` as an artifact; `main` requires both. Environment `production`, of `main` alone, writes that artifact to this repository's layer of the docs site, and deletes from it what `docs/` no longer holds ([the grants](https://cobranch.app/kfirs/infra/blob/main/docs/terraform/gcp.md#user-content-iam)) |
| Dependency updates | `.github/dependabot.yml.old` | Off. Dependabot can't push to the mirror. Nothing proposes updates now |

## Decisions

| Decision | Why | Rejected |
| --- | --- | --- |
| Images and versions move to Cobranch's deliveries | The owner wants `cobranch.yaml` alone to publish Octomaton. Hosts see the same registry, names and tags. Versions followed the images once Cobranch delivered pushed tags ([ENG-556](https://linear.app/arikkfir/issue/ENG-556)) | Keeping both on the mirror, as the move first did: Octomaton's pipelines would outlive its pull requests |
| `.ko.yaml` pins the base image's digest | Two builds of one commit with the same Go and ko, such as the merge queue's and a rebuild, then make one image. It doesn't make builds agree across toolchains: ko's compression follows the Go version ko was built with, so the old pipeline's images held the same files under other digests | A floating base tag: the tag's digest could move with whichever build ran last |
| The job builds, the delivery only copies | The image that reaches the registry is the one the merge queue's job built, and the job holds no credential | A job that pushes: it would run the repository's code with the registry's credentials |
| Branch checks move to Cobranch jobs | A mirror gets no pull requests, so `.octomaton.yaml`'s `ci` never runs. The jobs run what `ci` ran. Cobranch merges only a branch that holds `main`'s tip, so the jobs checked what `main` gets, as the merge queue's run did | Checking only `main` after the merge |
| A version is a tag pushed on cobranch.app | Cobranch deletes every ref on the mirror that it didn't push. A tag made on GitHub would vanish at the next sync | Tags made by GitHub releases, as before |
| No release page | Until 2026-12-23 a GitHub release was published on the mirrored tag, so hosts that watch GitHub's releases saw every version. The owner dropped it, since the images are what hosts use ([versioned releases](releases.md)) | A GitHub release on each mirrored tag |
| The pages are checked and published by Cobranch, from this repository | Tooling's organization pipelines `docs` and `docs-publish`, which did both on the mirror, are gone. A job checks links before the merge, where the mirror's pipeline could only fail after it | Publishing from the mirror with a pipeline of Octomaton's own: links would stay unchecked on branches |
| The repository is public, in organization `kfirs`, made public | Octomaton is open source. The owner chose one organization for all KFIRS code. Visitors see only its public repositories | A new organization `octomaton`; a private repository with only the mirror public |

## Failure modes

- **The mirror falls behind.** A host that still reads `deploy/` from GitHub, as the hub's does until Cobranch's jobs can reach
  git.cobranch.app ([ENG-601](https://linear.app/arikkfir/issue/ENG-601)), then gets it later; hosts that read it from
  cobranch.app, and the images, which come from Cobranch's delivery, are not held up. Cobranch shows the mirror's state, and a sync can be started again from the
  repository's settings.
- **The delivery of `main` fails.** That commit has no images, and a host following `main` waits for them. Fix it and
  redeliver environment `production`.
- **The delivery of a version fails.** The version has no images until environment `release` is redelivered
  ([versioned releases](releases.md)).
- **Someone writes to GitHub.** GitHub refuses it: Cobranch's rulesets on the mirror admit only its App. What gets
  through anyway is undone at the next check.
- **A job's image or command breaks.** Merges into `main` stop until a branch fixes `cobranch.yaml`. That branch can
  merge: Cobranch runs the jobs of the branch that was pushed, and reads only the merge requirements from `main`.

## Rollout

1. `kfirs/octomaton` created, with GitHub's `main`, its other branches and its tags, at the same SHAs.
2. This change: `cobranch.yaml`, Dependabot off, the docs and `CLAUDE.md`.
3. `kfirs` and `kfirs/octomaton` made public, after clean publication checks.
4. `kfirs/infra`, root `github`: GitHub's `octomaton` becomes a mirror.
5. The mirror added in `kfirs/octomaton`'s settings, and checked in sync.
6. 2026-12-22: Cobranch's deliveries publish the images, then the versions; `.octomaton.yaml` and `.tekton/` are
   deleted ([ENG-558](https://linear.app/arikkfir/issue/ENG-558), [ENG-559](https://linear.app/arikkfir/issue/ENG-559)).

## Open questions

- Nothing proposes dependency updates since Dependabot is off. What replaces it is the owner's call.
- The jobs keep no Go cache, so every run builds from scratch.
