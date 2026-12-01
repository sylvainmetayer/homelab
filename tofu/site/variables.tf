variable "github_owner" {
  description = "Compte GitHub propriétaire du dépôt"
  type        = string
  default     = "sylvainmetayer"
}

variable "repository" {
  description = "Nom du dépôt GitHub du site"
  type        = string
  default     = "site"
}

# Le nom du projet donne le sous-domaine <nom>.pages.dev : « site » serait
# trop générique (et sans doute déjà pris).
variable "project_name" {
  description = "Nom du projet Cloudflare Pages"
  type        = string
  default     = "sylvain-dev"
}

variable "domain_zone" {
  description = "Zone DNS (OVH) du domaine"
  type        = string
  default     = "sylvain.dev"
}

# Pages n'accepte un domaine apex que si la zone est chez Cloudflare : le site
# est servi sur www, l'apex est redirigé par Pangolin (voir README.md).
variable "subdomain" {
  description = "Sous-domaine servi par Cloudflare Pages"
  type        = string
  default     = "www"
}

# ID de l'installation de l'app GitHub « Cloudflare Workers and Pages » sur le
# compte : https://github.com/settings/installations/<id>. null = installation
# en mode « All repositories » (rien à ajouter).
variable "cloudflare_github_installation_id" {
  description = "ID d'installation de l'app GitHub Cloudflare (mode « Only select repositories »)"
  type        = number
  default     = null
}

# Checks qui doivent être verts pour fusionner sur main (ruleset, github.tf) :
# jobs du workflow CI, analyses CodeQL et SonarCloud, et `verify`
# (verify-lockfile.yml : le verrou des actions correspond aux workflows). Un
# nom doit être celui que GitHub affiche sur une PR, et son workflow doit
# tourner sur toute PR sans filtre de chemins : sinon plus rien ne fusionne.
variable "required_checks" {
  description = "Contextes de checks requis par le ruleset de main"
  type        = list(string)
  default = [
    "build",
    "html",
    "accessibility",
    "analyze (javascript-typescript)",
    "analyze (actions)",
    "SonarCloud Code Analysis",
    "verify",
  ]
}

# Handle Bluesky @sylvain.dev : l'apex redirige vers www, la vérification par
# /.well-known/atproto-did ne suivrait pas la redirection. Un TXT _atproto le
# remplace (dns.tf). null = pas d'enregistrement. Le DID est public : le mettre
# en valeur par défaut, un -var oublié à l'apply suivant supprimerait le TXT.
variable "bluesky_did" {
  description = "DID du compte Bluesky (did:plc:…) à rattacher au domaine, ou null"
  type        = string
  default     = "did:plc:pbspgulrbrcxalhy6ienvxlo"

  validation {
    condition     = var.bluesky_did == null || can(regex("^did:(plc|web):[a-zA-Z0-9._:%-]+$", var.bluesky_did))
    error_message = "bluesky_did doit être un DID (did:plc:… ou did:web:…)."
  }
}

# Passphrase du chiffrement du state (encryption.tf), fournie par
# TF_VAR_state_encryption_passphrase : clé de secrets/secrets.sops.yaml, que
# mise charge dans l'environnement. Les tests en donnent une factice.
variable "state_encryption_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement du state de ce module"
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

# Page /pays/ du site : les pays visités, relus par Sylvain avant publication.
# Dawarich les calcule à partir des points GPS et compte aussi un pays
# seulement traversé (train, autoroute, escale) : d'où une liste tenue ici à la
# main, dans une PR, plutôt qu'un appel à Dawarich au build. Aucune clé
# Dawarich ne quitte donc le homelab. Mise à jour : README, « Pays visités ».
variable "visited_countries" {
  description = "Pays visités, noms en anglais tels que Dawarich les renvoie (champ name de GET /api/v1/countries/visited) ; vide = pas de page /pays/."
  type        = list(string)
  default     = []
  validation {
    condition     = length(var.visited_countries) == length(distinct([for name in var.visited_countries : lower(name)])) && alltrue([for name in var.visited_countries : trimspace(name) == name && name != ""])
    error_message = "Chaque pays une seule fois (casse ignorée), sans nom vide ni espace autour."
  }
}
