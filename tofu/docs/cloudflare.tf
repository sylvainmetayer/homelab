locals {
  hostname = "${var.subdomain}.${var.domain_zone}"
}

# docs.sylvain.cloud : le dossier docs/ du dépôt, rendu par le site Eleventy
# de docs-site/, public (lisible sans compte, noindex : docs-site/public/_headers).
#
# Prérequis : l'application GitHub « Cloudflare Workers and Pages » installée
# sur le compte et ayant accès au dépôt (github_app_installation_repository
# dans github.tf, ou mode « All repositories »), sinon la création échoue.
#
# docs-site/wrangler.toml fait foi pour le dossier publié
# (pages_build_output_dir = "_site"), la date de compatibilité et la version
# de Node ([vars] NODE_VERSION : avec un wrangler.toml, le build ignore les
# variables du dashboard, tofu/1y).
resource "cloudflare_pages_project" "docs" {
  account_id        = local.cloudflare_account_id
  name              = var.project_name
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner                          = var.github_owner
      repo_name                      = var.repository
      production_branch              = "main"
      production_deployments_enabled = true
      preview_deployment_setting     = "all"
      pr_comments_enabled            = true
      # Le dépôt est surtout l'infra : seul un commit qui touche les pages ou
      # le site déclenche un build, de production ou d'aperçu (motif `x/*` :
      # il traverse les sous-dossiers, `x/**` ne déclenche rien, tofu/planning).
      # Optionnel et calculé : non déclaré, une dérive ne se verrait pas au plan.
      path_includes = ["${var.content_dir}/*", "${var.site_dir}/*"]
    }
  }

  depends_on = [github_app_installation_repository.cloudflare]

  # Build Eleventy dans le dossier racine, sortie _site.
  build_config = {
    build_command   = "npm run build"
    destination_dir = "_site"
    root_dir        = var.site_dir
  }

  # wrangler.toml fait foi pour deployment_configs, et Cloudflare y renvoie
  # wrangler_config_hash (optionnel, non calculé côté provider) : sans ce
  # ignore_changes, chaque plan propose de l'effacer, diff permanent (tofu/ref).
  lifecycle {
    ignore_changes = [deployment_configs]
  }
}

# Cloudflare valide le domaine dès sa création : sans le CNAME,
# docs.sylvain.cloud résout encore par le joker vers Pangolin et le domaine
# reste en échec.
resource "cloudflare_pages_domain" "docs" {
  account_id   = local.cloudflare_account_id
  project_name = cloudflare_pages_project.docs.name
  name         = local.hostname

  depends_on = [ovh_domain_zone_record.docs]
}
