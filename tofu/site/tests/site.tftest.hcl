# www.sylvain.dev : dépôt GitHub site (importé), projet Cloudflare Pages +
# domaine, Web Analytics, et le CNAME OVH qui court-circuite le joker
# *.sylvain.dev vers Pangolin (tofu/dns/pangolin.tf).

variables {
  state_encryption_passphrase      = "tofu-test-passphrase-not-a-secret"
  pangolin_config_state_passphrase = "tofu-test-passphrase-pangolin-config"
}

mock_provider "github" {}
mock_provider "cloudflare" {}
mock_provider "ovh" {}
mock_provider "sops" {}

# secrets/secrets.sops.yaml : jeton et compte Cloudflare, deploy hook du
# build quotidien (sans lui, le check daily_build_deploy_hook avertit). Ni
# jeton webmention.io ni jeton SonarCloud par défaut.
override_data {
  target = data.sops_file.secrets
  values = {
    data = {
      CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
      CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
      SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
    }
  }
}

# State de tofu/pangolin_config : sans le jeton de l'export OPML par défaut.
override_data {
  target = data.terraform_remote_state.pangolin_config
  values = { outputs = {} }
}

# Le sous-domaine pages.dev est attribué par Cloudflare (<nom>-xxx.pages.dev
# si le nom est pris) : une valeur réaliste pour que la cible du CNAME soit
# connue au plan.
override_resource {
  target = cloudflare_pages_project.site
  values = {
    subdomain = "sylvain-dev-9f1.pages.dev"
  }
}

override_resource {
  target = cloudflare_web_analytics_site.site
  values = {
    site_token = "fake-beacon-token"
    site_tag   = "fake-site-tag"
  }
}

run "depot_github" {
  command = plan

  assert {
    condition     = github_repository.site.name == "site" && github_repository.site.visibility == "public"
    error_message = "Le dépôt site doit être public."
  }

  assert {
    condition     = github_repository.site.homepage_url == "https://sylvain.dev"
    error_message = "La page d'accueil du dépôt doit être https://sylvain.dev."
  }

  # Comparés au dépôt réel : un topic retiré sur GitHub (hacktoberfest, après
  # octobre 2026) se voyait seulement dans un plan.
  assert {
    condition     = toset(github_repository.site.topics) == toset(["blog", "eleventy-website", "personal-website", "static-site"])
    error_message = "Les topics du dépôt site ont changé : aligner la config sur le dépôt GitHub."
  }

  assert {
    condition     = github_repository.site.archive_on_destroy == true
    error_message = "archive_on_destroy doit rester à true."
  }

  assert {
    condition = (
      github_repository.site.security_and_analysis[0].secret_scanning[0].status == "enabled" &&
      github_repository.site.security_and_analysis[0].secret_scanning_push_protection[0].status == "enabled"
    )
    error_message = "Scan de secrets et protection à la poussée doivent être activés sur le dépôt public site."
  }

  assert {
    condition     = github_repository_vulnerability_alerts.site.enabled == true
    error_message = "Les alertes Dependabot doivent rester activées sur site."
  }

  # Renovate gère les montées de version : des PR Dependabot feraient doublon.
  assert {
    condition     = github_repository_dependabot_security_updates.site.enabled == false
    error_message = "Les mises à jour de sécurité Dependabot doivent rester désactivées sur site : Renovate s'en charge."
  }
}

# PR obligatoire sans approbation (un seul mainteneur), checks verts, ni
# force-push ni suppression ; Sveltia CMS publie en fusionnant ses PR.
run "ruleset_de_main" {
  command = plan

  assert {
    condition = (
      github_repository_ruleset.site_main.repository == github_repository.site.name &&
      github_repository_ruleset.site_main.target == "branch" &&
      github_repository_ruleset.site_main.enforcement == "active"
    )
    error_message = "Le ruleset doit viser les branches du dépôt site et être actif."
  }

  assert {
    condition     = github_repository_ruleset.site_main.conditions[0].ref_name[0].include == tolist(["~DEFAULT_BRANCH"])
    error_message = "Le ruleset doit porter sur la branche par défaut."
  }

  assert {
    condition     = github_repository_ruleset.site_main.rules[0].deletion == true && github_repository_ruleset.site_main.rules[0].non_fast_forward == true
    error_message = "Ni suppression ni force-push de main."
  }

  assert {
    condition     = github_repository_ruleset.site_main.rules[0].pull_request[0].required_approving_review_count == 0
    error_message = "PR obligatoire mais sans approbation : le dépôt n'a qu'un mainteneur."
  }

  assert {
    condition = (
      length(github_repository_ruleset.site_main.rules[0].required_status_checks[0].required_check) == length(var.required_checks) &&
      contains([for c in github_repository_ruleset.site_main.rules[0].required_status_checks[0].required_check : c.context], "verify") &&
      github_repository_ruleset.site_main.rules[0].required_status_checks[0].strict_required_status_checks_policy == false
    )
    error_message = "Un check requis par contexte de var.required_checks, sans exiger une branche à jour (PR Renovate)."
  }

  # Pas de contournement : Scorecard le pénalise.
  assert {
    condition     = length(github_repository_ruleset.site_main.bypass_actors) == 0
    error_message = "Le ruleset de main ne doit avoir aucun bypass, propriétaire compris."
  }
}

run "projet_cloudflare_pages" {
  command = plan

  # « site » serait trop générique pour le sous-domaine pages.dev.
  assert {
    condition     = cloudflare_pages_project.site.name == "sylvain-dev" && cloudflare_pages_project.site.production_branch == "main"
    error_message = "Le projet Pages doit s'appeler sylvain-dev et déployer main en production."
  }

  assert {
    condition     = cloudflare_pages_project.site.account_id == "0123456789abcdef0123456789abcdef"
    error_message = "Le projet Pages doit être créé dans le compte CLOUDFLARE_ACCOUNT_ID de secrets/secrets.sops.yaml."
  }

  assert {
    condition = (
      cloudflare_pages_project.site.source.type == "github" &&
      cloudflare_pages_project.site.source.config.owner == "sylvainmetayer" &&
      cloudflare_pages_project.site.source.config.repo_name == github_repository.site.name &&
      cloudflare_pages_project.site.source.config.production_branch == "main"
    )
    error_message = "Le projet Pages doit être relié au dépôt GitHub sylvainmetayer/site, branche main."
  }

  assert {
    condition     = cloudflare_pages_project.site.build_config.build_command == "npm run production" && cloudflare_pages_project.site.build_config.destination_dir == "dist" && cloudflare_pages_project.site.build_config.build_caching == true
    error_message = "Build Pages : npm run production, sortie dans dist, cache de build activé."
  }

  # Pages n'accepte un apex que si la zone est chez Cloudflare.
  assert {
    condition     = cloudflare_pages_domain.site.name == "www.sylvain.dev" && cloudflare_pages_domain.site.project_name == cloudflare_pages_project.site.name
    error_message = "Le domaine personnalisé www.sylvain.dev doit être attaché au projet Pages sylvain-dev."
  }
}

# Avec un jeton webmention.io, il n'existe qu'en production, en secret.
run "jeton_webmention_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN     = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID    = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK   = "https://example.invalid/fake-deploy-hook"
        SITE_WEBMENTION_IO_TOKEN = "fake-webmention-token"
      }
    }
  }

  assert {
    condition     = cloudflare_pages_project.site.deployment_configs.production.env_vars["WEBMENTION_IO_TOKEN"].type == "secret_text"
    error_message = "WEBMENTION_IO_TOKEN doit être une variable secrète du déploiement de production."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucun jeton webmention.io."
  }

  assert {
    condition     = toset(keys(cloudflare_pages_project.site.deployment_configs.production.env_vars)) == toset(["WEBMENTION_IO_TOKEN"])
    error_message = "Sans SITE_CF_ANALYTICS_TOKEN, aucune variable CF_ANALYTICS_* en production."
  }
}

# Avec un jeton Web Analytics en lecture, la liste « les plus lus » reçoit le
# jeton (secret), le compte et le site, en production seulement, à côté du
# jeton webmention.io.
run "les_plus_lus_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN     = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID    = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK   = "https://example.invalid/fake-deploy-hook"
        SITE_WEBMENTION_IO_TOKEN = "fake-webmention-token"
        SITE_CF_ANALYTICS_TOKEN  = "fake-analytics-token"
      }
    }
  }

  assert {
    condition = (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["CF_ANALYTICS_TOKEN"].type == "secret_text" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["CF_ACCOUNT_ID"].value == "0123456789abcdef0123456789abcdef" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["CF_ANALYTICS_SITE_TAG"].value == "fake-site-tag" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["WEBMENTION_IO_TOKEN"].type == "secret_text"
    )
    error_message = "La production doit recevoir CF_ANALYTICS_TOKEN (secret), CF_ACCOUNT_ID, CF_ANALYTICS_SITE_TAG et toujours WEBMENTION_IO_TOKEN."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucun jeton."
  }
}

# Sans DID, pas d'enregistrement _atproto ; avec, un TXT did=… sur le domaine.
run "handle_bluesky_absent_sans_did" {
  command = plan

  variables {
    bluesky_did = null
  }

  assert {
    condition     = length(ovh_domain_zone_record.atproto) == 0
    error_message = "Sans bluesky_did, aucun enregistrement _atproto."
  }
}

run "handle_bluesky" {
  command = plan

  variables {
    bluesky_did = "did:plc:abcdefghijklmnop"
  }

  assert {
    condition = (
      ovh_domain_zone_record.atproto[0].subdomain == "_atproto" &&
      ovh_domain_zone_record.atproto[0].fieldtype == "TXT" &&
      ovh_domain_zone_record.atproto[0].target == "\"did=did:plc:abcdefghijklmnop\""
    )
    error_message = "Le handle Bluesky se vérifie par un TXT _atproto.sylvain.dev contenant did=<DID>."
  }
}

# sylvain.dev n'est pas une zone Cloudflare : pas d'injection automatique du
# beacon, le site l'insère lui-même avec le jeton exporté.
run "web_analytics" {
  command = plan

  assert {
    condition     = cloudflare_web_analytics_site.site.host == "www.sylvain.dev"
    error_message = "Web Analytics doit suivre l'hôte www.sylvain.dev."
  }

  assert {
    condition     = cloudflare_web_analytics_site.site.auto_install == false
    error_message = "auto_install doit rester à false : sylvain.dev n'est pas une zone Cloudflare."
  }

  assert {
    condition     = output.web_analytics_token == "fake-beacon-token"
    error_message = "La sortie web_analytics_token (cfBeaconToken de site.json) doit être le site_token du site Web Analytics."
  }
}

run "cname_ovh_court_circuite_le_joker" {
  command = plan

  assert {
    condition = (
      ovh_domain_zone_record.www.zone == "sylvain.dev" &&
      ovh_domain_zone_record.www.subdomain == "www" &&
      ovh_domain_zone_record.www.fieldtype == "CNAME"
    )
    error_message = "www.sylvain.dev doit être un CNAME explicite dans la zone OVH sylvain.dev, sinon le joker l'envoie vers Pangolin."
  }

  # Sans le point final, OVH complète la cible avec la zone.
  assert {
    condition     = ovh_domain_zone_record.www.target == "sylvain-dev-9f1.pages.dev."
    error_message = "La cible du CNAME doit être le sous-domaine pages.dev du projet, terminé par un point."
  }

  assert {
    condition     = ovh_domain_zone_record.www.ttl == 300
    error_message = "TTL du CNAME : 300."
  }

  assert {
    condition = (
      ovh_domain_zone_record.bing_verification.subdomain == "09a445c40a86467fe5577a2c6ce7c67b" &&
      ovh_domain_zone_record.bing_verification.fieldtype == "CNAME" &&
      ovh_domain_zone_record.bing_verification.target == "verify.bing.com."
    )
    error_message = "La vérification Bing est un CNAME <code> à l'apex (pas sous www) vers verify.bing.com., point final compris."
  }

  assert {
    condition     = output.pages_subdomain == "sylvain-dev-9f1.pages.dev"
    error_message = "La sortie pages_subdomain doit être le sous-domaine du projet Pages."
  }
}

# Le workflow daily-build du dépôt site lit le deploy hook sous ce nom.
run "deploy_hook_present" {
  command = plan

  assert {
    condition = (
      length(github_actions_secret.pages_deploy_hook) == 1 &&
      github_actions_secret.pages_deploy_hook[0].secret_name == "CLOUDFLARE_PAGES_DEPLOY_HOOK" &&
      github_actions_secret.pages_deploy_hook[0].repository == github_repository.site.name
    )
    error_message = "Avec SITE_PAGES_DEPLOY_HOOK, le secret CLOUDFLARE_PAGES_DEPLOY_HOOK doit être posé sur le dépôt site."
  }
}

# Absent : pas de secret, et le check daily_build_deploy_hook le signale au
# lieu de laisser le Daily Build échouer chaque matin sans bruit.
run "deploy_hook_absent_signale" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN  = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID = "0123456789abcdef0123456789abcdef"
      }
    }
  }

  expect_failures = [check.daily_build_deploy_hook]

  assert {
    condition     = length(github_actions_secret.pages_deploy_hook) == 0
    error_message = "Sans SITE_PAGES_DEPLOY_HOOK, aucun secret GitHub Actions ne doit être créé."
  }
}

run "jeton_sonarcloud_optionnel" {
  command = plan

  assert {
    condition     = length(github_actions_secret.sonar_token) == 0
    error_message = "Sans SITE_SONAR_TOKEN, aucun secret SONAR_TOKEN ne doit être créé."
  }
}

run "jeton_sonarcloud_present" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_SONAR_TOKEN       = "fake-sonar-token"
      }
    }
  }

  assert {
    condition = (
      length(github_actions_secret.sonar_token) == 1 &&
      github_actions_secret.sonar_token[0].secret_name == "SONAR_TOKEN" &&
      github_actions_secret.sonar_token[0].repository == github_repository.site.name
    )
    error_message = "Avec SITE_SONAR_TOKEN, le secret SONAR_TOKEN doit être posé sur le dépôt site."
  }
}

run "syndication_variables_sans_secrets" {
  command = plan

  assert {
    condition = (
      github_actions_variable.mastodon_instance.variable_name == "MASTODON_INSTANCE" &&
      github_actions_variable.mastodon_instance.value == "https://bdx.town" &&
      github_actions_variable.bluesky_handle.variable_name == "BLUESKY_HANDLE" &&
      github_actions_variable.bluesky_handle.value == "sylvain.dev"
    )
    error_message = "Les variables MASTODON_INSTANCE et BLUESKY_HANDLE doivent être posées sur le dépôt site."
  }

  assert {
    condition     = length(github_actions_secret.mastodon_token) == 0 && length(github_actions_secret.bluesky_app_password) == 0
    error_message = "Sans SITE_MASTODON_TOKEN ni SITE_BLUESKY_APP_PASSWORD, aucun secret de syndication ne doit être créé."
  }
}

run "syndication_secrets_presents" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN      = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID     = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK    = "https://example.invalid/fake-deploy-hook"
        SITE_MASTODON_TOKEN       = "fake-mastodon"
        SITE_BLUESKY_APP_PASSWORD = "fake-bluesky"
      }
    }
  }

  assert {
    condition = (
      length(github_actions_secret.mastodon_token) == 1 &&
      github_actions_secret.mastodon_token[0].secret_name == "MASTODON_TOKEN" &&
      length(github_actions_secret.bluesky_app_password) == 1 &&
      github_actions_secret.bluesky_app_password[0].secret_name == "BLUESKY_APP_PASSWORD"
    )
    error_message = "Avec leurs clés SOPS, les secrets MASTODON_TOKEN et BLUESKY_APP_PASSWORD doivent être posés sur le dépôt site."
  }
}

run "app_cloudflare_absente_par_defaut" {
  command = plan

  assert {
    condition     = length(github_app_installation_repository.cloudflare) == 0
    error_message = "Sans cloudflare_github_installation_id, aucun accès d'app GitHub ne doit être posé."
  }
}

run "app_cloudflare_en_mode_depots_choisis" {
  command = plan

  variables {
    cloudflare_github_installation_id = 12345678
  }

  assert {
    condition = (
      length(github_app_installation_repository.cloudflare) == 1 &&
      tostring(github_app_installation_repository.cloudflare[0].installation_id) == "12345678" &&
      github_app_installation_repository.cloudflare[0].repository == github_repository.site.name
    )
    error_message = "Avec cloudflare_github_installation_id, l'app GitHub Cloudflare doit recevoir l'accès au dépôt site."
  }
}

# Avec l'URL OPML (SOPS) et le jeton Pangolin (tofu/pangolin_config), les trois
# variables FRESHRSS_* existent en production seulement, en secret ; l'URL
# seule n'en crée aucune.
run "export_opml_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_FRESHRSS_OPML_URL = "https://rss.example.invalid/api/query.php?f=opml"
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.pangolin_config
    values = {
      outputs = {
        rss_site_build_access_token = { "P-Access-Token-Id" = "fake-id", "P-Access-Token" = "fake-token" }
      }
    }
  }

  assert {
    condition = alltrue([
      for name in ["FRESHRSS_OPML_URL", "FRESHRSS_ACCESS_TOKEN_ID", "FRESHRSS_ACCESS_TOKEN"] :
      cloudflare_pages_project.site.deployment_configs.production.env_vars[name].type == "secret_text"
    ]) && cloudflare_pages_project.site.deployment_configs.production.env_vars["FRESHRSS_ACCESS_TOKEN"].value == "fake-token"
    error_message = "La production doit recevoir FRESHRSS_OPML_URL, FRESHRSS_ACCESS_TOKEN_ID et FRESHRSS_ACCESS_TOKEN en secret."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucun jeton FreshRSS."
  }
}

run "url_opml_sans_jeton_pangolin" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_FRESHRSS_OPML_URL = "https://rss.example.invalid/api/query.php?f=opml"
      }
    }
  }

  assert {
    condition     = local.production_env_vars == {}
    error_message = "Sans le jeton Pangolin, aucune variable FRESHRSS_*."
  }
}

# Avec la clé d'API (SOPS) et le jeton Pangolin (tofu/pangolin_config), les
# variables TREK_* existent en production seulement ; une clé
# seule, ou un jeton seul, n'en crée aucune.
run "voyages_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_TREK_API_KEY      = "fake-trek-key"
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.pangolin_config
    values = {
      outputs = {
        trek_site_build_access_token = { "P-Access-Token-Id" = "fake-trek-id", "P-Access-Token" = "fake-trek-token" }
      }
    }
  }

  assert {
    condition = alltrue([
      for name in ["TREK_API_KEY", "TREK_ACCESS_TOKEN_ID", "TREK_ACCESS_TOKEN"] :
      cloudflare_pages_project.site.deployment_configs.production.env_vars[name].type == "secret_text"
      ]) && (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["TREK_ACCESS_TOKEN"].value == "fake-trek-token" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["TREK_URL"].value == "https://travels.sylvain.cloud"
    )
    error_message = "La production doit recevoir la clé et le jeton de TREK en secret, et son adresse."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucune clé ni aucun jeton de TREK."
  }
}

run "cle_voyages_sans_jeton_pangolin" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_TREK_API_KEY      = "fake-trek-key"
      }
    }
  }

  assert {
    condition     = local.production_env_vars == {}
    error_message = "Sans les jetons Pangolin, aucune variable TREK_*."
  }
}

# Avec la clé d'API (SOPS) et le jeton Pangolin (tofu/pangolin_config), les
# variables DAWARICH_* existent en production seulement ; une clé seule n'en
# crée aucune.
run "today_dawarich_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_DAWARICH_API_KEY  = "fake-dawarich-key"
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.pangolin_config
    values = {
      outputs = {
        dawarich_site_build_access_token = { "P-Access-Token-Id" = "fake-dawarich-id", "P-Access-Token" = "fake-dawarich-token" }
      }
    }
  }

  assert {
    condition = alltrue([
      for name in ["DAWARICH_API_KEY", "DAWARICH_ACCESS_TOKEN_ID", "DAWARICH_ACCESS_TOKEN"] :
      cloudflare_pages_project.site.deployment_configs.production.env_vars[name].type == "secret_text"
      ]) && (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["DAWARICH_ACCESS_TOKEN"].value == "fake-dawarich-token" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["DAWARICH_URL"].value == "https://tracks.sylvain.cloud"
    )
    error_message = "La production doit recevoir la clé et le jeton de Dawarich en secret, et son adresse."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucune clé ni aucun jeton de Dawarich."
  }
}

run "cle_dawarich_sans_jeton_pangolin" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_DAWARICH_API_KEY  = "fake-dawarich-key"
      }
    }
  }

  assert {
    condition     = local.production_env_vars == {}
    error_message = "Sans les jetons Pangolin, aucune variable DAWARICH_*."
  }
}

# Le PAT GitHub va en secret à la production seulement.
run "github_token_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_GITHUB_TOKEN      = "fake-github-pat"
      }
    }
  }

  assert {
    condition = (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["GITHUB_TOKEN"].type == "secret_text" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["GITHUB_TOKEN"].value == "fake-github-pat"
    )
    error_message = "La production doit recevoir le PAT GitHub en secret."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucun jeton GitHub."
  }
}

# Avec la clé d'API (SOPS) et la sortie de tofu/pangolin_config (liste et
# jeton), les variables KARAKEEP_* existent en production seulement ; une clé
# seule n'en crée aucune.
run "liens_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_KARAKEEP_API_KEY  = "fake-karakeep-key"
      }
    }
  }

  override_data {
    target = data.terraform_remote_state.pangolin_config
    values = {
      outputs = {
        karakeep_site_build = { list_id = "listefictive123", "P-Access-Token-Id" = "fake-karakeep-id", "P-Access-Token" = "fake-karakeep-token" }
      }
    }
  }

  assert {
    condition = alltrue([
      for name in ["KARAKEEP_API_KEY", "KARAKEEP_ACCESS_TOKEN_ID", "KARAKEEP_ACCESS_TOKEN"] :
      cloudflare_pages_project.site.deployment_configs.production.env_vars[name].type == "secret_text"
      ]) && (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["KARAKEEP_ACCESS_TOKEN"].value == "fake-karakeep-token" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["KARAKEEP_LIST_ID"].value == "listefictive123" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["KARAKEEP_URL"].value == "https://keep.sylvain.cloud"
    )
    error_message = "La production doit recevoir la clé et le jeton de Karakeep en secret, la liste et l'adresse en clair."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucune clé ni aucun jeton de Karakeep."
  }
}

run "cle_liens_sans_liste_pangolin" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_KARAKEEP_API_KEY  = "fake-karakeep-key"
      }
    }
  }

  assert {
    condition     = local.production_env_vars == {}
    error_message = "Sans la liste et le jeton de tofu/pangolin_config, aucune variable KARAKEEP_*."
  }
}

# Avec la clé d'API setlist.fm (SOPS), la production reçoit SETLISTFM_API_KEY en
# secret et SETLISTFM_USER en clair ; les previews ne reçoivent rien.
run "setlistfm_en_production_seulement" {
  command = plan

  override_data {
    target = data.sops_file.secrets
    values = {
      data = {
        CLOUDFLARE_API_TOKEN   = "fake-cloudflare-token"
        CLOUDFLARE_ACCOUNT_ID  = "0123456789abcdef0123456789abcdef"
        SITE_PAGES_DEPLOY_HOOK = "https://example.invalid/fake-deploy-hook"
        SITE_SETLISTFM_API_KEY = "fake"
      }
    }
  }

  assert {
    condition = (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["SETLISTFM_API_KEY"].type == "secret_text" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["SETLISTFM_USER"].type == "plain_text"
    )
    error_message = "La production doit recevoir SETLISTFM_API_KEY en secret et SETLISTFM_USER en clair."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent recevoir aucune variable setlist.fm."
  }
}

# La liste des pays visités arrive en clair, en JSON, en production seulement ;
# vide (le défaut), la variable n'existe pas et la page n'est pas générée.
run "pays_visites_en_production_seulement" {
  command = plan

  variables {
    visited_countries = ["France", "Germany"]
  }

  assert {
    condition = (
      cloudflare_pages_project.site.deployment_configs.production.env_vars["VISITED_COUNTRIES"].type == "plain_text" &&
      cloudflare_pages_project.site.deployment_configs.production.env_vars["VISITED_COUNTRIES"].value == "[\"France\",\"Germany\"]"
    )
    error_message = "La production doit recevoir VISITED_COUNTRIES en clair, tableau JSON des noms."
  }

  assert {
    condition     = try(length(cloudflare_pages_project.site.deployment_configs.preview.env_vars), 0) == 0
    error_message = "Les previews ne doivent pas recevoir la liste des pays."
  }
}

run "pas_de_pays_sans_liste" {
  command = plan

  assert {
    condition     = !contains(keys(local.production_env_vars), "VISITED_COUNTRIES")
    error_message = "Sans liste, pas de variable VISITED_COUNTRIES."
  }
}

run "pays_en_double_refuse" {
  command = plan

  variables {
    visited_countries = ["France", "france"]
  }

  expect_failures = [var.visited_countries]
}
