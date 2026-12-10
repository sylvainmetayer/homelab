variable "github_owner" {
  description = "GitHub account/org that owns the repository"
  type        = string
  default     = "sylvainmetayer"
}

variable "github_repository" {
  description = "Repository to configure Actions secrets on"
  type        = string
  default     = "homelab"
}

variable "planning_equipes_repository" {
  description = "Name of the public repository that succeeds flip-planning"
  type        = string
  default     = "planning-equipes"
}

# Stays private until the filter-repo pass (flip-planning#198) has rewritten
# the history pushed there: a public repository is cloned and forked within
# seconds, and turning it back private does not recall those copies. Flipping
# this to "public" also turns on secret scanning and push protection, which
# GitHub only offers for free on public repositories.
variable "planning_equipes_visibility" {
  description = "Visibility of the planning-equipes repository"
  type        = string
  default     = "public"

  validation {
    condition     = contains(["private", "public"], var.planning_equipes_visibility)
    error_message = "planning_equipes_visibility must be \"private\" or \"public\"."
  }
}

# Mirrors the live setting (08/12/2026). A required check that never reports
# leaves a pull request pending forever, so add only checks that run on every
# pull request, forks included: dco.yml does not exist yet (flip-planning#228),
# and the test jobs may carry a job-level `if:` that skips them on fork pull
# requests (a skipped job counts as passed). Values are job names, or job ids
# when the job has no name.
variable "planning_equipes_required_checks" {
  description = "Status checks required on planning-equipes' main branch"
  type        = list(string)
  default     = ["frontend", "test", "verify"]
}

variable "promptoramix_repository" {
  description = "Name of the repository of Promptoramix, the Linkx tournament AI"
  type        = string
  default     = "promptoramix"
}

variable "ardoise_repository" {
  description = "Name of the repository of Ardoise, the shared-expenses server"
  type        = string
  default     = "ardoise"
}

# Dépôt privé des secrets SOPS et de l'inventaire de rotation (ADR 0018),
# monté en sous-module à secrets/ dans ce dépôt (.gitmodules).
variable "homelab_secrets_repository" {
  description = "Name of the private repository holding the SOPS files and the rotation inventory"
  type        = string
  default     = "homelab-secrets"
}

# Ruleset « commits signés » de main (ruleset_homelab.tf). À false tant que les
# PR du dépôt fusionnent en rebase : GitHub ne signe pas les commits qu'il
# rebase. Passer à true une fois le squash en place (docs/runbooks/commits-signes.md).
variable "homelab_require_signed_commits" {
  description = "Exiger des commits signés sur la branche main du dépôt homelab"
  type        = bool
  default     = false
}

# Passphrase du chiffrement du state (encryption.tf), fournie par
# TF_VAR_state_encryption_passphrase : clé de secrets/secrets.sops.yaml, que
# mise charge dans l'environnement. Les tests en donnent une factice.
variable "state_encryption_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement des states tofu/pangolin, tofu/github et tofu/s3_state"
  type        = string
  sensitive   = true
}

# Passphrase DÉDIÉE du state de tofu/pangolin_config, que ce module lit par
# terraform_remote_state (encryption.tf) : TF_VAR_pangolin_config_state_passphrase,
# clé de secrets/secrets.sops.yaml que mise charge. Tests : valeur factice.
variable "pangolin_config_state_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement du state de tofu/pangolin_config (lu par terraform_remote_state)"
  type        = string
  sensitive   = true
}
