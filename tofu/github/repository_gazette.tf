# Gazette : choisir des photos d'Immich et les partager vers la gazette Famileo
# (Go). Sa CI publie ghcr.io/sylvainmetayer/gazette:main, image publique sans
# clé ni nom, que le rôle immich déploie sur le Pi.
#
# Dépôt créé à la main le 28/12/2026, puis importé (README.md). Privé sur un
# compte GitHub Free : ni ruleset ni protection de branche (l'API répond 403).
resource "github_repository" "gazette" {
  name        = var.gazette_repository
  description = "Choisir des photos dans Immich et les partager vers la gazette Famileo"
  visibility  = "private"

  has_issues      = true
  has_wiki        = false
  has_projects    = false
  has_discussions = false

  allow_merge_commit          = false
  allow_squash_merge          = false
  allow_rebase_merge          = true
  allow_auto_merge            = false
  allow_update_branch         = false
  delete_branch_on_merge      = true
  squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
  squash_merge_commit_message = "COMMIT_MESSAGES"

  archive_on_destroy = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "github_repository_vulnerability_alerts" "gazette" {
  repository = github_repository.gazette.name
  enabled    = true
}

# Le workflow déclare ses propres `permissions:` (packages: write sur le seul
# job de l'image).
resource "github_workflow_repository_permissions" "gazette" {
  repository                       = github_repository.gazette.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}
