# Operations

How to see what the runners do, and what to do when something looks wrong. The queries run in the Log Analytics workspace of the resource group (portal: the workspace → Logs), or from a shell:

```bash
export AZD_CONFIG_DIR=~/.azd-<tenant>   # if azd uses its own profile (BOOTSTRAP.md)
ws=$(az monitor log-analytics workspace list -g "$(azd env get-value AZURE_RESOURCE_GROUP)" --query "[0].customerId" -o tsv)
az monitor log-analytics query -w "$ws" --analytics-query "$(cat query.kql)" -o json
```

Replace the job's name in `let job = …` with `azd env get-value RUNNER_JOB_NAME`. Logs reach the workspace a few minutes late.

## Serve another repository

1. Install the Registrar and Scaler GitHub Apps on the repository (the account's installation: same installation IDs).
2. `azd env set RUNNER_EXTRA_REPOS "key=repository,key=repository"` (keys: 1 to 6 lowercase letters or digits), then
   `azd provision --preview` (only new jobs are added) and `azd provision`. Each job is `job-runner-<environment>-<key>`
   (`azd env get-value RUNNER_EXTRA_JOB_NAMES`).
3. Workflows ask for `runs-on: aca-agent`. A domain they need beyond the allowlist: `egress-proxy/allowlist.txt`, a new
   proxy image tag, then `azd provision`.

## Queries

**Executions per day**, and how many failed:

```kusto
// Executions per day, and how many ended with a non-zero exit code.
let job = "job-runner-runners-dev";
ContainerAppSystemLogs
| where JobName == job and Reason == "ContainerTerminated"
| extend exitCode = toint(extract(@"exit code '(\d+)'", 1, Log))
| summarize executions = count(), failed = countif(exitCode != 0) by day = bin(TimeGenerated, 1d)
| order by day desc
```

**Durations** (one short job: about 1 minute; an execution removed for lack of a job: about 6):

```kusto
// How long executions last, per day (minutes, from creation to completion).
let job = "job-runner-runners-dev";
let created = ContainerAppSystemLogs
    | where JobName == job and Reason == "SuccessfulCreate"
    | extend execution = extract(@"Job Execution '([^']+)'", 1, Log)
    | project execution, created = TimeGenerated;
let ended = ContainerAppSystemLogs
    | where JobName == job and Reason == "Completed"
    | extend execution = extract(@"Execution '([^']+)'", 1, Log)
    | project execution, ended = TimeGenerated;
created
| join kind=inner ended on execution
| extend minutes = (ended - created) / 1m
| summarize executions = count(), p50 = round(percentile(minutes, 50), 1), p95 = round(percentile(minutes, 95), 1),
    longest = round(max(minutes), 1) by day = bin(created, 1d)
| order by day desc
```

**Entrypoint problems**: failures, errors, and runners removed by the idle watchdog:

```kusto
// What the entrypoint reported besides the normal phases: failures (exit), errors, and runners removed for lack of a job (idle).
let job = "job-runner-runners-dev";
ContainerAppConsoleLogs
| where JobName == job and Log startswith "{"
| extend entry = parse_json(Log)
| where tostring(entry.phase) in ("exit", "error", "idle")
| project TimeGenerated, phase = tostring(entry.phase), runner = tostring(entry.runner), message = tostring(entry.message)
| order by TimeGenerated desc
```

**Start-up time** (about 30 s for the 2.5 GB image, November 2026):

```kusto
// Seconds from an execution's creation to its runner starting (image pull, Key Vault, GitHub calls).
let job = "job-runner-runners-dev";
let created = ContainerAppSystemLogs
    | where JobName == job and Reason == "SuccessfulCreate"
    | extend execution = extract(@"Job Execution '([^']+)'", 1, Log)
    | project execution, created = TimeGenerated;
ContainerAppConsoleLogs
| where JobName == job and Log startswith "{"
| extend entry = parse_json(Log)
| where tostring(entry.phase) == "run"
| project execution = tostring(entry.execution), started = TimeGenerated
| join kind=inner created on execution
| extend seconds = (started - created) / 1s
| summarize executions = count(), p50 = round(percentile(seconds, 50)), p95 = round(percentile(seconds, 95)) by day = bin(created, 1d)
| order by day desc
```

**What the scaler counted** (see [D15](DECISIONS.md)):

```kusto
// The queued jobs the scaler counted, every 5 minutes: above zero with nothing queued means it over-counts (D15).
let job = "job-runner-runners-dev";
ContainerAppSystemLogs
| where JobName == job and Reason in ("KEDAJobMetricActive", "KEDAJobMetricInactive")
| extend counted = todouble(extract(@"MetricValue: ([\d.]+)", 1, Log))
| summarize counted = max(counted) by bin(TimeGenerated, 5m)
| order by TimeGenerated desc
```

**Requests the egress proxy denied** (with `EGRESS_PROXY`), by host:

```kusto
// Requests the egress proxy denied, by host: each is a domain a workflow tried to reach (add it to the allowlist if needed).
ContainerAppConsoleLogs
| where ContainerAppName startswith "ca-egress-proxy"
| extend fields = split(tostring(Log), " ")
| where tostring(fields[2]) startswith "TCP_DENIED"
| summarize requests = count(), lastSeen = max(TimeGenerated) by host = tostring(fields[4])
| order by lastSeen desc
```

Expected and left denied: Azure CLI telemetry (`dc.services.visualstudio.com`). Lines `NONE_NONE/000` are connections closed without a request (health probes), not denials.

**What the queue watchdog started** ([D26](DECISIONS.md)): each line is a time the scaler left jobs without a runner.

```kusto
// The queue watchdog's warnings (it started executions) and errors, newest first.
AppTraces
| where AppRoleName startswith "func-watchdog" and SeverityLevel >= 2
| project TimeGenerated, SeverityLevel, Message
| order by TimeGenerated desc
```

## When something looks wrong

| Symptom | Check | Fix |
|---|---|---|
| A job waits for a runner | The workflow asks for `runs-on: aca-agent` (not `[self-hosted, aca-agent]`); query 5 counts it; `az containerapp job execution list` shows executions | A failed execution: query 3 gives the phase and reason (exit 1 settings, 2 Azure, 3 GitHub) |
| Jobs queued for minutes, and the scaler counts 0 | `gh api 'repos/<owner>/<repo>/actions/runs?status=queued'` misses a run that `actions/runs` lists as `queued`; query 7 | The queue watchdog starts executions within 10 minutes ([D26](DECISIONS.md)); at once: `az containerapp job start -n <job> -g <resource group>`, once per queued job |
| Executions start with nothing queued | Query 5 above zero while idle | `enableEtags` must stay `false`; the watchdog ends each idle execution after `RUNNER_IDLE_TIMEOUT` |
| A runner stays listed, offline | Settings → Actions → Runners of the target repository | Remove it there (`gh api -X DELETE repos/<owner>/<repo>/actions/runners/<id>`); look for its execution in query 3 |
| Key Vault read fails at start (exit 2) | The key secret's latest version is the PEM, not the placeholder; the runtime identity's role on that secret | Upload the key again ([BOOTSTRAP](BOOTSTRAP.md#3-upload-the-keys-to-key-vault)) |
| Key Vault or the watchdog's storage answers 403 after a quiet night | `az keyvault show … --query properties.publicNetworkAccess` (or `az storage account show`) says `Disabled`: a policy switched it off | `azd env set NETWORK_PERIMETER true`, preview, provision: the perimeter admits the subscription's identities whatever that setting ([D27](DECISIONS.md), [D29](DECISIONS.md)); from a new network, provision again to update your address |
| A workflow fails on a download, behind the proxy | Query 6: the domain denied at that time | Add it to the allowlist ([BOOTSTRAP](BOOTSTRAP.md#6-images-and-egress-control-phase-6)) |
| No execution starts, behind the proxy | `KEDAScalerFailed` in `ContainerAppSystemLogs` (the scaler can't reach GitHub); the proxy app's replica is running | `azd provision` refreshes GitHub's API addresses in the network security group |
| `azd provision` fails with 403 `AuthorizationFailure` on the state | The Terraform state account's public network access and tags | `azd hooks run preprovision` re-applies them ([BOOTSTRAP](BOOTSTRAP.md#6-images-and-egress-control-phase-6)) |
| The budget alert arrives | Cost analysis of the resource group; query 1 and 2 for unusual volume or durations | Lower `RUNNER_MAX_EXECUTIONS`, find long or idle executions |

Stop a running execution: `az containerapp job stop -n <job> -g <resource group> --job-execution-name <execution>`. Rotate a GitHub App key: [BOOTSTRAP](BOOTSTRAP.md#3-upload-the-keys-to-key-vault).
