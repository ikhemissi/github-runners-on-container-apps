# 11 — A Terraform provider cache within each job

**Date:** 2026-12-02 · **Answers:** Q8 · **Versions:** runner image `gh-runner:65b45be` (actions-runner 2.338.2), Terraform 1.15.8 (`hashicorp/setup-terraform` v4.0.1), egress proxy on, francecentral

## Goal

Shorten Terraform CI jobs that run `terraform init` in several folders (one per module): today each `init` downloads the same providers again, through the egress proxy. Confirmed if the step that runs those inits gets shorter while nothing is shared between jobs (single-use runners stay isolated, D28).

## Setup

- Step timings of the five target repositories' last jobs (2026-12-01): jobs take 6–125 s; besides `setup-go` (40 s, a separate question), the longest repeatable step was "validate and test every module", 52–54 s, one `init` per module.
- The image sets `TF_PLUGIN_CACHE_DIR=/home/runner/.terraform.d/plugin-cache` and creates the folder, which Terraform doesn't create itself ([runner/Dockerfile](../../runner/Dockerfile)); `make test` checks it is writable.
- Terraform uses the cache only for providers matching a lock file's checksums. A repository that commits no lock file opts in with `TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE=true` ([Terraform CLI configuration](https://developer.hashicorp.com/terraform/cli/config/config-file#provider-plugin-cache)).
- Two jobs measured: a module repository's `validate` (4 modules, no lock files, the opt-in set in a draft pull request) and an application repository's `terraform` (a root `init` in "Validate", then 5 module `init`s in "Test", lock files committed, no change).

## Steps

1. Baseline on the old image (`e1410b7`): re-run each job (`gh run rerun --job`) and read the step durations from the API.
2. Build `gh-runner:65b45be`, `azd provision --preview` (0 to add, 19 to change: the image on 5 jobs and tag updates, 0 to destroy), `azd provision`.
3. Re-run each job twice; count in the logs the providers taken from the cache.

## Result

| Job (step) | Before | After | Gain |
|---|---|---|---|
| Module repository, `validate` ("Validate and test every module") | 52, 60, 54, 52, 53 s | 45, 42 s | about −10 s (−19 %) |
| Application repository, `terraform` ("Test", 5 module inits) | 24, 25, 25, 24 s | 10, 11 s | about −14 s (−57 % of the step) |
| Application repository, `terraform` ("Validate", the first init) | 11, 14, 12 s | 12, 13 s | none: the first init still downloads |

- Module repository's log: 4 inits, 4 providers downloaded, 8 taken from the shared cache.
- All runs succeeded. The image grew by one empty folder.

## Conclusion

A provider cache scoped to the job saves 10–15 s per Terraform job that runs `init` in several folders, with no shared state between jobs; a job with a single `init` gains nothing. A repository without lock files needs the opt-in variable (or, better, committed lock files). Downloads are not the main cost of these jobs: a minute from queued to running remains the largest wait.

Not shown: the effect on `setup-go`'s 40 s (a toolchain in the image, its own cache off), left for later if needed.
