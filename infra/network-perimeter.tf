# A network security perimeter around Key Vault and the queue watchdog's storage account (docs/DECISIONS.md, D27, D29),
# behind enable_network_perimeter. The tenant's policy turns off the public access of a vault or a storage account
# without its opt-out tag, and something in the tenant removes that tag: the runners then fail to read their keys, and
# the watchdog loses its host storage. In enforced mode the perimeter's rules decide who reaches each member, whatever
# its public access setting: this subscription's managed identities (the job, the scale rule's Key Vault reference,
# the queue watchdog) and the deployer's public IP address (Terraform writes the secrets' placeholders, azd uploads the
# watchdog's package).

variable "enable_network_perimeter" {
  description = "Put Key Vault and the watchdog's storage account in a network security perimeter, enforced (NETWORK_PERIMETER): reachable from this subscription's managed identities and the deployer's IP address only."
  type        = bool
}

# The address the deployer reaches Azure from, read at each plan: it changes with the network the laptop is on.
data "http" "deployer_ip_address" {
  count = var.enable_network_perimeter ? 1 : 0
  url   = "https://api.ipify.org"

  lifecycle {
    postcondition {
      condition     = self.status_code == 200 && can(cidrhost("${trimspace(self.response_body)}/32", 0))
      error_message = "Could not read the deployer's public IPv4 address from api.ipify.org."
    }
  }
}

resource "azurerm_network_security_perimeter" "main" {
  count               = var.enable_network_perimeter ? 1 : 0
  name                = "nsp-${var.environment_name}-${local.token}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_network_security_perimeter_profile" "runtime_clients" {
  count                         = var.enable_network_perimeter ? 1 : 0
  name                          = "runtime-clients"
  network_security_perimeter_id = azurerm_network_security_perimeter.main[0].id
}

resource "azurerm_network_security_perimeter_access_rule" "from_subscription" {
  count                                 = var.enable_network_perimeter ? 1 : 0
  name                                  = "from-this-subscription"
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.runtime_clients[0].id
  direction                             = "Inbound"
  subscription_ids                      = ["/subscriptions/${var.subscription_id}"]
}

resource "azurerm_network_security_perimeter_access_rule" "from_deployer" {
  count                                 = var.enable_network_perimeter ? 1 : 0
  name                                  = "from-the-deployer"
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.runtime_clients[0].id
  direction                             = "Inbound"
  address_prefixes                      = ["${trimspace(data.http.deployer_ip_address[0].response_body)}/32"]
}

resource "azurerm_network_security_perimeter_association" "key_vault" {
  count                                 = var.enable_network_perimeter ? 1 : 0
  name                                  = "key-vault"
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.runtime_clients[0].id
  resource_id                           = module.key_vault.id
  access_mode                           = "Enforced"

  # The rules first: an enforced association without them would cut every client off for a moment.
  depends_on = [
    azurerm_network_security_perimeter_access_rule.from_subscription,
    azurerm_network_security_perimeter_access_rule.from_deployer,
  ]
}

resource "azurerm_network_security_perimeter_association" "queue_watchdog_storage" {
  count                                 = var.enable_network_perimeter ? 1 : 0
  name                                  = "queue-watchdog-storage"
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.runtime_clients[0].id
  resource_id                           = module.queue_watchdog_storage.id
  access_mode                           = "Enforced"

  depends_on = [
    azurerm_network_security_perimeter_access_rule.from_subscription,
    azurerm_network_security_perimeter_access_rule.from_deployer,
  ]
}

output "NETWORK_PERIMETER_ID" { value = var.enable_network_perimeter ? azurerm_network_security_perimeter.main[0].id : "" }

moved {
  from = azurerm_network_security_perimeter_profile.key_vault
  to   = azurerm_network_security_perimeter_profile.runtime_clients
}
