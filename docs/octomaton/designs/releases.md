# Versioned releases

**Decision**: besides the release of every commit on `main`, which Cobranch's delivery publishes tagged with the commit's
short SHA ([where the source lives](repository.md)), Octomaton has versions: a tag `v<version>` on a commit of `main`, and its
[GitHub release](https://github.com/arikkfir-org/octomaton/releases), titled `<version>`, whose notes are GitHub's
generated ones plus a link to the [installation guide](../installation.md) at that tag. Since 2026-12-18 the tag is
pushed to `kfirs/octomaton` on cobranch.app, and its mirror carries it to GitHub
([where the source lives](repository.md)). The tag's push on GitHub runs pipeline `tag`, which adds the version to the
tagged commit's images, rebuilding nothing: a version is the image that commit of `main` published. The release is then published on the
tag GitHub already holds, so it creates no tag of its own. `ci-octomaton-release` admits version tags
through a second annotation, `octomaton.dev/tags`, which Octomaton checks as it checks `octomaton.dev/branches`. A
person drafts the release on GitHub, with its generated notes, and publishes it. Linear: [ENG-181](https://linear.app/arikkfir/issue/ENG-181).

## Context

Octomaton became a product other clusters host ([host-agnostic Octomaton](host-agnostic.md)). A host that follows
`main` gets every commit; a host that pins wants a name to pin, a list of what changed since the name it runs, and a
page that says how to install and upgrade. Until now the only names were short SHAs, the list was `git log`, and the
installation guide was the README's contract table, which says what a host provides but not in which order or with
which commands. The reviewer image's `main` tag keeps following `main`. The hub's Argo CD Applications followed `main`
too until the first version, `v0.0.1`, and pinned versions after it. Root `octomaton` of `kfirs/infra` on cobranch.app
now holds the hub's pin ([design](https://cobranch.app/kfirs/infra/blob/main/docs/designs/octomaton.md)): a later version reaches the hub through a `kfirs/infra` branch
that bumps it.

## Design

```mermaid
sequenceDiagram
  autonumber
  participant P as a person
  participant CB as cobranch.app: kfirs/octomaton
  participant GH as GitHub: the mirror
  participant O as Octomaton (the hub's)
  participant T as Tekton: tag
  participant AR as Artifact Registry
  P->>CB: push tag v1.2.3 on a commit of main
  CB->>GH: the mirror pushes refs/tags/v1.2.3
  GH->>O: push refs/tags/v1.2.3
  O->>O: .octomaton.yaml and tag.yaml read at main, tag matches on.push.tags v*, ci-octomaton-release allows the tag (octomaton.dev/tags: v*)
  O->>T: PipelineRun tag (tag=v1.2.3)
  T->>T: the tagged commit is on main, or fail
  T->>AR: wait for octomaton:abc1234 and octomaton-logs:abc1234 (the delivery of main), then add tag v1.2.3 to both
  P->>GH: publish release 1.2.3 on the existing tag v1.2.3, generated notes
```

| Piece | Where | What |
| --- | --- | --- |
| Pipelines | `.octomaton.yaml` | `release` became `main` (`on.push.branches: [main]`, `.tekton/main.yaml`: build and push), which Cobranch's delivery replaced on 2026-12-22 ([where the source lives](repository.md)); new `tag` (`on.push.tags: ["v*"]`, `.tekton/tag.yaml` with its Task in `tag.task.yaml`, param `tag` is `{{ .Tag }}`). It names `ci-octomaton-release` |
| Version | `.tekton/tag.yaml`, its task in `tag.task.yaml` | Refuse anything but `vX.Y.Z`; fetch the commit and `main`, refuse a commit that is not an ancestor of `main`; wait up to 15 minutes for the commit's images under its short SHA (their delivery may still be running), then `gcloud artifacts docker tags add` the version to both. The floating `main` image tag is gone: a host pins a commit or a version |
| Identity | `kfirs/infra`, `ci-octomaton-release` | `octomaton.dev/tags: v*` beside `octomaton.dev/branches: main` ([CI tenants](https://cobranch.app/kfirs/infra/blob/main/docs/designs/ci-tenants.md)) |
| Definitions | `adapters/github/events.go` | A tag push reads `.octomaton.yaml` and the PipelineRun at the default branch, like a comment command or a schedule, and runs the tagged commit. So a tag runs only reviewed definitions, in every repository |
| Check | `adapters/tekton/serviceaccounts.go` | A ServiceAccount with either annotation is restricted: a branch's run must match a branch glob, a tag push a tag glob. Branches alone still refuse every tag push, as before; tags alone refuse every branch's run. A third annotation, `octomaton.dev/organization-pipelines`, later also admitted the organization pipelines it lists, whatever their branch or tag ([organization pipelines on restricted ServiceAccounts](organization-pipeline-accounts.md)) |
| Release | GitHub releases | Published on the mirrored tag `v<version>`, title `<version>`, GitHub's generated notes (the compare link, and the pull requests since the previous version while there were any) plus a line linking the installation guide at the tag |
| Guide | [`installation.md`](../installation.md) | From nothing to a first check: the App, the Secret and ConfigMap, `deploy/` at a version, the route, tenants, a first pipeline, the step logs server, upgrading |

## Decisions

| Decision | Why | Rejected |
| --- | --- | --- |
| The tag push triggers the build, not the release event | Octomaton has `push` with `tags`. The tag is pushed to `kfirs/octomaton` and reaches GitHub through the mirror, so the release creates no tag and builds nothing | A `release` trigger: a new event, a new permission on the App, and a draft that has to be filtered out |
| A version retags the commit's images instead of rebuilding | The version is the exact image that commit of `main` published and the hub ran, with no second build to diverge; it costs seconds, not a Go build. The binaries report the short SHA, which GitHub and the registry map to the version | Rebuilding at the tag with `VERSION=v1.2.3`, so the binaries report the version |
| The version tag is the image tag, `v1.2.3` | One string names the release in Git and in the registry; `v` tells a version from a short SHA at a glance | `1.2.3` as the image tag: a second spelling of the same release |
| `tag` refuses a tag whose commit is not on `main` | Pushing a tag takes write access, merging into `main` a review; a version must be the latter's. The check costs a fetch of `main` | A tag ruleset that limits who creates `v*` tags: it would still let a maintainer release an unreviewed commit |
| A tag push reads its definitions at the default branch | The ancestry check is the `check` step of `tag.task.yaml`; read at the tagged commit, a tag could carry a `tag.task.yaml` without it, or an `.octomaton.yaml` that leaves `tag` empty, and still receive `ci-octomaton-release`. Read at `main`, the pipeline a tag runs is always a reviewed one, in every repository Octomaton serves | The check in Octomaton itself (ancestry of the default branch before creating a tag's run): a policy about one repository's releases in an application-agnostic server |
| A second annotation, not a tag syntax inside `octomaton.dev/branches` | Branch and tag globs are different namespaces (`on.push` keeps them apart too), and a ServiceAccount restricted to `main` must keep refusing every tag push, which a shared annotation could not promise | `octomaton.dev/branches: main, refs/tags/v*` |
| The notes are GitHub's generated release notes, and the version is the person's call | A Claude Code session may not create GitHub releases, so a skill that drafted them had no one to run it (it existed briefly, arikkfir-org/tooling#53, and went with arikkfir-org/tooling#56); GitHub listed the pull requests and their authors itself; the product is the tag, the images and the guide, which the notes only point at. The mirror gets no pull requests, so since the move the generated notes hold only the compare link. What they should hold now is open ([where the source lives](repository.md)) | A release-notes command in `cmd/`; a skill in `tooling` generating the version and notes from conventional commits |
| The tag first, then the release, both by a person | Pushing the tag is the step that tags images and cannot be undone. The person picks the version before it, and reads the notes before publishing the release | A release that creates its own tag on GitHub: the mirror's next sync deletes a tag it didn't push |

## Security and failure modes

- A version is released by whoever can push a `v*` tag to `kfirs/octomaton` on cobranch.app, and only for a commit
  of `main`. Nobody can push one to GitHub's mirror, which takes Cobranch's pushes alone: `tag`, whose definition comes from `main` whatever the tag names, refuses any other, and
  `ci-octomaton-release` refuses any ref but `main` and `v*`.
- A tag push in any repository now runs the default branch's definitions, not the tagged commit's; a repository
  whose tags carried their own `.octomaton.yaml` sees the default branch's instead.
- A tag pushed twice at a different commit (deleted and recreated) moves the version's image tags to the other
  commit's images. Don't; cut the next version instead.
- A tag pushed before Cobranch's delivery has published the commit's images waits for them, up to 15 minutes; if the
  delivery failed, `tag` fails too and the GitHub release stands with no images: redeliver environment `production` on
  cobranch.app, then re-run `tag` from GitHub.
- A release is created by a person on GitHub; its author is that person. A release that created its own tag on the
  mirror would see the tag deleted by Cobranch's next sync: it is published on the tag that is already there.

## Rollout

1. arikkfir-org/octomaton#50 (merged, `59cf68d`): the check, pipelines `main` and `tag`, the guide and this page.
2. arikkfir-org/delivery#81 (merged): `octomaton.dev/tags: v*` on `ci-octomaton-release`; before it, a `v*` tag's run
   was refused.
3. arikkfir-org/octomaton#55: the notes are GitHub's generated ones; the skill that drafted them is gone
   (arikkfir-org/tooling#56).
4. The first version, `v0.0.1` (`59cf68d`), drafted on GitHub with generated notes, read, then published.
5. arikkfir-org/delivery#85: the hub's Applications pin `v0.0.1` instead of following `main`.
6. 2026-12-18: the source moves to `kfirs/octomaton` on cobranch.app, and GitHub becomes its mirror
   ([where the source lives](repository.md)). Tags are pushed there; releases are published on the mirrored tags.
