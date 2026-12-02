# Questions

| # | Question | Experiments | Status |
|---|---|---|---|
| Q1 | Can ephemeral, single-use GitHub Actions runners on Azure Container Apps jobs run a private repository's workflows (up to about 3 hours) securely, without PATs or stored secrets, at zero idle cost? | 01–12 | answered: yes, for workflows that need no container engine, up to the 3.5-hour replica timeout (a 3-hour job ran), at near-zero idle cost, also where a tenant policy turns off Key Vault's and Storage's public access (10, 12) ([FINDINGS](FINDINGS.md)) |
| Q2 | Does a JIT runner registered with a GitHub App's installation token take exactly one job, then leave the repository's runner list? | 01, 03 | answered (01, 03): one job, then gone, locally and on Container Apps |
| Q3 | Do the labels a JIT runner reports match what the KEDA scaler counts and what workflows request? | 01, 04, 09 | answered: a JIT runner reports only its given labels, so workflows use `runs-on: aca-agent` (D9), and the scaler counts `aca-agent` with `noDefaultLabels` (04); once, GitHub's status-filtered run list left a queued run out, which a queue watchdog now covers (09) |
| Q4 | Does the scaler start exactly one execution per queued job, and none when idle (0 → 0, 1 → 1, 4 with max 3 → 3 then 1)? | 04 | answered: yes with `enableEtags=false`; with ETags it over-counted (D15) |
| Q5 | Can a job step still reach the managed identity endpoint once its variables are cleared, and what could it get? | 03 | answered: it reaches it but gets HTTP 403 without the header, which no process keeps, even as root |
| Q6 | Does a job over its `timeout-minutes` stop, and its execution end before the replica timeout? Are runners ever left offline? | 03, 04, 06, 08 | answered: 10 jobs at once, and a job cancelled at its timeout, left no execution and no runner; the execution ends within seconds of the cancellation |
| Q7 | Which `sub` claim does the repository's OIDC token carry, and does `azure/login` work with it and no secret? | 05 | answered: the format with immutable IDs; `azure/login` works without a secret (D16) |
| Q8 | How long does an execution take to start (image of 2.5 GB), and what does a month cost? | 03, 04, 06, 11 | answered: about 30 s from an execution's start to its job (15 s image pull), about a minute from queued to running; a per-job Terraform provider cache saves 10–15 s in multi-module jobs (11); 0.58 and 1.50 USD a day measured, the registry (0.1666 USD a day) the main idle cost; a full month remains to measure |
| Q9 | Can the Copilot cloud agent run on these runners (firewall, setup steps)? | 05, 06, 07 | answered: yes, with its integrated firewall off and the egress proxy; sessions must be started with Environment → Actions (D23) |

Status: `open`, `answered`, `partly answered`, `unanswered` (with what blocked it).
