# Host-agnostic Octomaton

**Decision**: Octomaton is a product that any cluster hosts, and its repository holds only what every installation
needs: the servers, their images, and `deploy/`, the Kubernetes objects of an installation, which name nothing of any
host. What a host decides, the host provides in its own repository, under the contract the README states: the GitHub
App and its credentials, the servers' settings, how the webhook reaches `octomaton`, which pods may talk to either
server, where the pods run, the cloud identities and grants, and the Tekton Dashboard's external logs. The hub's
provision is root `octomaton` of `kfirs/infra` on cobranch.app (its deployment of Octomaton, which `delivery`'s Argo CD
did until 2026-12-17; [design](https://cobranch.app/kfirs/infra/blob/main/docs/designs/octomaton.md)) and `tooling`'s (the reviewer's image); a second host's is its own
repository's. Octomaton's CI validates `deploy/` as written and nothing of any host. A host that wants its own
rendering checked checks it in its own CI; the hub no longer does. Context and the pieces that move: [below](#context); the slices: [plan](#plan).

## Context

The code is already host-agnostic: it names no owner, repository or namespace (the organization repository and the
allowed owners are settings), reads only environment variables, publishes its images to a public repository
([octomaton#37](https://cobranch.app/kfirs/octomaton/commit/e216f9b43b2aa72a9a59e65985d7501dfc8445e2)), and exports telemetry only where it finds a GCP
metadata server. The repository around the code is not. Today it carries the hub:

| Where | What is the hub's |
| --- | --- |
| `deploy/config-map.yaml` | `OCTOMATON_GITHUB_ALLOWED_OWNERS: arikkfir-org`, the hub's Dashboard URL, Argo CD's webhook as the relay URL, `tooling` as the organization repository |
| `deploy/octomaton-logs.yaml` | The hub's log view, cluster `hub` and zone `me-west1-a`, as the Deployment's `env` |
| `deploy/external-secret.yaml` | An ExternalSecret on the hub's `ClusterSecretStore` `gcp-secret-manager`, naming the hub's three secrets |
| `deploy/http-route.yaml` | An HTTPRoute on the hub's gateway `traefik/public`, listener `octomaton-dev`, host `octomaton.dev` |
| `deploy/network-policy.yaml`, `deploy/octomaton-logs.yaml` | NetworkPolicies admitting the hub's namespaces `traefik` and `tekton-pipelines` |
| `deploy/manifests.sh`, `ci` | CI clones `delivery`'s `main` and renders `deploy/` with every Application there that deploys it, failing a patch that matches nothing, and failing when no Application is found |
| `images/reviewer/`, pipelines `reviewer-image` and `reviewer-image-check` | The hub's pull request reviewer's image, which `tooling`'s reviewer runs, built and published from here to the hub's `images` repository |
| README, `docs/octomaton/designs/` | The README's GitHub App, Deployment and Releases sections and the designs [deployment](deployment.md), [octomaton.dev](octomaton-dev.md) and [archived step logs](archived-step-logs.md) describe the hub's installation: its App, domain, Application, project, node pool, IAM, rollout history |

The second installation shows what that costs. Its cluster deploys `deploy/` at a pinned commit and
rewrites it through its Application's kustomize patches: the ConfigMap's values, the ExternalSecret's store, the
HTTPRoute's parent and host, both ServiceAccounts' annotations, and the `octomaton-logs` Deployment's `env`. Every
object of the hub's in `deploy/` is one the next host patches, and a rename of either side breaks the other silently:
kustomize skips a patch whose target matches nothing, which is why `manifests.sh` exists. A host should add to
`deploy/` (a tag, a label, a node pool), never correct it.

Already decided the other way, and kept: the namespace's admission to the public gateway, `kfirs.com/public-ingress`,
is a label `delivery` adds with a patch and `deploy/` never carries ([deployment](deployment.md#decisions)). That is
the pattern for everything below: the host's decisions live with the host.

## Design

```mermaid
flowchart LR
  subgraph O["arikkfir-org/octomaton: deploy/, applied as written"]
    NS[Namespace octomaton]
    SA[ServiceAccount octomaton]
    RBAC[ClusterRoles, bindings, Role leases]
    D1[Deployment octomaton x2]
    SVC[Service octomaton]
  end
  subgraph L["deploy/logs/, optional"]
    SA2[ServiceAccount octomaton-logs]
    D2[Deployment octomaton-logs x1]
    SVC2[Service octomaton-logs]
  end
  subgraph H["the host's repository: delivery, or a second host's"]
    APP[Application: revision, image tags, patches]
    CM1[ConfigMap octomaton]
    CM2[ConfigMap octomaton-logs]
    SEC[Secret octomaton-github, however it is made]
    RT[Route: webhook URL to Service octomaton]
    NP[Network admission]
    IAM[Cloud identities and grants]
    DASH[Dashboard external logs URL]
  end
  GH[GitHub App] -->|POST /github/hooks| RT --> SVC
  APP -->|applies, tags, labels, places| O
  APP2[Application for logs, optional] -->|applies, tags| L
  CM1 -->|envFrom| D1
  CM2 -->|envFrom| D2
  SEC -->|env| D1
  NP -.->|admits| SVC
  IAM -.->|binds| SA
  IAM -.->|binds| SA2
  TD[Tekton Dashboard] -->|GET /logs| SVC2
  DASH -.-> TD
```

### `deploy/` after the split

`deploy/` stays a Kustomization that Argo CD (or `kustomize build`) applies as written, and holds the objects every
installation has, identically:

| Object | Stays, because |
| --- | --- |
| Namespace `octomaton`, restricted Pod Security Standard, `Delete=false,Prune=false` | Every installation needs it, and the pods meet the standard wherever they run; a host adds labels with a patch |
| ServiceAccount `octomaton` | The identity the RBAC and the host's cloud grants name; a host adds annotations (a Workload Identity binding) with a patch. `octomaton-logs`'s goes to `deploy/logs/` with its workload |
| ClusterRoles `octomaton` and `octomaton-tenant`, ClusterRoleBinding `octomaton`, Role and RoleBinding `octomaton` (leases) | What the servers do in any cluster, in Kubernetes' terms ([RBAC](deployment.md#rbac)) |
| Deployment `octomaton` (two replicas, spread) and its PodDisruptionBudget | The server; its image named in Octomaton's public repository, untagged, for the host to tag |
| Service `octomaton`, port 80 → 8080 | The name the host's route points at |

`octomaton-logs` leaves the base for a second kustomization, `deploy/logs/`: its ServiceAccount, Deployment, budget
and Service, the image untagged like the server's. A host that wants archived logs deploys it with a second
Application at the same revision and tag; a host that doesn't never deploys it. The base is then free of anything
that assumes a cloud.

Both Deployments read their settings from a ConfigMap through `envFrom`, `octomaton` from ConfigMap `octomaton` (as
today) and `octomaton-logs` from ConfigMap `octomaton-logs` (today the three `OCTOMATON_LOGS_*` entries of its `env`;
the downward API entries and `OTEL_RESOURCE_ATTRIBUTES` stay in `env`, they are the pod's, not the host's), and
neither ConfigMap is in `deploy/`. The host writes them. A missing one holds the pod in `CreateContainerConfigError`, as the
missing Secret `octomaton-github` does today, until the host provides it.

Everything else leaves `deploy/` for the host's repository, unchanged in content for the hub:

| Leaves | Hub (`delivery`'s `platform/octomaton/manifests` then, root `octomaton` of `kfirs/infra` now) | A second host |
| --- | --- | --- |
| ConfigMap `octomaton` | The hub's values, today's | The values its patches set |
| ConfigMap `octomaton-logs` | `OCTOMATON_LOGS_VIEW`, `_CLUSTER`, `_LOCATION`, today's | Its view, cluster and location |
| ExternalSecret `octomaton-github` | On `gcp-secret-manager`, today's; the target Secret keeps its name and keys | On its own store, the containers its infrastructure creates |
| HTTPRoute `octomaton` | Gateway `traefik/public`, listener `octomaton-dev`, `octomaton.dev`, `/github/hooks` | Its shared Gateway's `https` listener, a host name of its own |
| NetworkPolicies `octomaton` and `octomaton-logs` | Ingress from `traefik`, and from the Dashboard's pods in `tekton-pipelines` | Its own, or none |

### The host contract

What an installation provides, in the order a new host meets it. This is the README's new second section,
[Hosting Octomaton](#readme-and-docs).

| The host provides | How the hub does it | How a second host does it |
| --- | --- | --- |
| A GitHub App with the [permissions and events the README lists](https://cobranch.app/kfirs/octomaton/blob/main/README.md#user-content-github-app), installed where Octomaton serves, its webhook at `https://<host>/github/hooks` | App `octomaton-dev`, created by hand ([the hub's installation](https://cobranch.app/kfirs/infra/blob/main/docs/designs/octomaton.md#user-content-the-github-app)) | An App of its own |
| Secret `octomaton-github` in namespace `octomaton`, keys `app-id`, `private-key`, `webhook-secret` | An ExternalSecret on `gcp-secret-manager`, values in Secret Manager | An ExternalSecret on its own store, values in Secret Manager |
| ConfigMap `octomaton`: the [server's settings](https://cobranch.app/kfirs/octomaton/blob/main/README.md#user-content-server-configuration); `OCTOMATON_GITHUB_ALLOWED_OWNERS` required | `arikkfir-org`, `https://tekton.dev.kfirs.com`, Argo CD's webhook, `tooling` | Its own owner and Dashboard URL, Argo CD's webhook, its organization repository |
| `deploy/` applied as written, at a commit of its choosing, the image tagged | Root `octomaton` of `kfirs/infra`: a remote base at a version's tag, the same tag on the image | Application `octomaton`, a pinned commit, the same tag expression |
| Optionally `deploy/logs/` the same way, with ConfigMap `octomaton-logs`: the [step logs server's settings](https://cobranch.app/kfirs/octomaton/blob/main/README.md#user-content-archived-step-logs-octomaton-logs) | The same root; view `_Default` of project `arikkfir`, cluster `hub`, `me-west1-a` | Application `octomaton-logs`; its view, cluster and region |
| Additions through kustomize: labels, annotations, node placement | The root's patches: `kfirs.com/public-ingress`, node pool `system` | ServiceAccount annotations, node selectors |
| A route from the webhook's URL to Service `octomaton` port 80, `POST /github/hooks` only | HTTPRoute on `traefik/public`, listener `octomaton-dev` | HTTPRoute on the shared Gateway |
| Network admission: who reaches each Service | NetworkPolicies `octomaton` and `octomaton-logs` | Its own |
| Cloud identity for each ServiceAccount, with the roles the README names (telemetry for both; the log view for `octomaton-logs`) | `infra`'s Workload Identity principals and grants | Its infrastructure repository |
| The Dashboard's external logs URL, when `octomaton-logs` runs | TektonConfig `config`, in root `tekton` of `kfirs/infra` on cobranch.app ([Tekton](https://cobranch.app/kfirs/infra/blob/main/docs/designs/tekton.md)): `http://octomaton-logs.octomaton.svc.cluster.local/logs` | Its Tekton configuration |
| An admission boundary for what `deploy/` may create, if the host wants one | None: the root's delivery applies what the version holds | AppProject `octomaton`, pinned commit |
| Validation of `deploy/` as the host renders it | None: nothing renders the root before its delivery. `delivery`'s `ci` did, while Argo CD applied it ([CI](#ci)) | Its own CI |

Nothing in the contract names a gateway implementation, a secret store, a network policy engine, a node pool or a
cloud. The two cloud-specific pieces, telemetry and `octomaton-logs`, already degrade: without a metadata server
nothing is exported, and without `octomaton-logs` the Dashboard shows "Unable to fetch log" for pods that are gone.

### Server changes

| Setting | Today | After |
| --- | --- | --- |
| `OCTOMATON_GITHUB_ALLOWED_OWNERS` | Empty serves every installation of the App | Required and non-empty; the server exits at startup listing it among the problems, as it does for the App's ID. A host that forgot it would otherwise run the pipelines of anyone who installs the App, in its cluster, with its tenants' Secrets within reach of nothing but RBAC |
| `OCTOMATON_TEKTON_DASHBOARD_URL` | Optional; unset, check runs carry no details link | Unchanged: already the graceful fallback |
| `OCTOMATON_LOGS_*` | `VIEW`, `CLUSTER`, `LOCATION` required | Unchanged; they come from ConfigMap `octomaton-logs` instead of three entries of the Deployment's `env` |
| Telemetry | Exported to the Google Telemetry API when a GCP metadata server answers, else nothing | Unchanged: it follows where the server runs, and names no host |
| Test fixtures | Name the hub's organization | Unchanged: fixtures |

### CI

`deploy/manifests.sh` keeps its first half: `kustomize build` of `deploy/` and `deploy/logs/`, then kubeconform with
the default schemas. It loses the clone of `delivery`, the search for Applications, the patch probing and the "no
Application found" failure. `make manifests` and `ci`'s `manifests` step call it the same way; `DELIVERY=` goes. The
CRDs catalog goes with them: once the ExternalSecret and the HTTPRoute leave, `deploy/` and `deploy/logs/` hold only
built-in kinds, which the default schemas cover.

The as-deployed check moves to the host that owns the options. `delivery`'s `ci` gains a step that reads each
Application whose source is Octomaton's `deploy/`, fetches that repository at the revision the Application names,
and renders it with the Application's kustomize options the way Argo CD does, failing a targeted patch that matches
nothing (the probing `manifests.sh` does today, moved there). That check guards the right thing from the right
place: a rename in Octomaton's `deploy/` fails `delivery`'s next pull request and the hub's bump, not Octomaton's
every pull request. A second host does the same in its own CI when it bumps its pin. The hub's check went with its
Argo CD Applications on 2026-12-17: nothing renders root `octomaton` of `kfirs/infra` before its delivery.

### The reviewer's image

`images/reviewer/` and the pipelines `reviewer-image` and `reviewer-image-check` move to `tooling`, whose
`reviewer/pipelinerun.yaml` is the only thing that runs the image. The image keeps its name and `main` tag in the hub's
`images` repository, so nothing in `tooling`'s reviewer changes but the repository that publishes it. `tooling`'s
`publish` tenant, `ci-tooling-publish` (`octomaton.dev/branches: main`), gets `roles/artifactregistry.writer` on
`images` in `infra`, beside `ci-octomaton-release`'s, which then only `octomaton`'s own repository needs. The
[reviewer design](pr-reviewer.md) here keeps Octomaton's part (the trigger, organization pipelines, `secrets`,
`githubToken.repositories: all`) and names no reviewer or repository; the hub's reviewer, its use of them and the
image are `tooling`'s design's.

### README and docs

The README is the product's manual and reads in this order: what Octomaton is and how it works; **Hosting Octomaton**,
the contract above, with `deploy/`, the images and the GitHub App an installation creates; then, as today, repository
configuration, check runs, security, server configuration, archived step logs, development, architecture, releases.
The hub's App, domain, Application, project, node pool, IAM and the "every merge to `main` rolls out" sentence leave
it: they describe one installation.

| Page | After |
| --- | --- |
| [deployment](deployment.md) | The design of `deploy/` as a base any host applies: what it holds and why, the untagged images and the tag override, the Namespace in the base, the ConfigMaps and Secret the host writes. Its hub tables (objects' hub values, configuration values, endpoints at `kfirs.com`, roles, rollout history) move to `delivery`'s `docs/delivery/designs/octomaton.md`, the hub's installation |
| [octomaton.dev](octomaton-dev.md) | Keeps the product's identity: `octomaton.dev` as the Go module path, the labels' and configuration's API group. The hub's App, its webhook, the traffic through the hub's gateway and the Go import page move to `delivery`'s page; the [rename runbook](https://cobranch.app/kfirs/infra/blob/main/docs/runbooks/octomaton-rename.md), the hub's one-off migration, goes with them |
| [archived step logs](archived-step-logs.md) | Keeps the design of the server. The hub's view, grants, NetworkPolicy and Dashboard setting move to `delivery`'s page |
| [pull request reviewers](pr-reviewer.md) | Keeps Octomaton's settings for a review bot, naming no reviewer or repository; the image and the hub's reviewer go to `tooling`'s [reviewer design](../../tooling/designs/pr-reviewer.md) |
| [architecture](architecture.md), [principles](phase-2-octomaton.md), [retries](github-retries.md), [redaction](check-run-redaction.md), [Linear check](linear-check.md) | Unchanged: they describe the product |

`delivery`'s new page was where the hub's values lived, and other hub pages (`infra`'s IAM, `tooling`'s reviewer)
linked it instead of Octomaton's. The page moved to `kfirs/infra` with the hub's installation ([design](https://cobranch.app/kfirs/infra/blob/main/docs/designs/octomaton.md)).

## Decisions

| Decision | Why | Rejected |
| --- | --- | --- |
| The host writes the ConfigMaps; `deploy/` ships none | Every value in them is the host's; a ConfigMap of defaults is one the host patches, which is the coupling this removes | Defaults in `deploy/` for a host to patch (today); a Helm chart with values, which the hub's Argo CD overrides less directly than a Kustomize image and the second host would still fill in by hand |
| The route, the ExternalSecret and the NetworkPolicies leave | They name the host's gateway, store and namespaces, and no two hosts share them; Octomaton needs a Secret and a route, not a way of making them | Parametrizing them (a `sectionName` to patch, a store name to patch): still the host rewriting Octomaton's objects |
| `octomaton-logs` is its own kustomization, `deploy/logs/` | Its own workload on purpose (only it holds a log-reading grant, and it serves only inside the cluster), and a host decides whether to run it at all; a second Application needs no overlay, and takes the same revision and image override as the first | Part of the base, scaled to zero by hosts that don't want it; a Kustomize component, which needs the host to write an overlay |
| `OCTOMATON_GITHUB_ALLOWED_OWNERS` is required | An unset allow-list is a cluster that runs strangers' pipelines; both installations set it already | Keeping "empty serves everyone" for a public multi-tenant deployment nobody runs |
| Objects move between Applications by name, under `Prune=false` first | Argo CD adopts an object its source names; the host's Application takes the objects over when Octomaton's stops naming them, and `Prune=false` guarantees that the hand-over can't delete them whichever Application synced last | Renaming the moved objects (two ExternalSecrets owning one Secret conflict; a second route competes with the first); removing before adding (minutes without the webhook's route and with the Secret gone) |
| The as-deployed check moves to `delivery` (gone since 2026-12-17, with the hub's Argo CD Applications) | The options are `delivery`'s, so a mismatch is `delivery`'s to find; Octomaton's CI stops cloning a repository it has no business knowing | Keeping it in Octomaton with the host's repository as a parameter: still one host's check in the product's CI |
| The reviewer's image moves to `tooling` | `tooling` owns the reviewer, runs the image and is the only consumer; Octomaton built it only for the pipelines it took to publish from `main`, which `tooling` runs on `main` too | A repository of its own for one Dockerfile |
| The README leads with the contract | A host reads the README first, and today learns the hub's installation instead of what to provide | A separate `HOSTING.md`, one more page to keep in step |

## Security and failure modes

- The second host's AppProject already bounds what a pinned `deploy/` may create. After the split, it admits fewer
  kinds: no ConfigMap, ExternalSecret, HTTPRoute or NetworkPolicy from Octomaton's source. The hub had such a project,
  AppProject `octomaton`, until 2026-12-17. It has none now: root `octomaton` of `kfirs/infra` applies whatever the
  version it pins holds, as a delivery account bound to `cluster-admin`. The bump's review is the only bound.
- Moving the Secret's ExternalSecret: `creationPolicy: Owner` means the Secret is deleted with its ExternalSecret. The
  hand-over by name, under `Prune=false`, never deletes it; the slice order below holds that.
- A host that forgets ConfigMap `octomaton` sees `CreateContainerConfigError` on its pods, not a server that starts
  with no allow-list.
- `ci` here no longer fails when `delivery` renames something. `delivery`'s did, until the hub's installation left
  Argo CD; nothing checks the hub's rendering now. A second host's bump is checked by its own CI. A rename in `deploy/` is therefore a breaking change for hosts and says so in its pull
  request.
- Between slices 7 and 8 both repositories published the reviewer's image from the same Dockerfile and moved its
  `main` tag; since slice 8, `tooling` is its only publisher.

The hand-over of one of the moving objects, the route, across slices 2 to 5:

```mermaid
sequenceDiagram
  autonumber
  participant O as octomaton deploy/
  participant A as Application octomaton
  participant R as HTTPRoute octomaton
  participant E as Application octomaton-environment
  participant D as delivery platform/octomaton
  Note over O,R: slice 2
  O->>A: the route carries Prune=false
  A->>R: sync: annotated, otherwise as before
  Note over E,D: slice 3
  D->>E: the same route, by name and content
  E->>R: sync: adopted; Argo CD warns that two Applications share it
  Note over O,R: slice 4
  O->>A: deploy/ no longer names the route
  A-->>R: not pruned: Prune=false, and E now tracks it
  Note over E,D: slice 5
  D->>E: the route without Prune=false; AppProject octomaton no longer admits HTTPRoute
```

## Plan

Each slice is one pull request, deployable on its own, and leaves every installation working. The arrows are the
only ordering constraints; slices on different arrows are independent.

| # | Repository | Slice | Depends on | Done when |
| --- | --- | --- | --- | --- |
| 1 | octomaton | This pull request: the design, and `OCTOMATON_GITHUB_ALLOWED_OWNERS` required (config, its tests, the README's table) | none | The server refuses to start without it; both installations' ConfigMaps already set it, so nothing restarts differently |
| 2 | octomaton | The moving objects (ConfigMap `octomaton`, ExternalSecret `octomaton-github`, HTTPRoute `octomaton`, NetworkPolicies `octomaton` and `octomaton-logs`, and `octomaton-logs`'s ServiceAccount, Deployment, budget and Service) get `argocd.argoproj.io/sync-options: Prune=false`; `octomaton-logs` reads ConfigMap `octomaton-logs` through `envFrom` with `optional: true` beside its `env`, so the ConfigMap can arrive first | none | Argo CD shows the annotation; nothing else changes |
| 3 | delivery | `platform/octomaton/manifests` gains the five objects with today's content, `Prune=false` included (Argo CD reads the annotation from the live object, so a copy without it would drop the protection), plus ConfigMap `octomaton-logs`, deployed by the wrapper `octomaton-environment` under project `default` as the AppProject is; `ci` gains the as-deployed render of Octomaton's `deploy/`; `docs/delivery/designs/octomaton.md` is written with the hub's values | 2 | Both Applications name the objects (Argo CD's shared-resource warning, with identical content); the new ConfigMap exists; `delivery`'s `ci` renders `deploy/` with the Application's options |
| 4 | octomaton | `deploy/` drops the five objects; `octomaton-logs` moves to `deploy/logs/`, without the three `OCTOMATON_LOGS_*` entries of its `env` (its `envFrom` becomes required), keeping `Prune=false` until slice 5 hands it to Application `octomaton-logs`, after which a follow-up here removes it; `manifests.sh`, `Makefile` and `ci` validate `deploy/` and `deploy/logs/` as written only, with the default schemas; the README gets **Hosting Octomaton** and loses the hub; the designs are rewritten and the hub's parts moved per the table above; `arikkfir-org/docs` repoints its two links to the rename runbook (`README.md`, `hub/designs/docs-ownership.md`) at `delivery/runbooks/octomaton-rename.md` once slice 3 has published it | 3 | Argo CD's `octomaton` Application no longer lists the objects and `octomaton-environment` owns them; the webhook, the Secret and the Dashboard's archived logs keep working through the merge; `ci` passes without cloning `delivery` |
| 5 | delivery | Application `octomaton-logs` at `deploy/logs/`, same revision and tag override, in project `octomaton`, adopting the objects slice 4 left; the `Prune=false` annotation comes off the host's copies, the hand-over being over; AppProject `octomaton` drops ConfigMap, ExternalSecret, HTTPRoute and NetworkPolicy from its namespace whitelist | 4 | `octomaton-logs` is tracked by its own Application; the objects are prunable by their new owner again; a `deploy/` that named a dropped kind again would fail to sync |
| 6 | infra | `ci-tooling-publish` gets `roles/artifactregistry.writer` on repository `images` | none | Applied on merge; `ci-octomaton-release` keeps its grant until slice 8 |
| 7 | tooling | `reviewer/image/` (the Dockerfile as is) and pipelines `reviewer-image` and `reviewer-image-check` in its `.octomaton.yaml` and `.tekton/`; its reviewer design gains the image | 6 | A push to `tooling`'s `main` touching the image publishes `images/reviewer:main` |
| 8 | octomaton | `images/reviewer/`, the two pipelines and their `.tekton/` files go; the reviewer design drops the image; `infra` drops `ci-octomaton-release`'s grant on `images` in the same step or the next | 7 | The next review pulls an image `tooling` published |
| 9 | the second host's | Its manifests gain ConfigMaps `octomaton` and `octomaton-logs`, an ExternalSecret on its store, an HTTPRoute on its shared Gateway and its NetworkPolicies; its Application drops the patches that rewrote them and bumps the pin past slice 4; it adds Application `octomaton-logs` at `deploy/logs/` and its AppProject narrows like slice 5 | 4 | The second installation adds to `deploy/` and rewrites nothing in it |

Each slice's pull request also updates this page: it flips its row below to delivered, with the pull request's
number, so the page says at any time what is in and what is not.

| Slice | Status |
| --- | --- |
| 1 | delivered: [octomaton#39](https://cobranch.app/kfirs/octomaton/commit/31811e2e5c6c3bb3656942c2c2352d3713c1c6fa) |
| 2 | delivered: [octomaton#40](https://cobranch.app/kfirs/octomaton/commit/f96de5e7e66ac52594b6792d84793b6fb4a52d98) |
| 3 | delivered: [delivery#76](https://github.com/arikkfir-org/delivery/pull/76) |
| 4 | delivered: [octomaton#42](https://cobranch.app/kfirs/octomaton/commit/663a6f5a639771ba1b42bdce3cbecda18c3eb0f0) |
| 5 | delivered: [delivery#77](https://github.com/arikkfir-org/delivery/pull/77); [octomaton#43](https://cobranch.app/kfirs/octomaton/commit/93942e9ca5fb851b964aa75f72067b20ba0cdb90) takes `Prune=false` off `deploy/logs/`, the adoption being over |
| 6 | delivered: [infra#83](https://github.com/arikkfir-org/infra/pull/83) |
| 7 | delivered: [tooling#51](https://github.com/arikkfir-org/tooling/pull/51), with [delivery#78](https://github.com/arikkfir-org/delivery/pull/78) and [docs#67](https://github.com/arikkfir-org/docs/pull/67) |
| 8 | delivered: [octomaton#44](https://cobranch.app/kfirs/octomaton/commit/d0ef26e2622230a7147babf9985ae906c110e252); [infra#84](https://github.com/arikkfir-org/infra/pull/84) drops `ci-octomaton-release`'s grant on `images`, and [delivery#79](https://github.com/arikkfir-org/delivery/pull/79) its tenant's docs |
| 9 | pending |

Rollback is per slice and in reverse: 5 first, then 4 reverts to a `deploy/` that names the objects again, which
Argo CD adopts back; 3 then removes `delivery`'s copies; 8 and 7 revert independently of 1 to 5.

## Open questions

- Does the Namespace belong in the base? Both hosts take it with a patch for their labels, and Argo CD's
  `CreateNamespace` with `managedNamespaceMetadata` is the alternative the hub rejected once
  ([deployment](deployment.md#decisions)); a third host may want its own name.
