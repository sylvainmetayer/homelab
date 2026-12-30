# Popote : les repas, les courses et les recettes de la maison (Go). Sa CI publie
# ghcr.io/sylvainmetayer/popote:main, image privée, que le rôle popote déploie sur
# la VM docker.
#
# Dépôt créé à la main le 30/12/2026, puis importé (README.md). Privé sur un
# compte GitHub Free : ni ruleset ni protection de branche (l'API répond 403).
resource "github_repository" "popote" {
  name        = var.popote_repository
  description = "Les repas et les courses de la maison, au téléphone"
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

resource "github_repository_vulnerability_alerts" "popote" {
  repository = github_repository.popote.name
  enabled    = true
}

# Le workflow déclare ses propres `permissions:` (packages: write sur le seul
# job de l'image).
resource "github_workflow_repository_permissions" "popote" {
  repository                       = github_repository.popote.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}
