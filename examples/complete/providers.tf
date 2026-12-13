provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # VMs, their extensions and the SSH key, the network, the key vault, the package storage, and the
  # Guest Configuration assignments and the policy compliance results they report through.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.GuestConfiguration",
    "Microsoft.KeyVault",
    "Microsoft.Network",
    "Microsoft.PolicyInsights",
    "Microsoft.Storage",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
