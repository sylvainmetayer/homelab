# Ardoise, the home-made shared-expenses server (Go, SQLite) that replaces
# Nextcloud Cospend and keeps the Android app MoneyBuster working. Its CI
# publishes ghcr.io/sylvainmetayer/ardoise:main on every push to main, which
# ansible/roles/ardoise deploys on the docker VM (Renovate bumps the digest).
#
# Public from the start (AGPL-3.0): its history holds code and sample data
# only, never an expense. Same protections as repository_promptoramix.tf; the
# settings the provider cannot reach (GHCR package visibility, Renovate) are
# manual steps in README.md.
resource "github_repository" "ardoise" {
  name        = var.ardoise_repository
  description = "Partage de dépenses auto-hébergé, compatible avec l'appli Android MoneyBuster (remplace Cospend)"
  visibility  = "public"

  # The presentation site (tofu/ardoise), shown next to the description.
  homepage_url = "https://ardoise.sylvain.dev/"

  topics = [
    "go",
    "expenses",
    "expense-sharing",
    "bill-splitting",
    "self-hosted",
    "sqlite",
    "nextcloud",
    "cospend",
    "moneybuster",
  ]

  # No initial commit: the existing local history is pushed as is, and an
  # auto-generated README here would make that push a force-push over a
  # foreign root.
  auto_init = false

  has_issues      = true
  has_wiki        = false
  has_projects    = false
  has_discussions = false

  allow_merge_commit          = false
  allow_squash_merge          = true
  allow_rebase_merge          = true
  allow_auto_merge            = true
  allow_update_branch         = true
  delete_branch_on_merge      = true
  squash_merge_commit_title   = "PR_TITLE"
  squash_merge_commit_message = "COMMIT_MESSAGES"

  # Free on public repositories.
  security_and_analysis {
    secret_scanning {
      status = "enabled"
    }

    secret_scanning_push_protection {
      status = "enabled"
    }
  }

  # Archiving is the destructive path we accept, not a deletion.
  archive_on_destroy = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "github_repository_vulnerability_alerts" "ardoise" {
  repository = github_repository.ardoise.name
  enabled    = true
}

# Alerts yes, automatic pull requests no: Renovate owns dependency bumps
# (renovate.json of the repository).
resource "github_repository_dependabot_security_updates" "ardoise" {
  repository = github_repository.ardoise.name
  enabled    = false

  # GitHub refuses (422) automated security fixes while the alerts do not exist yet.
  depends_on = [github_repository_vulnerability_alerts.ardoise]
}

# The CI workflow declares its own `permissions:` (packages: write on the
# image job only): a read-only default token costs nothing.
resource "github_workflow_repository_permissions" "ardoise" {
  repository                       = github_repository.ardoise.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

# Same rules as planning-equipes' main: pull requests with zero required
# approvals (a solo maintainer), no deletion nor force-push. enforce_admins
# stays false, so the first push of the existing history goes straight to
# main.
resource "github_branch_protection" "ardoise_main" {
  repository_id = github_repository.ardoise.node_id
  pattern       = "main"

  enforce_admins = false

  required_pull_request_reviews {
    required_approving_review_count = 0
    dismiss_stale_reviews           = true
    require_last_push_approval      = false
  }

  # The homelab deploys the digest of :main: without a required check, a red
  # commit would reach production. `test` and `image` are the two jobs of the
  # repository's ci.yml.
  required_status_checks {
    strict   = false
    contexts = ["test", "image"]
  }

  require_conversation_resolution = true
  allows_deletions                = false
  allows_force_pushes             = false
}
