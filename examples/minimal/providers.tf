provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # VM and its extension, the virtual network, and the Guest Configuration assignments and the
  # policy compliance results they report through.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.GuestConfiguration",
    "Microsoft.Network",
    "Microsoft.PolicyInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
