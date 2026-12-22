# The version is the commit's short SHA, as Cobranch's delivery tags the images.
VERSION        ?= $(or $(shell git rev-parse HEAD 2>/dev/null | cut -c1-7),dev)
IMAGES         ?= me-west1-docker.pkg.dev/arikkfir/octomaton
GO             ?= go
KO             ?= $(GO) run github.com/google/ko@v0.19.1
K8S_IMAGE      ?= docker.io/alpine/k8s:1.37.1
LAYOUTS        ?= .ci/images

.PHONY: all test vet lint manifests build image layouts tidy fmt clean

all: test build

## test: go vet and the race-enabled test suite
test: vet
	$(GO) test -race -count=1 ./...

vet:
	$(GO) vet ./...

## lint: validate this repository's own .octomaton.yaml and PipelineRuns
lint:
	$(GO) run ./cmd/octomaton-lint .

## manifests: render deploy/ and deploy/logs/ as written and validate them
manifests:
	rm -rf .ci/manifests
	docker run --rm -v "$(CURDIR):/src" -w /src -u "$$(id -u):$$(id -g)" -e HOME=/tmp \
		--entrypoint sh $(K8S_IMAGE) deploy/manifests.sh .ci/manifests

## build: static binaries in bin/: octomaton and octomaton-logs (the servers) and octomaton-lint
build:
	CGO_ENABLED=0 $(GO) build -trimpath -ldflags "-s -w -X octomaton.dev/internal/system/buildinfo.version=$(VERSION)" -o bin/ ./cmd/...

## image: build and push the images of HEAD with ko, tagged with its short SHA (needs registry credentials)
image:
	@git diff --quiet HEAD || { echo "Commit your changes first: the images are tagged with the commit" >&2; exit 1; }
	VERSION=$(VERSION) KO_DOCKER_REPO=$(IMAGES)/octomaton $(KO) build --bare --tags=$(VERSION) ./cmd/octomaton
	VERSION=$(VERSION) KO_DOCKER_REPO=$(IMAGES)/octomaton-logs $(KO) build --bare --tags=$(VERSION) ./cmd/octomaton-logs

## layouts: build the images of HEAD with ko as OCI image layouts under LAYOUTS, pushing nothing
layouts:
	VERSION=$(VERSION) KO_DOCKER_REPO=octomaton $(KO) build --push=false --bare --oci-layout-path=$(LAYOUTS)/octomaton ./cmd/octomaton
	VERSION=$(VERSION) KO_DOCKER_REPO=octomaton-logs $(KO) build --push=false --bare --oci-layout-path=$(LAYOUTS)/octomaton-logs ./cmd/octomaton-logs

tidy:
	$(GO) mod tidy

fmt:
	gofmt -w .

clean:
	rm -rf bin .ci
