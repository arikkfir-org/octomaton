# Versioned releases

**Decision**: besides the release of every commit on `main`, which Cobranch's delivery publishes tagged with the commit's
short SHA ([where the source lives](repository.md)), Octomaton has versions: a tag `v<version>` on a commit of `main`, and nothing else. Until 2026-12-23 each also had a
GitHub release, titled `<version>`, whose notes were GitHub's generated ones plus a link to the
[installation guide](../installation.md) at that tag; the owner dropped it, since Cobranch has no release page and the
images are what hosts use ([ENG-599](https://linear.app/arikkfir/issue/ENG-599)). Since 2026-12-18 the tag is
pushed to `kfirs/octomaton` on cobranch.app, and its mirror carries it to GitHub
([where the source lives](repository.md)). Since 2026-12-22 Cobranch delivers the tag to environment `release` of
`cobranch.yaml`, which copies the tagged commit's images, by digest, under the version, rebuilding nothing: a version
is the image that commit of `main` published. Until then pipeline `tag` did it from the mirror, as
`ci-octomaton-release`, which admitted version tags through a second annotation, `octomaton.dev/tags`, that Octomaton
checks as it checks `octomaton.dev/branches`. Linear: [ENG-181](https://linear.app/arikkfir/issue/ENG-181).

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
  participant AR as Artifact Registry
  P->>CB: push tag v1.2.3 on a commit of main
  CB->>CB: environment release of main's cobranch.yaml takes v1.2.3 (v*.*.*, not v*-*), and main reaches its commit, or the delivery fails
  CB->>AR: copy octomaton:abc1234 and octomaton-logs:abc1234, which production published, as v1.2.3, by digest
  CB->>GH: the mirror pushes refs/tags/v1.2.3
  P->>GH: publish release 1.2.3 on the existing tag v1.2.3, generated notes
```

| Piece | Where | What |
| --- | --- | --- |
| Version | `cobranch.yaml`, environment `release`, image roots `octomaton-version` and `octomaton-logs-version` | `tags: ["v*.*.*", "!v*-*"]` and `reachableFrom: main`; each root copies `<image>:${commit.short}` to `${tag}`. The floating `main` image tag is gone: a host pins a commit or a version |
| Identity | `kfirs/infra` | The delivery of environment `release`, by repository, environment and `ref_type` `tag`, writes repository `octomaton` ([the grants](https://cobranch.app/kfirs/infra/blob/main/docs/terraform/gcp.md#user-content-iam)) |
| Until 2026-12-22 | `.octomaton.yaml`, pipeline `tag`, as `ci-octomaton-release` | Refused anything but `vX.Y.Z` and a commit not on `main`, waited up to 15 minutes for the commit's images, then added the version with `gcloud artifacts docker tags add`. The README keeps it as an example |
| Definitions | `adapters/github/events.go` | A tag push reads `.octomaton.yaml` and the PipelineRun at the default branch, like a comment command or a schedule, and runs the tagged commit. So a tag runs only reviewed definitions, in every repository |
| Check | `adapters/tekton/serviceaccounts.go` | A ServiceAccount with either annotation is restricted: a branch's run must match a branch glob, a tag push a tag glob. Branches alone still refuse every tag push, as before; tags alone refuse every branch's run. A third annotation, `octomaton.dev/organization-pipelines`, later also admitted the organization pipelines it lists, whatever their branch or tag ([organization pipelines on restricted ServiceAccounts](organization-pipeline-accounts.md)) |
| Until 2026-12-23 | GitHub releases | Published on the mirrored tag `v<version>`, title `<version>`, GitHub's generated notes (the compare link, and the pull requests since the previous version while there were any) plus a line linking the installation guide at the tag |
| Guide | [`installation.md`](../installation.md) | From nothing to a first check: the App, the Secret and ConfigMap, `deploy/` at a version, the route, tenants, a first pipeline, the step logs server, upgrading |

## Decisions

| Decision | Why | Rejected |
| --- | --- | --- |
| The tag push publishes the version, not the release event | Cobranch delivers a pushed tag, as Octomaton's `push` with `tags` did. The tag is pushed to `kfirs/octomaton` and reaches GitHub through the mirror, so the release creates no tag and builds nothing | A `release` trigger: a new event, a new permission on the App, and a draft that has to be filtered out |
| The tag is the whole release, with no release page | Hosts pull the images, which the tag publishes; Cobranch has no release page yet, and a GitHub one kept releases on GitHub. What changed is `main`'s merges between two tags | A GitHub release on the mirrored tag, as until 2026-12-23 |
| A version retags the commit's images instead of rebuilding | The version is the exact image that commit of `main` published and the hub ran, with no second build to diverge; it costs seconds, not a Go build. The binaries report the short SHA, which GitHub and the registry map to the version | Rebuilding at the tag with `VERSION=v1.2.3`, so the binaries report the version |
| The version tag is the image tag, `v1.2.3` | One string names the release in Git and in the registry; `v` tells a version from a short SHA at a glance | `1.2.3` as the image tag: a second spelling of the same release |
| A version's commit must be on `main` (`reachableFrom: main`) | Pushing a tag takes write access, merging into `main` a review; a version must be the latter's. The environment comes from `main`'s file, and its roots from the tagged commit's, which is then a reviewed one | A tag ruleset that limits who creates `v*` tags: it would still let a maintainer release an unreviewed commit |
| A tag push reads its definitions at the default branch | The ancestry check was the `check` step of `tag.task.yaml`, until `reachableFrom: main` replaced it; read at the tagged commit, a tag could have carried a `tag.task.yaml` without it, or an `.octomaton.yaml` that left `tag` empty, and still received `ci-octomaton-release`. Read at `main`, the pipeline a tag runs is always a reviewed one, in every repository Octomaton serves | The check in Octomaton itself (ancestry of the default branch before creating a tag's run): a policy about one repository's releases in an application-agnostic server |
| A second annotation, not a tag syntax inside `octomaton.dev/branches` | Branch and tag globs are different namespaces (`on.push` keeps them apart too), and a ServiceAccount restricted to `main` must keep refusing every tag push, which a shared annotation could not promise | `octomaton.dev/branches: main, refs/tags/v*` |
| Until 2026-12-23: the notes were GitHub's generated release notes, and the version is the person's call | A Claude Code session may not create GitHub releases, so a skill that drafted them had no one to run it (it existed briefly, arikkfir-org/tooling#53, and went with arikkfir-org/tooling#56); GitHub listed the pull requests and their authors itself; the product is the tag, the images and the guide, which the notes only point at. The mirror gets no pull requests, so since the move the generated notes hold only the compare link. What they should hold now is open ([where the source lives](repository.md)) | A release-notes command in `cmd/`; a skill in `tooling` generating the version and notes from conventional commits |
| Until 2026-12-23: the tag first, then the release, both by a person | Pushing the tag is the step that tags images and cannot be undone. The person picks the version before it, and reads the notes before publishing the release | A release that creates its own tag on GitHub: the mirror's next sync deletes a tag it didn't push |

## Security and failure modes

- A version is released by whoever can push a `v*` tag to `kfirs/octomaton` on cobranch.app, and only for a commit
  of `main`: `release` fails the delivery of any other. Nobody can push one to GitHub's mirror, which takes Cobranch's
  pushes alone. Only `release`'s delivery of a tag holds the grant that writes versions.
- `release`'s patterns can't require digits: `v1.2.3.4` or `vfoo.bar.baz`, on a commit of `main`, would be published
  as if it were a version, where pipeline `tag` refused anything but `vX.Y.Z`. Only someone who can push tags can push
  one.
- A tag push in any repository now runs the default branch's definitions, not the tagged commit's; a repository
  whose tags carried their own `.octomaton.yaml` sees the default branch's instead.
- A tag pushed twice at a different commit (deleted and recreated) moves the version's image tags to the other
  commit's images. Don't; cut the next version instead.
- A tag pushed before `production` has published the commit's images fails: its roots find no `:${commit.short}` to
  copy. Once `production` has, redeliver environment `release` on cobranch.app.
- A tag of a commit from before 2026-12-22 publishes nothing: its `cobranch.yaml` has no roots for `release`.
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
7. 2026-12-22: Cobranch's environment `release` publishes versions; pipeline `tag`, `.octomaton.yaml` and `.tekton/`
   are gone ([ENG-559](https://linear.app/arikkfir/issue/ENG-559)).
