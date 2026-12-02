locals {
  hostname = "${var.subdomain}.${var.domain_zone}"
}

# Prérequis : l'app GitHub « Cloudflare Workers and Pages » a accès au dépôt
# (github_app_installation_repository dans github.tf, ou mode « All repositories »).
#
# Le site déduit ELEVENTY_ENV de CF_PAGES_BRANCH (eleventy.config.js). Variables
# d'environnement, en production uniquement : WEBMENTION_IO_TOKEN et
# CF_ANALYTICS_*, FRESHRSS_*, TREK_*, KARAKEEP_*, SETLISTFM_*, DAWARICH_* et
# GITHUB_TOKEN (locals.production_env_vars, plus bas).
resource "cloudflare_pages_project" "site" {
  account_id        = local.cloudflare_account_id
  name              = var.project_name
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner                          = var.github_owner
      repo_name                      = github_repository.site.name
      production_branch              = "main"
      production_deployments_enabled = true
      preview_deployment_setting     = "all"
      pr_comments_enabled            = true
    }
  }

  depends_on = [github_app_installation_repository.cloudflare]

  build_config = {
    build_command   = "npm run production"
    destination_dir = "dist"
    root_dir        = ""
    # Cache de build de Pages : il garde .cache/ (Eleventy) d'un build au
    # suivant, donc les réponses des API lues au build (setlist.fm, TREK,
    # Karakeep, Dawarich, GitHub, les plus lus), chacune pour la durée que le site lui donne.
    # Sans lui, chaque build rappelle chaque API : un 429 de setlist.fm a fait
    # disparaître /concerts/ le 2026-12-01. Ces réponses, celle de TREK
    # comprise (dernier et prochain voyage), restent alors chez Cloudflare
    # jusqu'à sept jours après le dernier build.
    build_caching = true
  }

  # Variables de production seulement (les previews n'ont aucun jeton). Sans
  # aucun jeton dans secrets/secrets.sops.yaml, deployment_configs reste non déclaré.
  deployment_configs = length(local.production_env_vars) == 0 ? null : {
    production = { env_vars = local.production_env_vars }
    preview    = {}
  }
}

locals {
  # Les valeurs de sops_file sont sensibles : seule la présence des clés décide
  # des variables déclarées.
  production_env_vars = merge(
    nonsensitive(local.webmention_io_token == null) ? {} : {
      WEBMENTION_IO_TOKEN = { type = "secret_text", value = local.webmention_io_token }
    },
    # Les plus lus de l'accueil : jeton lecture seule, compte et site Web Analytics
    nonsensitive(local.cf_analytics_token == null) ? {} : {
      CF_ANALYTICS_TOKEN    = { type = "secret_text", value = local.cf_analytics_token }
      CF_ACCOUNT_ID         = { type = "plain_text", value = local.cloudflare_account_id }
      CF_ANALYTICS_SITE_TAG = { type = "plain_text", value = cloudflare_web_analytics_site.site.site_tag }
    },
    nonsensitive(local.freshrss_opml_url == null || local.freshrss_access_token == null) ? {} : {
      FRESHRSS_OPML_URL        = { type = "secret_text", value = local.freshrss_opml_url }
      FRESHRSS_ACCESS_TOKEN_ID = { type = "secret_text", value = local.freshrss_access_token["P-Access-Token-Id"] }
      FRESHRSS_ACCESS_TOKEN    = { type = "secret_text", value = local.freshrss_access_token["P-Access-Token"] }
    },
    # Page /voyages/ : statistiques de voyage, lues chez TREK au build.
    nonsensitive(local.trek_api_key == null || local.trek_access_token == null) ? {} : {
      TREK_URL             = { type = "plain_text", value = "https://travels.sylvain.cloud" }
      TREK_API_KEY         = { type = "secret_text", value = local.trek_api_key }
      TREK_ACCESS_TOKEN_ID = { type = "secret_text", value = local.trek_access_token["P-Access-Token-Id"] }
      TREK_ACCESS_TOKEN    = { type = "secret_text", value = local.trek_access_token["P-Access-Token"] }
    },
    # Page /liens/ : liens partagés, lus dans une liste Karakeep au build.
    nonsensitive(local.karakeep_api_key == null || local.karakeep_site_build == null) ? {} : {
      KARAKEEP_URL             = { type = "plain_text", value = "https://keep.sylvain.cloud" }
      KARAKEEP_LIST_ID         = { type = "plain_text", value = nonsensitive(local.karakeep_site_build["list_id"]) }
      KARAKEEP_API_KEY         = { type = "secret_text", value = local.karakeep_api_key }
      KARAKEEP_ACCESS_TOKEN_ID = { type = "secret_text", value = local.karakeep_site_build["P-Access-Token-Id"] }
      KARAKEEP_ACCESS_TOKEN    = { type = "secret_text", value = local.karakeep_site_build["P-Access-Token"] }
    },
    # Page /concerts/ : concerts vus, lus chez setlist.fm au build.
    nonsensitive(local.setlistfm_api_key == null) ? {} : {
      SETLISTFM_USER    = { type = "plain_text", value = "setlist4884497" }
      SETLISTFM_API_KEY = { type = "secret_text", value = local.setlistfm_api_key }
    },
    # Page /today/ : km, villes et pays des périodes terminées, lus chez
    # Dawarich au build.
    nonsensitive(local.dawarich_api_key == null || local.dawarich_access_token == null) ? {} : {
      DAWARICH_URL             = { type = "plain_text", value = "https://tracks.sylvain.cloud" }
      DAWARICH_API_KEY         = { type = "secret_text", value = local.dawarich_api_key }
      DAWARICH_ACCESS_TOKEN_ID = { type = "secret_text", value = local.dawarich_access_token["P-Access-Token-Id"] }
      DAWARICH_ACCESS_TOKEN    = { type = "secret_text", value = local.dawarich_access_token["P-Access-Token"] }
    },
    # Page /today/ (commits par mois) et étoiles des projets : PAT GitHub en
    # lecture seule sur les dépôts publics.
    nonsensitive(local.github_token == null) ? {} : {
      GITHUB_TOKEN = { type = "secret_text", value = local.github_token }
    },
    # Page /pays/ : pays visités, liste publique tenue dans variables.tf.
    length(var.visited_countries) == 0 ? {} : {
      VISITED_COUNTRIES = { type = "plain_text", value = jsonencode(var.visited_countries) }
    },
  )
}

resource "cloudflare_pages_domain" "site" {
  account_id   = local.cloudflare_account_id
  project_name = cloudflare_pages_project.site.name
  name         = local.hostname
}

# Pages vues. sylvain.dev n'est pas une zone Cloudflare : pas d'injection
# automatique, le site insère le beacon avec le jeton exporté en sortie
# (src/_data/site.json → cfBeaconToken). Le site existant (jeton b127465e…,
# créé à la main pour l'apex) est importé avant le premier apply, voir
# README.md : même jeton, historique conservé, l'hôte passe sur www.
resource "cloudflare_web_analytics_site" "site" {
  account_id   = local.cloudflare_account_id
  host         = local.hostname
  auto_install = false
}
