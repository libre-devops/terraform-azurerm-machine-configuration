# Plan-time tests for the module. The azurerm provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

run "onboards_and_assigns_windows_and_linux" {
  command = plan

  variables {
    guest_configuration_extensions = {
      AzurePolicyforWindows = {
        virtual_machine_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.Compute/virtualMachines/vm-win"
        os_type            = "Windows"
      }
      AzurePolicyforLinux = {
        virtual_machine_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.Compute/virtualMachines/vm-lnx"
        os_type            = "Linux"
      }
    }

    machine_configuration_assignments = {
      win_baseline = {
        name               = "AzureWindowsBaseline"
        virtual_machine_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.Compute/virtualMachines/vm-win"
        location           = "uksouth"
        assignment_type    = "Audit"
        version            = "1.*"
      }
      iis_custom = {
        name               = "IISHardening"
        virtual_machine_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.Compute/virtualMachines/vm-win"
        location           = "uksouth"
        assignment_type    = "ApplyAndAutoCorrect"
        content_uri        = "https://ldopkgs.blob.core.windows.net/packages/iis-hardening_1.0.0.zip"
        content_hash       = "ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789"
        parameters         = { "Minimum TLS Version;ExpectedValue" = "1.2" }
      }
    }

    policy_assignments = {
      linux_cis = {
        display_name = "Linux CIS baseline"
        scope_type   = "resource_group"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc"
        location     = "uksouth"
        builtin      = "linux_cis"
      }
    }
  }

  assert {
    condition     = azurerm_virtual_machine_extension.guest_config["AzurePolicyforWindows"].publisher == "Microsoft.GuestConfiguration"
    error_message = "Windows onboarding extension should use the Microsoft.GuestConfiguration publisher."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.guest_config["AzurePolicyforWindows"].type == "ConfigurationforWindows"
    error_message = "Windows onboarding extension type should be ConfigurationforWindows."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.guest_config["AzurePolicyforLinux"].type == "ConfigurationForLinux"
    error_message = "Linux onboarding extension type should be ConfigurationForLinux."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.guest_config["AzurePolicyforWindows"].type_handler_version == "1.29"
    error_message = "Windows extension should default to the 1.29 type handler version."
  }

  assert {
    condition     = length(azurerm_policy_virtual_machine_configuration_assignment.this) == 2
    error_message = "Two per machine assignments should be created."
  }

  assert {
    condition     = azurerm_policy_virtual_machine_configuration_assignment.this["iis_custom"].configuration[0].assignment_type == "ApplyAndAutoCorrect"
    error_message = "The custom IIS assignment should enforce with ApplyAndAutoCorrect."
  }

  assert {
    condition     = azurerm_policy_virtual_machine_configuration_assignment.this["iis_custom"].configuration[0].content_uri != null
    error_message = "The custom IIS assignment should carry a content_uri."
  }

  assert {
    condition     = azurerm_policy_virtual_machine_configuration_assignment.this["iis_custom"].configuration[0].version == "1.0.0"
    error_message = "A custom package assignment without an explicit version should default to 1.0.0 (the service rejects custom assignments with a null version)."
  }

  assert {
    condition     = azurerm_resource_group_policy_assignment.this["linux_cis"].policy_definition_id == "/providers/Microsoft.Authorization/policyDefinitions/a3be3bae-0be0-4903-a924-edb7375c1d2e"
    error_message = "The linux_cis builtin key should resolve to the verified CIS Linux definition id."
  }

  assert {
    condition     = azurerm_resource_group_policy_assignment.this["linux_cis"].enforce == true
    error_message = "Default enforcement_mode should map to enforce = true."
  }

  assert {
    condition     = azurerm_resource_group_policy_assignment.this["linux_cis"].parameters == jsonencode({ BaselineSettings = { value = "" } })
    error_message = "The linux_cis builtin should default the required BaselineSettings parameter to the stock baseline (empty string), or the service rejects the assignment with MissingPolicyParameter."
  }
}

run "report_only_maps_to_enforce_false" {
  command = plan

  variables {
    policy_assignments = {
      linux_audit = {
        display_name     = "Linux baseline, report only"
        scope_type       = "subscription"
        scope_id         = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location         = "uksouth"
        builtin          = "linux_compute_baseline"
        enforcement_mode = "DoNotEnforce"
      }
    }
  }

  assert {
    condition     = azurerm_subscription_policy_assignment.this["linux_audit"].enforce == false
    error_message = "DoNotEnforce should map to enforce = false (report only)."
  }
}

run "rejects_lowercase_content_hash" {
  command = plan

  variables {
    machine_configuration_assignments = {
      bad_hash = {
        name               = "Broken"
        virtual_machine_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.Compute/virtualMachines/vm-win"
        location           = "uksouth"
        content_uri        = "https://ldopkgs.blob.core.windows.net/packages/x_1.0.0.zip"
        content_hash       = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
      }
    }
  }

  expect_failures = [var.machine_configuration_assignments]
}

# An assignment that sets no identity gets a system-assigned one, as it did with identity_type.
run "identity_defaults_to_system_assigned" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
      }
    }
  }

  assert {
    condition = (
      azurerm_subscription_policy_assignment.this["lnx"].identity[0].type == "SystemAssigned" &&
      azurerm_subscription_policy_assignment.this["lnx"].identity[0].identity_ids == null
    )
    error_message = "An assignment with no identity set should get a system-assigned identity and no identity ids."
  }
}

# identity = { type = "None" } leaves the block out: azurerm removes an identity the assignment has.
run "identity_none_gives_no_identity" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity     = { type = "None" }
      }
    }
  }

  assert {
    condition     = length(azurerm_subscription_policy_assignment.this["lnx"].identity) == 0
    error_message = "identity = { type = \"None\" } should leave the identity block out, so azurerm removes the identity."
  }
}

# A user-assigned identity passes through with its ids.
run "identity_user_assigned_passes_through" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-mc"]
        }
      }
    }
  }

  assert {
    condition = (
      azurerm_subscription_policy_assignment.this["lnx"].identity[0].type == "UserAssigned" &&
      azurerm_subscription_policy_assignment.this["lnx"].identity[0].identity_ids == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-mc"])
    )
    error_message = "A user-assigned identity should pass through with its ids."
  }
}

# Validation: a policy assignment takes one identity type; azurerm refuses both at once.
run "rejects_system_and_user_assigned" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity = {
          type         = "SystemAssigned, UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-mc"]
        }
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Validation: UserAssigned needs identity_ids.
run "rejects_user_assigned_without_ids" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity     = { type = "UserAssigned" }
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Validation: identity_ids is refused on a SystemAssigned identity.
run "rejects_identity_ids_on_system_assigned" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-mc"]
        }
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Validation: an unknown identity type is refused.
run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity     = { type = "Managed" }
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Validation: the 5.0.x identity_type key fails with a message naming identity, rather than being dropped.
run "rejects_the_old_identity_type" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name  = "Linux compute baseline"
        scope_type    = "subscription"
        scope_id      = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location      = "uksouth"
        builtin       = "linux_compute_baseline"
        identity_type = "SystemAssigned"
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Validation: the 5.0.x identity_ids key fails the same way.
run "rejects_the_old_identity_ids" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name = "Linux compute baseline"
        scope_type   = "subscription"
        scope_id     = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location     = "uksouth"
        builtin      = "linux_compute_baseline"
        identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-mc/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-mc"]
      }
    }
  }

  expect_failures = [var.policy_assignments]
}

# Remediation grants are unchanged: one per role on the assignment, granted to its identity.
run "remediation_grants_use_the_assignment_identity" {
  command = plan

  variables {
    policy_assignments = {
      lnx = {
        display_name                    = "Linux compute baseline"
        scope_type                      = "subscription"
        scope_id                        = "/subscriptions/00000000-0000-0000-0000-000000000000"
        location                        = "uksouth"
        builtin                         = "linux_compute_baseline"
        remediation_role_definition_ids = ["/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c"]
      }
    }
  }

  assert {
    condition     = length(azurerm_role_assignment.remediation) == 1
    error_message = "remediation_role_definition_ids should still give one role grant per role on the assignment's identity."
  }
}
