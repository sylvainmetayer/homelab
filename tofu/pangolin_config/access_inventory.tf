# ---------------------------------------------------------------------------
# Access token and role inventory audit.
#
# The same question as terraform_data.rule_inventory (rules.tf), on the two
# other things the Pangolin UI makes in a click and `tofu plan` never sees:
#
#   - an access token lets whoever holds it past the SSO wall of its resource,
#     for good (none here expires). A token made by hand is a standing way in
#     that no file of this repository mentions;
#   - a role is what a user or an IdP mapping is granted; one made by hand can
#     be bound to resources from the UI just as silently.
#
# Every token and every role Pangolin holds must be one this configuration
# created, compared on ids, or one of the exceptions below, each with its
# reason. Both lists are org-wide: one request each.
#
# The same resource also holds the audit of bindings and hand-set
# authentication (roles, users and OLM clients bound to resources, passwords,
# PINs and header auths, private resources): binding_inventory.tf reads, the
# preconditions at the end of this block judge.
# ---------------------------------------------------------------------------

# GET /v1/org/{org}/access-tokens takes `limit`/`offset`, not `pageSize`, and
# its `pagination.total` is not the length of the list (23 for 30 tokens on
# 2026-10-28), so a truncated list is the one that fills the page instead.
data "http" "pangolin_access_tokens" {
  url = "${local.pangolin_url}/v1/org/${local.pangolin_org_id}/access-tokens?limit=${local.access_token_page_limit}"

  request_headers = {
    Authorization = "Bearer ${local.pangolin_api_key}"
    Accept        = "application/json"
  }
}

# This one takes `pageSize` (and rejects `limit`), and defaults to 20.
data "http" "pangolin_roles" {
  url = "${local.pangolin_url}/v1/org/${local.pangolin_org_id}/roles?pageSize=1000"

  request_headers = {
    Authorization = "Bearer ${local.pangolin_api_key}"
    Accept        = "application/json"
  }
}

locals {
  access_token_page_limit = 1000

  # The lists are read at plan time, before anything is destroyed or replaced:
  # a token, role or target this configuration just stopped declaring (an app
  # removed, a slug or a sub_target dropped) is still live, so every full plan
  # stops until it is gone, and an apply that replaces one fails on the old id
  # after the replacement went through. Shared by the inventory preconditions
  # here and in rules.tf (target_inventory).
  inventory_destroy_hint = join(" ", [
    "If it is one this change stops declaring, destroy it first with a targeted",
    "apply (e.g. tofu apply -target='pangolin_role.apps[\"<slug>\"]'), which",
    "leaves this audit out of the graph; if the apply that just failed replaced",
    "it, the next plan is clean.",
  ])

  # Live, made by hand, kept on purpose or pending a decision. Keyed by id
  # (`accessTokenId` / `roleId`), never by title or name: two tokens can share
  # a title, and a renamed role keeps its id. An entry leaves this list the day
  # its token or role is deleted in Pangolin (check.inventory_exceptions_stale
  # says so) or declared here.
  # None today: Flip Planning "MCP" and Immich "todo wip" were deleted on
  # 2026-10-28 (#525), OpenPost "WIP - openpost Android" on 2026-11-22.
  unmanaged_access_tokens = {}

  unmanaged_roles = {
    # Made by Pangolin with the org; neither can be deleted.
    "1" = "Admin: built in"
    "2" = "Member: built in"
  }

  # Every token and role resource of this configuration. HCL cannot enumerate
  # them, so a new pangolin_resource_access_token or pangolin_role has to be
  # added here or the audit reports it as undeclared - loudly, on purpose.
  declared_access_token_ids = toset(concat(
    [for token in pangolin_resource_access_token.healthcheck : tostring(token.id)],
    [for token in pangolin_resource_access_token.beszel_agents : tostring(token.id)],
    [for token in pangolin_resource_access_token.karakeep_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.immich_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.homebox_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.openpost_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.openwebui_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.grocy_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.papra_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.trek_mcp_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.monica_crm_mcp_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.healthlog_mcp_clients : tostring(token.id)],
    [for token in pangolin_resource_access_token.log_agents : tostring(token.id)],
    [tostring(pangolin_resource_access_token.rss_site_build.id)],
    [tostring(pangolin_resource_access_token.trek_site_build.id)],
    [tostring(pangolin_resource_access_token.gazette_trek.id)],
    [tostring(pangolin_resource_access_token.dawarich_site_build.id)],
    [for token in pangolin_resource_access_token.karakeep_site_build : tostring(token.id)],
  ))

  declared_role_ids = toset(concat(
    [for role in pangolin_role.apps : tostring(role.id)],
    [tostring(pangolin_role.jellyfin.id)],
    [tostring(pangolin_role.mediamanager.id)],
    [tostring(pangolin_role.mediamanager_admin.id)],
    [tostring(pangolin_role.support.id)],
  ))

  # null when the response does not decode: reported below, never read as an
  # empty list (same reasoning as failed_target_lookups in rules.tf).
  live_access_tokens_raw = try(jsondecode(data.http.pangolin_access_tokens.response_body).data.accessTokens, null)
  live_roles_raw         = try(jsondecode(data.http.pangolin_roles.response_body).data.roles, null)

  live_access_tokens = [
    for token in coalesce(local.live_access_tokens_raw, []) : {
      id = tostring(token.accessTokenId)
      # coalesce() fails when every argument is null or "": an untitled token
      # must still be reported, not crash the plan.
      label = "${token.accessTokenId} (\"${try(coalesce(token.title), "")}\" on ${try(coalesce(token.resourceName), "an unnamed resource")})"
    }
  ]

  live_roles = [
    for role in coalesce(local.live_roles_raw, []) : {
      id    = tostring(role.roleId)
      label = "${role.roleId} (${role.name})"
    }
  ]

  inventory_lookup_failures = concat(
    local.live_access_tokens_raw == null ? ["access tokens (HTTP ${data.http.pangolin_access_tokens.status_code})"] : [],
    local.live_roles_raw == null ? ["roles (HTTP ${data.http.pangolin_roles.status_code})"] : [],
    local.live_site_resources_raw == null ? ["private resources (HTTP ${data.http.pangolin_site_resources.status_code})"] : [],
    local.binding_lookup_failures,
  )

  live_access_token_ids = toset([for token in local.live_access_tokens : token.id])
  live_role_ids         = toset([for role in local.live_roles : role.id])

  # A role list without `pagination.total` counts as truncated, not complete.
  # The token page is full at the limit Pangolin says it applied, should it cap
  # the one asked for.
  inventory_truncated_lists = concat(
    length(local.live_access_tokens) >= min(
      local.access_token_page_limit,
      try(tonumber(jsondecode(data.http.pangolin_access_tokens.response_body).data.pagination.limit), local.access_token_page_limit),
    ) ? ["access tokens"] : [],
    local.live_roles_raw != null && try(
      length(local.live_roles) != jsondecode(data.http.pangolin_roles.response_body).data.pagination.total,
      true
    ) ? ["roles"] : [],
    local.site_resources_truncated ? ["private resources"] : [],
  )

  undeclared_access_tokens = [
    for token in local.live_access_tokens : token.label
    if !contains(local.declared_access_token_ids, token.id) && !contains(keys(local.unmanaged_access_tokens), token.id)
  ]

  undeclared_roles = [
    for role in local.live_roles : role.label
    if !contains(local.declared_role_ids, role.id) && !contains(keys(local.unmanaged_roles), role.id)
  ]

  # local.role_pins declares allow_ssh = false, but the plan cannot see a role
  # switched to SSH in the UI: GET /role/{id} does not return allowSsh, so the
  # provider keeps the value of the state. Only this list says it. A missing
  # field counts as open, so that a Pangolin upgrade dropping it stops the plan
  # instead of blinding the audit.
  ssh_enabled_roles = [
    for role in coalesce(local.live_roles_raw, []) : "${role.roleId} (${role.name})"
    if contains(local.declared_role_ids, tostring(role.roleId)) && try(role.allowSsh != false, true)
  ]

  # Exceptions that match nothing live any more: the token or role is gone.
  # Only on complete lists: a page missing would make every exception on it
  # look stale, on top of the precondition that already stops the plan.
  stale_inventory_exceptions = length(local.inventory_lookup_failures) + length(local.inventory_truncated_lists) > 0 ? [] : concat(
    [for id in keys(local.unmanaged_access_tokens) : "access token ${id}" if !contains(local.live_access_token_ids, id)],
    [for id in keys(local.unmanaged_roles) : "role ${id}" if !contains(local.live_role_ids, id)],
  )
}

resource "terraform_data" "access_inventory" {
  # Not the binding counts: each binding applied would change it and leave a
  # non-empty follow-up plan. The preconditions run on every plan anyway.
  input = length(local.live_access_tokens) + length(local.live_roles)

  lifecycle {
    precondition {
      condition = length(local.inventory_lookup_failures) == 0
      error_message = join(" ", [
        "Could not read the Pangolin",
        "${join(", ", local.inventory_lookup_failures)}.",
        "The audit below cannot run, so the plan is stopped rather than passing on no data.",
      ])
    }

    precondition {
      condition = length(local.inventory_truncated_lists) == 0
      error_message = join(" ", [
        "Pangolin returned a truncated list of",
        "${join(", ", local.inventory_truncated_lists)}.",
        "The audit below would not see the missing entries, so it is meaningless.",
      ])
    }

    precondition {
      condition = length(local.undeclared_access_tokens) == 0
      error_message = join(" ", [
        "Access tokens live in Pangolin that this configuration did not create:",
        "${join(", ", local.undeclared_access_tokens)}.",
        "Either declare them (a pangolin_resource_access_token, plus its line in",
        "local.declared_access_token_ids), delete them in Pangolin, or list them",
        "in local.unmanaged_access_tokens (access_inventory.tf) with the reason.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.undeclared_roles) == 0
      error_message = join(" ", [
        "Roles live in Pangolin that this configuration did not create:",
        "${join(", ", local.undeclared_roles)}.",
        "Either declare them (a pangolin_role, plus its line in",
        "local.declared_role_ids), delete them in Pangolin, or list them in",
        "local.unmanaged_roles (access_inventory.tf) with the reason.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.ssh_enabled_roles) == 0
      error_message = join(" ", [
        "Roles of this configuration open SSH sessions in Pangolin:",
        "${join(", ", local.ssh_enabled_roles)}.",
        "Only Admin should: turn it off in the UI. The plan cannot show or fix it",
        "(local.role_pins, roles.tf), and the next update of that role would revoke",
        "it silently.",
      ])
    }

    # Bindings and hand-set authentication (binding_inventory.tf). The message
    # is the same each time: declare it, or remove it in the Pangolin UI; a
    # binding or resource this change stops declaring goes by a targeted apply.
    precondition {
      condition = length(local.undeclared_resource_roles) == 0
      error_message = join(" ", [
        "Roles bound to public resources in Pangolin that this configuration did not bind:",
        "${join(", ", local.undeclared_resource_roles)}.",
        "Either declare the binding (a pangolin_resource_role) or remove it in the Pangolin UI",
        "(resource, Authentication tab). Admin is never listed.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.live_user_bindings) == 0
      error_message = join(" ", [
        "Users bound directly to resources in Pangolin, which this configuration never declares:",
        "${join(", ", local.live_user_bindings)}.",
        "Remove the binding in the Pangolin UI (or bind a role the user holds instead);",
        "for a binding kept on purpose, declare it with a pangolin_resource_user or",
        "pangolin_site_resource_user and make this precondition read the declared pairs.",
      ])
    }

    precondition {
      condition = length(local.undeclared_resource_auth) == 0
      error_message = join(" ", [
        "Authentication set on public resources in Pangolin that this configuration did not declare:",
        "${join(", ", local.undeclared_resource_auth)}.",
        "Either declare it (a pangolin_resource_pincode, pangolin_resource_header_auth or",
        "pangolin_resource_password, plus its line in local.declared_*_resource_ids,",
        "binding_inventory.tf) or remove it in the Pangolin UI.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.resources_without_auth_ids) == 0
      error_message = join(" ", [
        "The Pangolin resource list no longer carries passwordId, pincodeId and headerAuthId for:",
        "${join(", ", local.resources_without_auth_ids)}.",
        "The authentication audit would read « none » everywhere: an API change, to look at.",
      ])
    }

    precondition {
      condition = length(local.undeclared_site_resources) == 0
      error_message = join(" ", [
        "Private resources live in Pangolin that this configuration did not create:",
        "${join(", ", local.undeclared_site_resources)}.",
        "Either declare them (a pangolin_site_resource, plus its line in",
        "local.declared_site_resource_ids, binding_inventory.tf, and `tofu import`, see the",
        "README) or delete them in the Pangolin UI.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.undeclared_site_resource_roles) == 0
      error_message = join(" ", [
        "Roles bound to private resources in Pangolin that this configuration did not bind:",
        "${join(", ", local.undeclared_site_resource_roles)}.",
        "Either declare the binding (a pangolin_site_resource_role, plus its line in",
        "local.declared_site_resource_role_pairs, binding_inventory.tf) or remove it in the Pangolin UI.",
        local.inventory_destroy_hint,
      ])
    }

    precondition {
      condition = length(local.undeclared_site_resource_clients) == 0
      error_message = join(" ", [
        "OLM clients bound to private resources in Pangolin that this configuration did not bind:",
        "${join(", ", local.undeclared_site_resource_clients)}.",
        "Either declare the binding (a pangolin_site_resource_client, plus its line in",
        "local.declared_site_resource_client_pairs, binding_inventory.tf) or remove it in the Pangolin UI.",
        local.inventory_destroy_hint,
      ])
    }
  }
}

# Only a reminder, like travel_countries_stale: a stale exception opens
# nothing, it is dead weight that says something still exists.
check "inventory_exceptions_stale" {
  assert {
    condition     = length(local.stale_inventory_exceptions) == 0
    error_message = "Exceptions of access_inventory.tf that match nothing live in Pangolin, to remove: ${join(", ", local.stale_inventory_exceptions)}."
  }
}
