# Pull request reviewers

**Decision**: Octomaton runs a pull request reviewer, such as a bot whose review an author requests, as an ordinary pipeline, through settings that name no repository and no reviewer: the `review_request` trigger; organization pipelines, which the organization repository (server setting `OCTOMATON_ORGANIZATION_REPOSITORY`) declares once for every repository; `secrets` and `githubToken.repositories: all`, only for pipelines whose definitions are read at a default branch; and the refusal of remote Tekton references, so that the Secret guard sees every definition. What the pipeline does, which user it answers to and what it mounts are its owner's. Schema: [`.octomaton.yaml`](https://cobranch.app/kfirs/octomaton/blob/main/README.md#user-content-repository-configuration-octomatonyaml).

## Context

A review bot is a pipeline that every repository runs when a review is requested from its GitHub user: it reads the pull request, and often the rest of the organization, with a token, runs a model with an API key, and posts the review with the bot user's own token. It needs from its CI:

| Need | Octomaton's answer |
| --- | --- |
| A trigger for "review requested from this user" | `on.review_request` |
| One definition for every repository, which no pull request can change | Organization pipelines, read at the organization repository's default branch, and their PipelineRun with them |
| Secrets, such as a model's key and the bot's token, that no other pipeline can mount | `secrets`, only for pipelines whose definitions are read at a default branch; remote Tekton references refused |
| A token that reads every repository, internal ones included | `githubToken.repositories: all`, under the same rule as `secrets` |

Each answer is a setting of `.octomaton.yaml` or of the server, and the PipelineRun stays plain Tekton, so Octomaton's [principles](phase-2-octomaton.mdx) hold: nothing in the code names a repository, a reviewer or a bot. The examples below use a bot user `review-bot`, an organization pipeline `review` (check `AI Review`) and Secrets `model-api-key` and `review-bot-token`, like the README's examples.

## Design

```mermaid
sequenceDiagram
  autonumber
  actor A as Author
  participant GH as GitHub
  participant O as Octomaton
  participant T as Tekton, the repository's namespace
  A->>GH: request a review from review-bot
  GH->>O: pull_request, action review_requested, a requested user
  O->>O: drop forks, team requests and closed pull requests
  O->>GH: the repository's .octomaton.yaml and the organization repository's, at their default branches
  O->>O: match organization pipeline review, whose reviewers include the login
  O->>GH: review's PipelineRun file, at the organization repository's default branch
  O->>O: render the params, refuse remote references and any Secret not listed in secrets; point the run at its copies of them
  O->>T: create the PipelineRun, held
  O->>GH: check AI Review, queued, on the head commit
  O->>GH: an installation token for every repository, contents and pull requests read
  O->>T: the token Secret and copies of the Secrets listed, read from the organization repository's namespace, owned by the run; then release it (group pr-number, supersede)
  loop until the run ends, on the Lease holder
    T-->>O: status
    O->>GH: the check in progress, then concluded, with check-title and check-summary
  end
```

| Behaviour | Detail |
| --- | --- |
| Trigger `review_request` | A `pull_request` delivery with action `review_requested` and a requested user (not a team) among `reviewers` (case-insensitive), on an open pull request into `branches` (optional globs), drafts included. `.Event` is `review_request`, `.Action` `review_requested`, `.ReviewRequest.Reviewer` the requested login as GitHub sent it, `.Revision` the head commit. `review_requested` is not a `pull_request` type |
| One run per request | A request is its own run, keyed by its webhook delivery and its reviewer, as a comment command is by its comment. Requesting again at the same commit reviews again (the next attempt, `<repository>-review-<sha7>-<n>`); a redelivery finds its run |
| A pending request follows the head | New commits (`synchronize`) while a user's review is still requested run that request's pipelines again at the new head, read at the default branch, as that request (`.Action` stays `review_requested`; its check names the trigger "Review still requested from @… on pull request #…, after new commits"), and supersede the older commit's run |
| Definitions from the default branch | As for comment commands: `.octomaton.yaml` from the repository's default branch, the run at the pull request's head commit |
| Default concurrency | As for pull requests: group `pr-<number>` per pipeline, policy `supersede`. A newer request or head cancels the older run, whose check concludes `skipped` ("Superseded"); one that can't be cancelled runs on, and its check, no longer the newest of its name, doesn't count |
| Configuration errors | An invalid configuration isn't reported on review requests: most requests are for people, and each would add a failed `octomaton` check. A configuration GitHub wouldn't serve is reported, on `octomaton` |
| Organization pipelines | `organization.pipelines` in the organization repository's `.octomaton.yaml`, read at its default branch, even for its own pull requests, join every repository's pipelines, the organization repository's included. Their runs are the repository's: its namespace, checks, template context and token. A repository pipeline with the name or check name of one is a configuration error of that repository. No `schedule` triggers |
| `pipelineRun` | In an organization pipeline, a plain path names a file of the organization repository, read at its default branch. `{repository, path}` reads a file of another repository of the same owner, also at its default branch; `octomaton-lint` checks such a pipeline's templates but can't render its run |
| `secrets` | Names the Secrets its runs may mount besides the token, such as `model-api-key` and `review-bot-token`. In an organization pipeline they are Secrets of the organization repository's namespace, which each run gets copies of, owned by it and named `<run>-<name>-<nonce>` (a random nonce, so no other pipeline can list a copy), with the PipelineRun's references rewritten to them; so a host keeps them in one namespace, where only the organization repository's own pipelines run, and no other repository's default-branch pipeline can mount them. In a repository pipeline they are Secrets of the run's namespace. Allowed only in an organization pipeline, or when every trigger is `comment`, `review_request` or `schedule` |
| `githubToken.repositories: all` | Mints the run's token for every repository the App is installed on in the owner, with the pipeline's `permissions` (for a review bot, `contents: read` and `pull_requests: read`), and keeps that scope on every refresh. Allowed only under the same rule as `secrets` |
| Remote references refused | A PipelineRun with a `pipelineRef`, a `taskRef`, a step's `ref`, a `resolver` or a `bundle` is refused, so the Secret guard sees every definition |

### A pending request

GitHub sends no new `review_requested` while a review is still requested from a user, and a bot should refuse to post the review of a commit that is no longer the head. So when the author pushes during a review, the request itself follows the head:

```mermaid
sequenceDiagram
  participant A as Author
  participant GH as GitHub
  participant O as Octomaton
  participant R1 as review of abc
  participant R2 as review of def
  A->>GH: request a review from review-bot (head abc)
  GH->>O: review_requested
  O->>R1: start
  A->>GH: push def
  GH->>O: synchronize, review-bot still requested
  O->>R2: start at def, as the pending request
  O->>R1: cancel (superseded)
  R2->>GH: the review of def, which fulfils the request
```

Once the review is posted, the request is fulfilled: a later push runs nothing until the author requests the review again.

## Decisions

| Decision | Why | Rejected |
| --- | --- | --- |
| Review requests are a trigger of their own, read at the default branch | A pull request can't rewrite its reviewer, its prompt or the Secrets it mounts, as for comment commands | `review_requested` as a `pull_request` type, whose definitions come from the head commit |
| Each request is its own run | Requesting a review again after changes is GitHub's own loop, and a request at the same commit asks for a new review | Keying the run by its head commit, as for `pull_request` (a re-request at the same commit would find the old run and do nothing) |
| New commits while the review is still requested review the new head | A bot that refuses to post the review of a commit that is no longer the head, while GitHub sends no new request when one is pending, made a re-request do nothing: the review was lost until someone removed and re-added the reviewer (5 times on 2026-10-02 and 03, [octomaton#21](https://cobranch.app/kfirs/octomaton/commit/818cfcbd754d89e5019c330f74aefc7c0f9ab314)) | Posting the older commit's review (it would approve code that isn't the head); the bot removing and re-adding the request; reviewing every push, requested or not (cost, noise) |
| Configuration errors aren't reported on review requests | Most requests are for people, not pipelines: each would add a failed `octomaton` check while the configuration is broken, which the repository's own events report anyway | Reporting them on every request |
| Organization pipelines, declared once in the organization repository | Nothing about a review bot differs between repositories; every repository, new ones included, gets it without a change | An identical entry in each repository's `.octomaton.yaml` |
| The organization repository is a server setting | Octomaton stays free of repository names, and a host picks whichever repository suits it (an agent may be unable to clone `.github`, whose name starts with a dot) | A fixed `.github` in the code (the first version, [octomaton#13](https://cobranch.app/kfirs/octomaton/commit/eade247e2c70bc8a6e2395691ae1ea1c3653fefc)) |
| A repository can't redefine an organization pipeline | No repository can skip an organization's pipeline or point it at another definition | Repository pipelines overriding organization ones by name |
| A pipeline may mount the Secrets it declares, only if its definitions are read at a default branch: an organization pipeline, or one whose every trigger reads the default branch ([Linear check](linear-check.mdx)) | Head-commit definitions still can't name a Secret, so a pull request can't reach a bot's token | A server-wide allowlist (any pull request's CI could mount the token) |
| An organization pipeline's Secrets are the organization repository's namespace's, copied for each run | Once a host keeps the Secrets in that namespace alone, no other repository's default-branch pipeline can mount them (the hub's rollout: `delivery` drops the copies it syncs into every tenant), and nothing is synced into every tenant; a pod can't mount another namespace's Secret, so a run-owned copy, like the token Secret, is the only shape; its name holds a random nonce, since a run's name is public and a copy lives as long as the run, so another pipeline of the namespace can't list it in `secrets` | A copy of every Secret in every tenant namespace (each repository's own default-branch pipelines could mount them); copies named after the run alone (listable by a repository pipeline that may mount Secrets) |
| Remote Tekton references are refused (`pipelineRef`, resolvers, bundles) | The guard only sees inline definitions; a remote one would slip past it | Resolving them first (Octomaton would fetch and trust what Tekton fetches) |
| `githubToken.repositories: all`, under the rule of `secrets` | Octomaton already mints and refreshes run tokens, and widening their scope is one option, which no pull request's own definitions get | A second fine-grained personal access token (a manual yearly renewal, and a Secret every namespace holds) |

## Security and failure modes

- A review request is only as trusted as whoever made it: requesting a review takes triage or write access, and the pull request must come from the repository's own branches, since Octomaton ignores forks. Only new commits on such a branch, which take write access, run a pending request again.
- Every definition a review runs (the repository's `.octomaton.yaml`, the organization pipelines and the PipelineRun) is read at a default branch, so no pull request, not even one to the organization repository, changes what its own review runs or mounts. A change to the pipeline takes effect once merged.
- A run may mount the token Octomaton binds and the Secrets its pipeline lists, nothing else: volumes, workspaces, projected sources, `env` and `envFrom` are checked, and remote references are refused so that nothing escapes the check. Which of the run's containers mount what is the PipelineRun's to decide.
- A token for `repositories: all` reads every repository the App is installed on, internal ones included. Octomaton mints it only for pipelines read from a default branch, with the permissions they list, and it lives an hour at most, refreshed while the run lives.
- Failed steps' logs, `check-title`, `check-summary` and task messages lose every value of every Secret the run references, the installation token and the copies included, before they reach GitHub ([redaction](check-run-redaction.md)).
- A broken organization pipeline, or a broken `.octomaton.yaml` in the repository, shows on a review request as no check at all, with a warning in Octomaton's log; the repository's own pull request events report its configuration on `octomaton`. GitHub failing to serve a configuration is reported on `octomaton`, and Octomaton retries GitHub's calls and forgets a delivery that left work undone, so a redelivery runs it again ([GitHub outages](github-retries.md)).
- A new request for the same pull request supersedes the running review, and so do new commits while the review is still requested.

## Open questions

- The App already receives review events (`pull_request_review`, `pull_request_review_comment`, `pull_request_review_thread`), which Octomaton ignores. An author's reply to a finding could start a new round without a re-request.
