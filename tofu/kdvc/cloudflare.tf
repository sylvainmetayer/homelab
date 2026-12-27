locals {
  hostname = "${var.subdomain}.${var.domain_zone}"
}

# Site de présentation de kdvc : dossier site/ du dépôt public
# kdrive-version-cleaner, un site Eleventy.
#
# Prérequis : l'application GitHub « Cloudflare Workers and Pages » a accès au
# dépôt (installée en mode « All repositories »), sinon la création échoue.
#
# site/wrangler.toml fait foi pour le dossier publié, la date de compatibilité
# et la version de Node ([vars] NODE_VERSION) ; les en-têtes viennent de
# site/src/_headers.
resource "cloudflare_pages_project" "kdvc" {
  account_id        = local.cloudflare_account_id
  name              = var.subdomain
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner                          = "sylvainmetayer"
      repo_name                      = "kdrive-version-cleaner"
      production_branch              = "main"
      production_deployments_enabled = true
      preview_deployment_setting     = "all"
      pr_comments_enabled            = true
      # Le dépôt est surtout l'outil (Rust) : seuls le site et Cargo.toml, d'où
      # vient la version affichée, déclenchent un build. Motif `x/*` : il
      # traverse les sous-dossiers, `x/**` ne déclenche rien (tofu/planning).
      path_includes = ["site/*", "Cargo.toml"]
    }
  }

  # `npm test` construit le site puis vérifie liens et balises : un site cassé
  # n'est pas publié.
  build_config = {
    build_command   = "npm test"
    destination_dir = "_site"
    root_dir        = "site"
  }

  # wrangler.toml fait foi pour deployment_configs, et Cloudflare y renvoie
  # wrangler_config_hash (optionnel, non calculé côté provider) : sans ce
  # ignore_changes, chaque plan propose de l'effacer, diff permanent (tofu/ref).
  lifecycle {
    ignore_changes = [deployment_configs]
  }
}

# Cloudflare valide le domaine dès sa création : sans le CNAME, le nom résout
# encore par le joker vers Pangolin et le domaine reste en échec.
resource "cloudflare_pages_domain" "kdvc" {
  account_id   = local.cloudflare_account_id
  project_name = cloudflare_pages_project.kdvc.name
  name         = local.hostname

  depends_on = [ovh_domain_zone_record.kdvc]
}
