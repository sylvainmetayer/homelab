data "sops_file" "secrets" {
  source_file = "${path.root}/../../secrets/secrets.sops.yaml"
}

locals {
  # Même jeton que tofu/ref : Cloudflare Pages Edit + Web Analytics Edit. Voir README.md.
  cloudflare_api_token  = data.sops_file.secrets.data["CLOUDFLARE_API_TOKEN"]
  cloudflare_account_id = data.sops_file.secrets.data["CLOUDFLARE_ACCOUNT_ID"]

  # URL du deploy hook Pages, créée à la main dans le dashboard (aucune API
  # dans le provider). Absente = pas de secret GitHub Actions (github.tf).
  pages_deploy_hook = try(data.sops_file.secrets.data["SITE_PAGES_DEPLOY_HOOK"], null)

  # Jeton API de webmention.io (https://webmention.io/settings), lu au build de
  # production pour afficher les réactions sous les articles. Absent = pas de
  # variable d'environnement, le site n'affiche simplement rien (cloudflare.tf).
  webmention_io_token = try(data.sops_file.secrets.data["SITE_WEBMENTION_IO_TOKEN"], null)

  # Jeton API Cloudflare en lecture seule (Account Analytics: Read), lu au build
  # de production pour la liste « les plus lus » de l'accueil
  # (src/_data/popularPaths.js). Absent = pas de variables CF_ANALYTICS_*, la
  # liste n'apparaît pas (cloudflare.tf).
  cf_analytics_token = try(data.sops_file.secrets.data["SITE_CF_ANALYTICS_TOKEN"], null)

  # Jeton d'analyse SonarCloud (My Account → Security). Absent = pas de secret
  # GitHub Actions, le workflow sonarcloud du dépôt site saute l'analyse (github.tf).
  sonar_token = try(data.sops_file.secrets.data["SITE_SONAR_TOKEN"], null)

  # Syndication des articles vers Mastodon et Bluesky (workflow syndicate.yml
  # du dépôt site) : jeton d'application Mastodon (read:accounts,
  # read:statuses, write:statuses) et mot de passe d'application Bluesky.
  # Absent = pas de secret GitHub Actions (github.tf).
  mastodon_token       = try(data.sops_file.secrets.data["SITE_MASTODON_TOKEN"], null)
  bluesky_app_password = try(data.sops_file.secrets.data["SITE_BLUESKY_APP_PASSWORD"], null)

  # Clé d'API setlist.fm (https://www.setlist.fm/settings/api), lue au build de
  # production par la page /concerts/ du site. Le nom d'utilisateur est public
  # (profil setlist.fm), il vit en clair dans cloudflare.tf. Absente = pas de
  # variables SETLISTFM_*, la page n'affiche rien (cloudflare.tf).
  setlistfm_api_key = try(data.sops_file.secrets.data["SITE_SETLISTFM_API_KEY"], null)

  # Export OPML des abonnements FreshRSS (page « following » du site,
  # src/_data/freshrss.js) : l'URL porte le jeton de requête utilisateur de
  # FreshRSS (t=), les en-têtes Pangolin viennent de tofu/pangolin_config
  # (rss_site_build_access_token). L'un des deux absent = pas de variables
  # FRESHRSS_*, le build ne publie pas following.opml (cloudflare.tf).
  freshrss_opml_url     = try(data.sops_file.secrets.data["SITE_FRESHRSS_OPML_URL"], null)
  freshrss_access_token = try(data.terraform_remote_state.pangolin_config.outputs.rss_site_build_access_token, null)

  # Page /voyages/ du site, lue au build chez TREK (GET /api/v1/stats) : la clé
  # d'API de TREK (SOPS), créée avec la seule portée « stats », et les en-têtes
  # Pangolin de tofu/pangolin_config. L'une des deux absente = pas de
  # variables, la page n'est pas publiée (cloudflare.tf).
  trek_api_key      = try(data.sops_file.secrets.data["SITE_TREK_API_KEY"], null)
  trek_access_token = try(data.terraform_remote_state.pangolin_config.outputs.trek_site_build_access_token, null)

  # Page /liens/ du site, lue au build chez Karakeep
  # (GET /api/v1/lists/<id>/bookmarks) : la clé d'API de Karakeep (SOPS), qui
  # vaut le compte entier (Karakeep n'a pas de clé à portée réduite), et la
  # sortie de tofu/pangolin_config : identifiant de la liste et en-têtes
  # Pangolin, nulle tant que la liste n'existe pas. L'une des deux absente =
  # pas de variables, la page n'affiche que les liens du CMS (cloudflare.tf).
  karakeep_api_key    = try(data.sops_file.secrets.data["SITE_KARAKEEP_API_KEY"], null)
  karakeep_site_build = try(data.terraform_remote_state.pangolin_config.outputs.karakeep_site_build, null)

  # Page /today/ du site, lue au build chez Dawarich (GET /api/v1/stats) : la
  # clé d'API de Dawarich (SOPS), qui vaut le compte entier (Dawarich 1.24.0
  # n'a pas de clé à portée réduite), et les en-têtes Pangolin de
  # tofu/pangolin_config. L'une des deux absente = pas de variables DAWARICH_*.
  dawarich_api_key      = try(data.sops_file.secrets.data["SITE_DAWARICH_API_KEY"], null)
  dawarich_access_token = try(data.terraform_remote_state.pangolin_config.outputs.dawarich_site_build_access_token, null)

  # Page /today/ : PAT GitHub fine-grained, dépôts publics en lecture seule,
  # pour le graphique des commits par mois et les étoiles des projets.
  github_token = try(data.sops_file.secrets.data["SITE_GITHUB_TOKEN"], null)
}
