variable "github_owner" {
  description = "Compte GitHub propriétaire du dépôt"
  type        = string
  default     = "sylvainmetayer"
}

# Le dépôt est géré par tofu/github : ce module ne fait que le lire par son nom.
variable "repository" {
  description = "Nom du dépôt GitHub qui porte docs/ et le site"
  type        = string
  default     = "homelab"
}

# Le name de docs-site/wrangler.toml.
variable "project_name" {
  description = "Nom du projet Cloudflare Pages"
  type        = string
  default     = "homelab-docs"
}

# Dossier du site dans le dépôt : racine du projet Pages (là où Pages lit
# wrangler.toml).
variable "site_dir" {
  description = "Dossier du site Eleventy dans le dépôt"
  type        = string
  default     = "docs-site"
}

# Dossier des pages, lu par le site (../docs depuis site_dir).
variable "content_dir" {
  description = "Dossier du contenu Markdown dans le dépôt"
  type        = string
  default     = "docs"
}

variable "domain_zone" {
  description = "Zone DNS (OVH) du domaine personnalisé"
  type        = string
  default     = "sylvain.cloud"
}

variable "subdomain" {
  description = "Sous-domaine du site dans la zone"
  type        = string
  default     = "docs"
}

# ID de l'installation de l'app GitHub « Cloudflare Workers and Pages » sur le
# compte : https://github.com/settings/installations/<id>. null = installation
# en mode « All repositories » (rien à ajouter). Même valeur que pour tofu/ref.
variable "cloudflare_github_installation_id" {
  description = "ID d'installation de l'app GitHub Cloudflare (mode « Only select repositories »)"
  type        = number
  default     = null
}

# Passphrase du chiffrement du state (encryption.tf), fournie par
# TF_VAR_state_encryption_passphrase : clé de secrets/secrets.sops.yaml, que
# mise charge dans l'environnement. Les tests en donnent une factice.
variable "state_encryption_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement du state de ce module"
  type        = string
  sensitive   = true
}
