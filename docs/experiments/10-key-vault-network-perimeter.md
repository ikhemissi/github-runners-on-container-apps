# 10 — Key Vault in a network security perimeter

**Date:** 2026-12-01 · **Answers:** Q1 · **Versions:** Terraform 1.15.8, azurerm 4.81.0, azd 1.40.0, Azure CLI 2.88.0, Network Security Perimeter (generally available for Key Vault), francecentral

## Goal

Keep the runners working when an organization's policy sets the vault's public network access to `Disabled`. In some tenants, a policy turns public access off on a vault that lacks an opt-out tag, and the tag doesn't always stay on: the runners then fail to read their keys every day. The policy accepts `Disabled` or `SecuredByPerimeter`. Confirmed if, in a network security perimeter in enforced mode, every client still reaches the vault with its public access `Disabled`: the deployer, the scale rule's Key Vault reference, the runner's entrypoint and the queue watchdog. Fallback if not: the private endpoint (`PRIVATE_NETWORKING`, D21).

## Setup

- The environment of experiments 06–09: runners in a virtual network behind the egress proxy, the queue watchdog outside it, Key Vault public with Entra authentication and RBAC, no private endpoint, no firewall rules.
- [infra/network-perimeter.tf](../../infra/network-perimeter.tf) behind `NETWORK_PERIMETER`: a perimeter, one profile, two inbound rules (this subscription; the deployer's public IPv4 address, read from `api.ipify.org` at each plan) and the vault's association in `Enforced` mode, created after the rules.

## Steps

1. Offline: `terraform test` in `infra/` (a new run checks the enforced association, the subscription rule, the deployer's `/32` and that no virtual network is needed).
2. `azd env set NETWORK_PERIMETER true`, `azd hooks run preprovision` (the preview doesn't run it, and the state account needed its tags and access back), `azd provision --preview`, `azd provision`.
3. Set the vault's public access to `Disabled` by hand, as the policy does: `az keyvault update --public-network-access Disabled`.
4. The deployer: `az keyvault secret show` from the laptop.
5. The runner: the smoke test in the target repository.
6. The scale rule: re-apply the job's Key Vault-referenced secret unchanged (`az containerapp job secret set … keyvaultref:…,identityref:…`), which makes the platform read it again, then a second smoke test.
7. The watchdog: its next timer run, in Application Insights.

## Result

1. 9 runs pass, 0 fail.
2. Preview: 5 to add (the perimeter, its profile, two rules, the association), 15 tag-only updates, 0 to destroy. Applied in 3 min 24 s; the association is `Enforced`, `Succeeded`.
3. `publicNetworkAccess`: `Disabled`. It stays as it is: an enforced association overrides it ([Key Vault network security](https://learn.microsoft.com/en-us/azure/key-vault/general/network-security)).
4. The deployer read the secret's metadata, through the IP rule.
5. Smoke test queued at 20:07:54 UTC, running at 20:08:52, green at 20:09:15: the entrypoint read the Registrar App's key.
6. The job update `Succeeded` (in experiment 06, an unreachable vault made the same kind of update fail with `Unable to get value using Managed identity`). Second smoke test queued at 20:13:46, running at 20:14:54, green at 20:15:16: the scale rule started it with the key it had just read.
7. The 20:15 run checked the 5 repositories (`ai-agent-evals-zero-to-hero: 0 job(s) queued for 00:05:00 or more, 1 in progress, 1 execution(s) running`): it read the Scaler App's key and called GitHub.

## Conclusion

A perimeter in enforced mode keeps every client of the vault working whatever its public access setting, with no virtual network change, no private endpoint and no change to the deployer's workflow: the platform's Key Vault reference and the managed identities pass the subscription rule, the deployer its IP rule. The vault is no longer open to the whole internet: only this subscription's identities and one address reach it.

Not shown: a refused request (no client outside the rules was tried); the policy's own change overnight, to check the next day; the watchdog's storage account, which the same kind of policy can turn off (not in the perimeter); the deployer from another network until the next plan updates its rule.
