# 12 — The queue watchdog's storage account in the perimeter

**Date:** 2026-12-02 · **Answers:** Q1 · **Versions:** Terraform 1.15.8, azurerm 4.81.0, azd 1.40.0, Azure CLI 2.88.0, Azure Functions Flex Consumption (host 4.1055), francecentral

## Goal

Keep the queue watchdog working when an organization's policy sets its storage account's public network access to `Disabled`, as it does for Key Vault (experiment 10). The account holds the Functions host's state (timer leases, secrets) and the deployment package; its clients are the function's managed identity and, when deploying, azd from the deployer's machine. Confirmed if, with public access `Disabled` and the account in the same enforced perimeter, the host restarts, its timer runs succeed, `azd deploy` works and the deployer reads the account.

## Setup

- The perimeter of experiment 10 ([infra/network-perimeter.tf](../../infra/network-perimeter.tf)). Its profile, renamed from `key-vault` to `runtime-clients` since it now serves two members, keeps the same two inbound rules: this subscription, and the deployer's public IPv4 address.
- A second association, `queue-watchdog-storage`, enforced, for the watchdog's storage account (shared keys disabled, D26).

## Steps

1. `terraform test` in `infra/` (the perimeter run also checks the storage account's enforced association).
2. `azd hooks run preprovision`, `azd provision --preview`, `azd provision`.
3. Set the account's public access to `Disabled` by hand.
4. From the laptop: `az storage container list --auth-mode login`.
5. `az functionapp restart`, then `azd deploy watchdog`.
6. Read the next two timer runs in the workspace (`AppRequests`, `AppExceptions`, `AppTraces`).
7. Run the smoke test (the vault's association was replaced).

## Result

1. 9 runs pass, 0 fail.
2. Preview: 5 to add, 15 to change (tags), 4 to destroy: the renamed profile forces the replacement of its two rules and of the vault's association. Applied; both associations `Enforced`, `Succeeded`.
   - The vault's public access was `Disabled` (the policy had run again); re-enabling it by hand before the apply was refused: the policy rewrote the request to `Disabled` since the vault had no opt-out tag at that moment. The vault was without the perimeter for the length of the replacement; no runner failed in that window (`ContainerAppSystemLogs`: only normal exits).
3. The account's public access: `Disabled`.
4. The deployer listed the account's containers (`azure-webjobs-hosts`, `azure-webjobs-secrets`, `watchdog-package`).
5. The restart succeeded at 12:42:33 UTC; `azd deploy watchdog` succeeded in 28 s.
6. `StartQueuedRunners` at 12:45:00 (10.6 s) and 12:50:00 (13.5 s): both succeeded, no exception, no error trace; each logged its decisions for the five repositories (`0 job(s) queued for 00:05:00 or more … starting 0`).
7. Smoke test queued at 12:56:09, running at 12:57:11, green at 12:57:33.

## Conclusion

The same perimeter and rules that keep Key Vault reachable keep the watchdog's storage account reachable with its public access `Disabled`: the Functions host (managed identity, subscription rule), azd's deployment and the deployer (IP rule). Every resource the tenant's public-access policy can turn off is now covered.

To remember: renaming a perimeter profile replaces its rules and associations; do it only while the members' public access is `Enabled`, which the policy allows only once their opt-out tag is back (provision first, then rename).

Not shown: the Functions host after a long idle period with public access `Disabled` (to read in tomorrow's runs); a refused request from outside the rules.
