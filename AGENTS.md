# AGENTS.md — Ephemeral GitHub Actions runners on Azure Container Apps

This repository is a **spike**: it answers questions by experiment, within a time box (6 phases, stop and report after each). Nothing here is production code. Read [README.md](README.md) for the questions and the status.

## How the spike works

- **Questions first:** [docs/QUESTIONS.md](docs/QUESTIONS.md) lists what we want to know. Every experiment answers at least one question; a question can need several experiments.
- **One experiment, one file:** `docs/experiments/NN-<slug>.md` from [the template](docs/experiments/TEMPLATE.md): goal, setup, steps, result, evidence (commands, outputs, screenshots, queries), conclusion. Number them in the order they run; never renumber.
- **Evidence over opinion:** record what was observed, with the date and the versions involved. Products change: a result without a date and a version cannot be retested.
- **Findings:** [docs/FINDINGS.md](docs/FINDINGS.md) answers each question in one paragraph, with links to the experiments. Update it after every experiment, and the "Key findings" of the README (one line per question) with it. Keep the README's setup diagram in step with the infrastructure.
- **Retest plan:** [docs/RETEST-PLAN.md](docs/RETEST-PLAN.md) lists what to run again when a product or a version changes.
- **Demo:** [docs/DEMO-RUNBOOK.md](docs/DEMO-RUNBOOK.md) is the step-by-step script for showing the results, written for someone else to run.
- **Time box:** when it runs out, stop and write the findings, including "unanswered" with what blocked it.
- **Ask before deciding** when a choice changes what the spike can conclude; propose a default.

## Rules

- **Never commit secrets**, keys, tokens, tenant or subscription IDs, or real user data. Use your own Entra identity (Azure CLI) and managed identities; local settings go to `.env` (git-ignored).
- **Generalize what you write:** the findings may be shared; customer, employer-internal and personal details stay out.
- Code is throwaway but must stay readable by another developer: small scripts in `src/`, one per experiment when useful, named after it (`src/03_call_with_obo.py`), each with a one-line purpose at the top, explicit names, no clever tricks, settings from the environment.
- **Commits:** conventional commits (`docs(experiment): 03 …`, `feat(spike): …`), ending with the trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.
- **At the end:** harvest the reusable learnings into the knowledge base (pitfalls, findings, decisions), generalized.

## Infrastructure

- **One Terraform root** (`infra/`, one state), one file per part of the architecture. The files from shared building blocks (`container-apps-environment.tf`, `container-registry.tf`, `key-vault.tf`, `monitoring.tf`, `main.tf`, `providers.tf`, …), the modules in `infra/modules/` and the hook steps in `infra/hooks/<event>/` stay as they are, so that their improvements can be merged in later. Put the spike's own resources in a new file of `infra/` (calling a module of `infra/modules/` where one fits), its settings as variables mapped in `infra/main.tfvars.json`, its outputs as azd values, and its steps in `infra/hooks/<event>/NN-<name>.sh`.
- **Before every `azd provision`:** `azd provision --preview` (one plan for the whole root) and read it: only expected adds and changes, no unexpected destroy. Module tests: `terraform init -backend=false && terraform test` in `infra/modules/<module>`.

## Runner image

- `runner/` holds the image (`Dockerfile`) and `entrypoint.sh`. Pin every version (base image by digest, tools with checksums); never print or store a token, key or JIT configuration.
- Checks: `make lint` (shellcheck, hadolint) and `make test` (builds the image with Podman, starts its tools, runs the entrypoint's offline tests in it). CI runs both.
- Workflows that run on the self-hosted runners go to `examples/target-repository/`, never to this public repository's `.github/workflows/`.
- Requirements: `docs/prd/PRD-001-ephemeral-runners.md`; record any departure from it in `docs/DECISIONS.md`.

## Code humans can maintain

Everything here must be maintainable by human developers, whoever (or whatever) wrote it. A developer new to the project understands a module in minutes and changes it with confidence.

- **Simple and explicit over clever:** no metaprogramming, hidden magic or generic frameworks; an abstraction only when a second real use exists.
- **One role per unit:** a module states its role in one or two lines at the top; a function does one thing and fits on a screen (about 40 lines), otherwise split it into named steps.
- **Names carry meaning:** domain words, full words, booleans that read as questions; no single letters except short loop indices.
- **Flat control flow:** early returns, named intermediate values, no dense one-liners or formatter opt-outs.
- **Comments explain why** (the decision, the constraint, a link to the design or ADR), never what the code already says.
- **Consistency beats preference:** follow the patterns already in the repository before introducing a new one.
- **Few dependencies:** ask before adding one; prefer the standard library and what is already used.
- **Tests read as documentation:** named after the behaviour or spec scenario they check; arrange, act, assert.
- **Read your diff as a reviewer before calling a change done;** if a piece cannot be explained simply, rewrite it.

## Known pitfalls

If `.fast-start/pitfalls.md` exists (local only, git-ignored: never commit, copy or quote it), read it before changing
infrastructure or services: it lists pitfalls known for this kind of project.

- Runners fail to read Key Vault (403) after a quiet night: a tenant policy turned the vault's public access off once its opt-out tag was removed; set `NETWORK_PERIMETER=true` (D27, experiment 10).
- `azd provision --preview` fails with 403 on the Terraform state: the preview runs no hooks; run `azd hooks run preprovision` first.
- `az keyvault update --public-network-access Enabled` answers `Disabled`: the tenant's policy rewrites the request while the opt-out tag is missing; `azd provision` (tags first) instead, before replacing a perimeter association (experiment 12).
Add a pitfall here every time something bites you, in one line: the symptom, then what to do.
