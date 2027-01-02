# ---------------------------------------------------------------------------
# Invariants de la configuration Pangolin / Uptime Kuma : routage des cibles,
# disposition des règles pays, moniteurs, sorties lues par Ansible et
# séparation production / démo de Flip Planning.
#
# Les runs `plan` n'assertent que des valeurs issues de la configuration (ou de
# data sources surchargées), connues au plan. Les runs `apply` couvrent ce qui
# dépend d'attributs calculés (identifiants, jetons, FQDN), fixés ci-dessous par
# des override_resource pour être à la fois connus et distincts : le mock donne
# sinon la même valeur à toutes les ressources d'un même type, et une égalité
# d'identifiants ne prouverait rien.
#
# Aucun backend, aucune clé SOPS, aucun appel réseau.
# ---------------------------------------------------------------------------

mock_provider "pangolin" {}
# L'IdP passe par la clé root (pocket_id.tf) ; pocketid_client.pangolin valide
# son URL de rappel, qu'un mock tire au hasard.
mock_provider "pangolin" {
  alias = "root"
  mock_resource "pangolin_idp" {
    defaults = {
      redirect_url = "https://pangolin.example.test/auth/idp/1/oidc/callback"
    }
  }
}
mock_provider "uptimekuma" {}
mock_provider "http" {}
mock_provider "pocketid" {}

# Les pays de voyage dépendent de l'horloge du plan (plantimestamp) : sans cette
# valeur, le nombre de règles pays changerait le jour où un voyage se termine.
# Les runs qui les testent fixent la leur, avec des dates hors d'atteinte.
variables {
  travel_countries = {}

  # Les secrets arrivent par variables (secrets.tf) : des valeurs factices.
  pangolin_org_id                  = "homelab"
  pangolin_config_state_passphrase = "tofu-test-passphrase-not-a-secret"
  pangolin_url                     = "https://api.pangolin.example.test"
  pangolin_api_key                 = "fake-pangolin-api-key"
  pangolin_root_api_key            = "fake-pangolin-root-api-key"
  uptimekuma_endpoint              = "https://uptime.example.test"
  uptimekuma_username              = "admin"
  uptimekuma_password              = "fake-uptimekuma-pass"
  home_ip                          = "203.0.113.10"
  immich_pin                       = "123456"
  neonova_pin                      = "123456"
  vitrine_asso_pin                 = "123456"
  flip_planning_pin                = "123456"
  ntfy_uptime_kuma_token           = "fake-ntfy-uptime-kuma-token"
  pocket_id_api_token              = "fake-pocket-id-static-api-key"
  telegram_bot_token               = "fake-telegram-bot-token"
  telegram_chat_id                 = "-100123456789"
  # Passerelle IA (ai_gateway.tf), allumée : sa clé doit exister.
  ai_anthropic_api_key     = "fake-anthropic-api-key"
  ai_openrouter_api_key    = "fake-openrouter-api-key"
  ai_infomaniak_api_key    = "fake-infomaniak-api-key"
  ai_infomaniak_product_id = "12345"
  ai_infomaniak_enabled    = true
  # La liste Karakeep du build de sylvain.dev existe : sa règle et son jeton aussi.
  karakeep_site_list_id = "listefictive123"
}

# local.domain_ids indexe "sylvain.cloud" et "sylvain.dev" : une liste vide
# (valeur simulée par défaut) ferait échouer ces deux lookups.
# Tous les champs de l'objet imbriqué sont fournis, sans quoi la valeur ne se
# convertit pas vers le type du schéma.
override_data {
  target = data.pangolin_domains.all
  values = {
    domains = [
      {
        domain_id            = "dom-cloud"
        base_domain          = "sylvain.cloud"
        type                 = "ns"
        verified             = true
        failed               = false
        tries                = 0
        config_managed       = false
        prefer_wildcard_cert = false
        cert_resolver        = "letsencrypt"
        custom_cert_resolver = ""
        error_message        = ""
      },
      {
        domain_id            = "dom-dev"
        base_domain          = "sylvain.dev"
        type                 = "ns"
        verified             = true
        failed               = false
        tries                = 0
        config_managed       = false
        prefer_wildcard_cert = false
        cert_resolver        = "letsencrypt"
        custom_cert_resolver = ""
        error_message        = ""
      },
    ]
  }
}

# Les identifiants des règles sont des attributs calculés : sans valeur fixe,
# le mock leur donne à toutes la même valeur et l'audit d'inventaire ne
# comparerait rien. Une surcharge sans clé vise toutes les instances d'un
# for_each : un identifiant commun à toutes les règles pays PASS, un autre aux
# DROP.
override_resource {
  target = pangolin_resource_rule.allow_countries
  values = { id = 1010 }
}

override_resource {
  target = pangolin_resource_rule.block_country
  values = { id = 1099 }
}

override_resource {
  target = pangolin_resource_rule.immich_home_ip
  values = { id = 2004 }
}

override_resource {
  target = pangolin_resource_rule.dawarich_home_ip
  values = { id = 2005 }
}

override_resource {
  target = pangolin_resource_rule.trek_home_ip
  values = { id = 2006 }
}

# Un identifiant commun à toutes les instances, comme pour les règles pays.
override_resource {
  target = pangolin_resource_rule.backslash_guard
  values = { id = 2008 }
}

override_resource {
  target = pangolin_resource_rule.path_bypass
  values = { id = 2011 }
}

override_resource {
  target = pangolin_resource_rule.trek_mcp
  values = { id = 2009 }
}

override_resource {
  target = pangolin_resource_rule.monica_crm_mcp
  values = { id = 2099 }
}

override_resource {
  target = pangolin_resource_rule.healthlog_mcp
  values = { id = 2098 }
}

override_resource {
  target = pangolin_resource_rule.beszel_agent_connect
  values = { id = 2012 }
}

override_resource {
  target = pangolin_resource_rule.victoria_logs_insert
  values = { id = 2013 }
}

override_resource {
  target = pangolin_resource_rule.rss_opml
  values = { id = 2014 }
}

override_resource {
  target = pangolin_resource_rule.demo_planning_worldwide
  values = { id = 2015 }
}

override_resource {
  target = pangolin_resource_rule.demo_ardoise_worldwide
  values = { id = 2040 }
}

override_resource {
  target = pangolin_resource_access_token.rss_site_build
  values = { id = "tok-rss-build", token = "jeton-rss-build" }
}

override_resource {
  target = pangolin_resource_rule.trek_site_stats
  values = { id = 2016 }
}

override_resource {
  target = pangolin_resource_rule.trek_site_trips
  values = { id = 2019 }
}

override_resource {
  target = pangolin_resource_rule.trek_site_trip
  values = { id = 2020 }
}

override_resource {
  target = pangolin_resource_access_token.trek_site_build
  values = { id = "tok-trek-build", token = "jeton-trek-build" }
}

override_resource {
  target = pangolin_resource_rule.dawarich_site_stats
  values = { id = 2018 }
}

override_resource {
  target = pangolin_resource_rule.dawarich_site_countries
  values = { id = 2021 }
}

override_resource {
  target = pangolin_resource_access_token.dawarich_site_build
  values = { id = "tok-dawarich-build", token = "jeton-dawarich-build" }
}

override_resource {
  target = pangolin_resource_rule.karakeep_site_links
  values = { id = 2017 }
}

override_resource {
  target = pangolin_resource_access_token.karakeep_site_build
  values = { id = "tok-karakeep-build", token = "jeton-karakeep-build" }
}

# Identifiants des cibles, des jetons d'accès et des rôles, lus par les audits
# target_inventory (rules.tf) et access_inventory (access_inventory.tf) : sans
# valeur fixe, le mock leur donne une valeur que les réponses simulées
# ci-dessous ne peuvent pas porter. Un identifiant commun à toutes les cibles,
# et un propre à l'une d'elles : la réponse simulée porte les deux.
override_resource {
  target = pangolin_target.website
  values = { id = 101 }
}

override_resource {
  target = pangolin_target.website["flip_planning_mailpit"]
  values = { id = 102 }
}

override_resource {
  target = pangolin_resource_access_token.healthcheck
  values = { id = "tok-healthcheck", token = "jeton-healthcheck" }
}

override_resource {
  target = pangolin_resource_access_token.karakeep_clients
  values = { id = "tok-karakeep", token = "jeton-karakeep" }
}

override_resource {
  target = pangolin_resource_access_token.immich_clients
  values = { id = "tok-immich", token = "jeton-immich" }
}

override_resource {
  target = pangolin_resource_access_token.openpost_clients
  values = { id = "tok-openpost", token = "jeton-openpost" }
}

override_resource {
  target = pangolin_resource_access_token.openwebui_clients
  values = { id = "tok-openwebui", token = "jeton-openwebui" }
}

override_resource {
  target = pangolin_resource_access_token.papra_clients
  values = { id = "tok-papra", token = "jeton-papra" }
}

override_resource {
  target = pangolin_role.apps
  values = { id = 3001 }
}

# --- Réponses réalistes de l'API Pangolin (cas nominal) ---------------------

# GET /v1/org/{org}/access-tokens?limit=1000 : un jeton par ressource de
# jetons déclarée (les identifiants fixés plus haut). Comme en vrai,
# `pagination.total` ne compte pas la liste.
override_data {
  target = data.http.pangolin_access_tokens
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"accessTokens": [
        {"accessTokenId": "tok-healthcheck", "title": "Healthcheck", "resourceName": "Flip Planning", "expiresAt": null},
        {"accessTokenId": "tok-beszel-agent", "title": "Beszel agent", "resourceName": "Beszel", "expiresAt": null},
        {"accessTokenId": "tok-karakeep", "title": "Karakeep", "resourceName": "Karakeep", "expiresAt": null},
        {"accessTokenId": "tok-papra", "title": "Papra mobile", "resourceName": "Papra", "expiresAt": null},
        {"accessTokenId": "tok-trek-mcp", "title": "TREK MCP", "resourceName": "TREK", "expiresAt": null},
        {"accessTokenId": "tok-flip-planning", "title": "Healthcheck Flip Planning", "resourceName": "Flip Planning", "expiresAt": null},
        {"accessTokenId": "tok-demo-planning", "title": "Healthcheck Demo Planning", "resourceName": "Demo Planning", "expiresAt": null}
      ], "pagination": {"total": 2, "limit": 1000, "offset": 0}},
      "success": true, "error": false, "message": "Access tokens retrieved successfully", "status": 200}
    EOT
  }
}

# GET /v1/org/{org}/roles?pageSize=1000 : les deux rôles intégrés, celui
# commun à pangolin_role.apps et celui de Jellyfin.
override_data {
  target = data.http.pangolin_roles
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"roles": [
        {"roleId": 1, "name": "Admin", "description": "", "isAdmin": true, "allowSsh": true},
        {"roleId": 2, "name": "Member", "description": "", "isAdmin": null, "allowSsh": false},
        {"roleId": 3001, "name": "immich", "description": "", "isAdmin": null, "allowSsh": false},
        {"roleId": 90, "name": "jellyfin", "description": "", "isAdmin": null, "allowSsh": false}
      ], "pagination": {"total": 4, "page": 1, "pageSize": 1000}},
      "success": true, "error": false, "message": "Roles retrieved successfully", "status": 200}
    EOT
  }
}


# GET /v1/org/{org}/resources?pageSize=1000 : les 17 ressources gérées, et un
# reste désactivé créé dans l'UI, que l'audit doit ignorer puisqu'il n'est pas
# servi.
override_data {
  target = data.http.pangolin_resources
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"resources": [
        {"resourceId": 65, "niceId": "beszel", "name": "Beszel", "fullDomain": "monitoring.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 21, "niceId": "betisier", "name": "Betisier", "fullDomain": "betisier.sylvain.dev", "sso": false, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 60, "niceId": "dawarich", "name": "Dawarich", "fullDomain": "tracks.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 81, "niceId": "demo-planning", "name": "Demo Planning", "fullDomain": "demo-planning.sylvain.dev", "sso": false, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 80, "niceId": "flip-planning", "name": "Flip Planning", "fullDomain": "flip-planning.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 10, "niceId": "immich", "name": "Immich", "fullDomain": "photos.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": 7, "headerAuthId": null, "enabled": true},
        {"resourceId": 62, "niceId": "karakeep", "name": "Karakeep", "fullDomain": "keep.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 11, "niceId": "nextcloud", "name": "nextcloud", "fullDomain": "sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 83, "niceId": "promptoramix", "name": "Promptoramix", "fullDomain": "promptoramix.sylvain.cloud", "sso": false, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 32, "niceId": "rss", "name": "RSS", "fullDomain": "rss.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 61, "niceId": "trek", "name": "TREK", "fullDomain": "travels.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 33, "niceId": "wiki", "name": "Wiki (Bookstack)", "fullDomain": "wiki.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 63, "niceId": "wishlist", "name": "Wishlist", "fullDomain": "cadeaux.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": true},
        {"resourceId": 90, "niceId": "test-manuel", "name": "Test manuel", "fullDomain": "test.sylvain.cloud", "sso": true, "passwordId": null, "pincodeId": null, "headerAuthId": null, "enabled": false}
      ], "pagination": {"total": 14, "pageSize": 1000, "page": 1}},
      "success": true, "error": false, "message": "Resources retrieved successfully", "status": 200}
    EOT
  }
}

# GET /v1/resource/{id}/targets, même réponse pour chaque ressource gérée (une
# surcharge vise toutes les instances du for_each). Une cible sondée et saine,
# et une cible sans sonde dont scheme et port sont NULL, comme NAS en vrai :
# l'audit ne doit rien reprocher à cette dernière.
override_data {
  target = data.http.pangolin_targets
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"targets": [
        {"targetId": 101, "ip": "flip-planning", "method": "http", "port": 8080, "enabled": true,
         "path": "/", "pathMatchType": "prefix", "priority": 1,
         "hcEnabled": true, "hcScheme": "http", "hcMode": "http", "hcHostname": "flip-planning",
         "hcPort": 8080, "hcPath": "/", "hcHealth": "healthy"},
        {"targetId": 102, "ip": "192.168.1.137", "method": "http", "port": 9999, "enabled": true,
         "path": null, "pathMatchType": null, "priority": 100,
         "hcEnabled": false, "hcScheme": null, "hcMode": null, "hcHostname": null,
         "hcPort": null, "hcPath": null, "hcHealth": "unknown"}
      ], "pagination": {"total": 2, "pageSize": 1000, "page": 1}},
      "success": true, "error": false, "message": "Targets retrieved successfully", "status": 200}
    EOT
  }
}

# GET /v1/resource/{id}/rules, même réponse pour chaque ressource couverte.
# Elle contient les identifiants de TOUTES les règles déclarées, y compris les
# règles spécifiques (2004 à 2012) : si l'une d'elles disparaît de
# local.declared_extra_rules, le run nominal échoue.
override_data {
  target = data.http.pangolin_rules
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"rules": [
        {"ruleId": 1010, "action": "PASS", "match": "COUNTRY", "value": "FR", "priority": 10, "enabled": true},
        {"ruleId": 2004, "action": "ACCEPT", "match": "IP", "value": "203.0.113.10", "priority": 12, "enabled": true},
        {"ruleId": 2005, "action": "ACCEPT", "match": "IP", "value": "203.0.113.10", "priority": 12, "enabled": true},
        {"ruleId": 2006, "action": "ACCEPT", "match": "IP", "value": "203.0.113.10", "priority": 12, "enabled": true},
        {"ruleId": 2008, "action": "DROP", "match": "PATH", "value": "/*/*%5C*/*", "priority": 1, "enabled": true},
        {"ruleId": 2009, "action": "PASS", "match": "PATH", "value": "/mcp", "priority": 3, "enabled": true},
        {"ruleId": 2012, "action": "PASS", "match": "PATH", "value": "/api/beszel/agent-connect", "priority": 3, "enabled": true},
        {"ruleId": 2011, "action": "ACCEPT", "match": "PATH", "value": "/share/*", "priority": 4, "enabled": true},
        {"ruleId": 1099, "action": "DROP", "match": "COUNTRY", "value": "ALL", "priority": 99, "enabled": true}
      ], "pagination": {"total": 9, "pageSize": 1000, "page": 1}},
      "success": true, "error": false, "message": "Rules retrieved successfully", "status": 200}
    EOT
  }
}

# --- Identifiants calculés, fixés et distincts -----------------------------

# Sites. flip porte les identifiants Newt que flip.yml lit dans ce state.
override_resource {
  target = pangolin_site.proxmox_lxc
  values = { id = 1, newt_id = "newt-proxmox-lxc", newt_secret = "secret-proxmox-lxc" }
}

override_resource {
  target = pangolin_site.pangolin
  values = { id = 2 }
}

override_resource {
  target = pangolin_site.proxmox_docker
  values = { id = 3, newt_id = "newt-proxmox-docker", newt_secret = "secret-proxmox-docker" }
}

override_resource {
  target = pangolin_site.pi
  values = { id = 4, newt_id = "newt-pi", newt_secret = "secret-pi" }
}

override_resource {
  target = pangolin_site.flip
  values = { id = 5, newt_id = "newt-flip", newt_secret = "secret-flip" }
}

override_resource {
  target = pangolin_site.demo_planning
  values = { id = 7, newt_id = "newt-demo-planning", newt_secret = "secret-demo-planning" }
}

override_resource {
  target = pangolin_site.nas
  values = { id = 6, newt_id = "newt-nas", newt_secret = "secret-nas" }
}

override_resource {
  target = pangolin_role.jellyfin
  values = { id = 90 }
}

override_resource {
  target = pangolin_site_resource.jellyfin
  values = { id = 91 }
}

override_resource {
  target = pangolin_role.mediamanager
  values = { id = 92 }
}

override_resource {
  target = pangolin_site_resource.mediamanager
  values = { id = 93 }
}

override_resource {
  target = pangolin_role.mediamanager_admin
  values = { id = 94 }
}

override_resource {
  target = pangolin_site_resource.prowlarr
  values = { id = 95 }
}

override_resource {
  target = pangolin_site_resource.qbittorrent
  values = { id = 96 }
}

override_resource {
  target = pangolin_site_resource.holyarrs
  values = { id = 97 }
}

# Support à distance (remote_support.tf) : son site, son rôle, ses ressources
# et leurs cibles.
override_resource {
  target = pangolin_site.pc_sylvain
  values = { id = 9, newt_id = "newt-pc-sylvain", newt_secret = "secret-pc-sylvain" }
}

override_resource {
  target = pangolin_site.pc_papa
  values = { id = 8, newt_id = "newt-pc-papa", newt_secret = "secret-pc-papa" }
}

override_resource {
  target = pangolin_role.support
  values = { id = 97 }
}

# Passerelle IA (ai_gateway.tf).
override_resource {
  target = pangolin_ai_provider.anthropic["ia"]
  values = { id = 41 }
}

override_resource {
  target = pangolin_ai_provider.openrouter["ia"]
  values = { id = 42 }
}

override_resource {
  target = pangolin_ai_provider.infomaniak["ia"]
  values = { id = 43 }
}

override_resource {
  target = pangolin_ai_provider.maison["ia"]
  values = { id = 44 }
}

override_resource {
  target = pangolin_resource.ai_gateway["ia"]
  values = { id = 3201, full_domain = "ia.sylvain.cloud" }
}

override_resource {
  target = pangolin_virtual_api_key.ai["essai"]
  values = { id = "vk-essai", secret = "pangolin-key-essai.not-a-secret" }
}

override_resource {
  target = pangolin_virtual_api_key.ai["immich_power_tools"]
  values = { id = "vk-ipt", secret = "pangolin-key-ipt.not-a-secret" }
}

override_resource {
  target = pangolin_resource.remote_desktop["pc_sylvain_vnc"]
  values = { id = 3101 }
}

override_resource {
  target = pangolin_resource.remote_desktop["pc_sylvain_rdp"]
  values = { id = 3102 }
}

override_resource {
  target = pangolin_target.remote_desktop["pc_sylvain_vnc"]
  values = { id = 3111 }
}

override_resource {
  target = pangolin_target.remote_desktop["pc_sylvain_rdp"]
  values = { id = 3112 }
}

override_resource {
  target = pangolin_resource.remote_desktop["pc_papa_vnc"]
  values = { id = 3103 }
}

override_resource {
  target = pangolin_target.remote_desktop["pc_papa_vnc"]
  values = { id = 3113 }
}

# Ressources publiques : un identifiant par instance de pangolin_resource.website
# (une surcharge peut viser une seule instance d'un for_each, vérifié sur
# OpenTofu 1.13), ceux de l'API quand un commentaire du code les cite.
override_resource {
  target = pangolin_resource.website["betisier"]
  values = { id = 21 }
}

override_resource {
  target = pangolin_resource.website["dawarich"]
  values = { id = 60 }
}

override_resource {
  target = pangolin_health_check.lan["bbox"]
  values = { id = 91 }
}

override_resource {
  target = pangolin_health_check.lan["nas"]
  values = { id = 92 }
}

override_resource {
  target = pangolin_resource.website["homepage"]
  values = { id = 66, full_domain = "home.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["demo_planning"]
  values = { id = 81, full_domain = "demo-planning.sylvain.dev" }
}

override_resource {
  target = pangolin_resource.website["demo_ardoise"]
  values = { id = 196, full_domain = "demo-ardoise.sylvain.dev" }
}

override_resource {
  target = pangolin_resource.website["flip_planning"]
  values = { id = 80, full_domain = "flip-planning.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["immich"]
  values = { id = 10 }
}

override_resource {
  target = pangolin_resource.website["immich_selfie_timelapse"]
  values = { id = 24 }
}

override_resource {
  target = pangolin_resource.website["gazette"]
  values = { id = 197 }
}

override_resource {
  target = pangolin_resource.website["immich_power_tools"]
  values = { id = 193 }
}

override_resource {
  target = pangolin_resource.website["homebox"]
  values = { id = 69 }
}

override_resource {
  target = pangolin_resource.website["papra"]
  values = { id = 73 }
}

override_resource {
  target = pangolin_resource.website["speedtest_tracker"]
  values = { id = 70 }
}

override_resource {
  target = pangolin_resource.website["grocy"]
  values = { id = 74 }
}

override_resource {
  target = pangolin_resource.website["popote"]
  values = { id = 198 }
}

override_resource {
  target = pangolin_resource.website["fraicheur"]
  values = { id = 4002 }
}

override_resource {
  target = pangolin_resource.website["ardoise"]
  values = { id = 195 }
}

override_resource {
  target = pangolin_resource.website["ntfy"]
  values = { id = 71 }
}

override_resource {
  target = pangolin_resource.website["victoria_logs"]
  values = { id = 72, full_domain = "logs.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["karakeep"]
  values = { id = 62 }
}

override_resource {
  target = pangolin_resource.website["monica_crm"]
  values = { id = 39, full_domain = "crm.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["beszel"]
  values = { id = 65 }
}

override_resource {
  target = pangolin_resource.website["nextcloud"]
  values = { id = 11 }
}

override_resource {
  target = pangolin_resource.website["neonova"]
  values = { id = 98 }
}

override_resource {
  target = pangolin_resource.website["neonova_apercu"]
  values = { id = 100 }
}

override_resource {
  target = pangolin_resource.website["neonova_outils"]
  values = { id = 140 }
}

override_resource {
  target = pangolin_resource.website["vitrine_asso"]
  values = { id = 101 }
}

override_resource {
  target = pangolin_resource.website["enclosed"]
  values = { id = 67 }
}

override_resource {
  target = pangolin_resource.website["pairdrop"]
  values = { id = 110 }
}

override_resource {
  target = pangolin_resource.website["bentopdf"]
  values = { id = 190 }
}

override_resource {
  target = pangolin_resource.website["yamtrack"]
  values = { id = 192 }
}

override_resource {
  target = pangolin_resource.website["openwebui"]
  values = { id = 194 }
}

override_resource {
  target = pangolin_resource.website["promptoramix"]
  values = { id = 83, full_domain = "promptoramix.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["openpost"]
  values = { id = 85, full_domain = "posts.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["guestroll"]
  values = { id = 86, full_domain = "guestroll.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["rss"]
  values = { id = 32 }
}

override_resource {
  target = pangolin_resource.website["trek"]
  values = { id = 61, full_domain = "travels.sylvain.cloud" }
}

override_resource {
  target = pangolin_resource.website["wiki"]
  values = { id = 33 }
}

override_resource {
  target = pangolin_resource.website["wishlist"]
  values = { id = 63 }
}

override_resource {
  target = pangolin_resource.website["healthlog"]
  values = { id = 92, full_domain = "sante.sylvain.cloud" }
}

# Jetons d'accès : ceux des clients MCP de TREK, et ceux des healthchecks de
# Flip Planning, un par environnement.
override_resource {
  target = pangolin_resource_access_token.trek_mcp_clients
  values = { id = "tok-trek-mcp", token = "jeton-trek-mcp" }
}

override_resource {
  target = pangolin_resource_access_token.monica_crm_mcp_clients
  values = { id = "tok-monica-mcp", token = "jeton-monica-mcp" }
}

override_resource {
  target = pangolin_resource_access_token.healthlog_mcp_clients
  values = { id = "tok-healthlog-mcp", token = "jeton-healthlog-mcp" }
}

# Un identifiant commun aux deux agents distants de Beszel.
override_resource {
  target = pangolin_resource_access_token.beszel_agents
  values = { id = "tok-beszel-agent", token = "jeton-beszel-agent" }
}

# Un identifiant commun aux deux agents de journaux distants.
override_resource {
  target = pangolin_resource_access_token.log_agents
  values = { id = "tok-log-agent", token = "jeton-log-agent" }
}

override_resource {
  target = pangolin_resource_access_token.healthcheck["flip_planning"]
  values = { id = "tok-flip-planning", token = "jeton-flip-planning" }
}

override_resource {
  target = pangolin_resource_access_token.healthcheck["demo_planning"]
  values = { id = "tok-demo-planning", token = "jeton-demo-planning" }
}

# Uptime Kuma : canal de notification et dossiers.
override_resource {
  target = uptimekuma_notification_ntfy.ntfy
  values = { id = 13 }
}

override_resource {
  target = uptimekuma_notification_telegram.supervision
  values = { id = 9 }
}

override_resource {
  target = uptimekuma_monitor_group.backups
  values = { id = 11 }
}

override_resource {
  target = uptimekuma_monitor_group.self_hosted
  values = { id = 12 }
}

# Jetons push : un par moniteur (une surcharge par instance de
# uptimekuma_monitor_push.backup), pour prouver que chaque sortie lue par
# Ansible pointe sur SON moniteur (la démo a déjà poussé sur celui de la
# production).
override_resource {
  target = uptimekuma_monitor_push.backup["betisier"]
  values = { push_token = "push-betisier" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["dawarich"]
  values = { push_token = "push-dawarich" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["flip_planning"]
  values = { push_token = "push-flip-planning" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["immich"]
  values = { push_token = "push-immich" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["monica_crm"]
  values = { push_token = "push-monica-crm" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["nextcloud"]
  values = { push_token = "push-nextcloud" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_pangolin
  values = { push_token = "push-pangolin" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_jellyfin
  values = { push_token = "push-jellyfin" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_media
  values = { push_token = "push-media" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_git_mirror
  values = { push_token = "push-git-mirror" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_pve_config
  values = { push_token = "push-pve-config" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_vzdump
  values = { push_token = "push-vzdump" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_geoip
  values = { push_token = "push-cron-geoip" }
}

override_resource {
  target = uptimekuma_monitor_push.backup_pocket_id
  values = { push_token = "push-pocket-id" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_betisier_reset
  values = { push_token = "push-cron-betisier-reset" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_demo_ardoise_reset
  values = { push_token = "push-cron-demo-ardoise-reset" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_nas_cert
  values = { push_token = "push-cron-nas-cert" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_kdrive_sync
  values = { push_token = "push-cron-kdrive-sync" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_media_cold
  values = { push_token = "push-cron-media-cold" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_git_mirror
  values = { push_token = "push-cron-git-mirror" }
}

override_resource {
  target = uptimekuma_monitor_push.health_nas
  values = { push_token = "push-health-nas" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_vzdump_restore_test
  values = { push_token = "push-cron-vzdump-restore-test" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["pve"]
  values = { push_token = "push-cron-pve-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["docker"]
  values = { push_token = "push-cron-docker-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["pi"]
  values = { push_token = "push-cron-pi-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["flip"]
  values = { push_token = "push-cron-flip-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["pangolin"]
  values = { push_token = "push-cron-pangolin-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_updates["lxc"]
  values = { push_token = "push-cron-lxc-updates" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_smart["pve"]
  values = { push_token = "push-cron-pve-smart" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_smart["pi"]
  values = { push_token = "push-cron-pi-smart" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_smart["nas"]
  values = { push_token = "push-cron-nas-smart" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_thin_pool
  values = { push_token = "push-cron-pve-thin-pool" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_dns["pi"]
  values = { push_token = "push-cron-dns-pi" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_dns["lxc"]
  values = { push_token = "push-cron-dns-lxc" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_ntfy_subscribers
  values = { push_token = "push-cron-ntfy-subscribers" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_ci_key_audit
  values = { push_token = "push-cron-ci-key-audit" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_papra_ovh
  values = { push_token = "push-cron-papra-ovh" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_dav_copy
  values = { push_token = "push-cron-dav-copy" }
}

override_resource {
  target = uptimekuma_monitor_push.cron_log_alerts
  values = { push_token = "push-cron-log-alerts" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["papra"]
  values = { push_token = "push-papra" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["openpost"]
  values = { push_token = "push-openpost" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["guestroll"]
  values = { push_token = "push-guestroll" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["rss"]
  values = { push_token = "push-rss" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["trek"]
  values = { push_token = "push-trek" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["karakeep"]
  values = { push_token = "push-karakeep" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["homebox"]
  values = { push_token = "push-homebox" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["speedtest_tracker"]
  values = { push_token = "push-speedtest-tracker" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["grocy"]
  values = { push_token = "push-grocy" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["popote"]
  values = { push_token = "push-popote" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["fraicheur"]
  values = { push_token = "push-fraicheur" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["ardoise"]
  values = { push_token = "push-ardoise" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["ntfy"]
  values = { push_token = "push-ntfy" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["beszel"]
  values = { push_token = "push-beszel" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["wiki"]
  values = { push_token = "push-wiki" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["wishlist"]
  values = { push_token = "push-wishlist" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["healthlog"]
  values = { push_token = "push-healthlog" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["yamtrack"]
  values = { push_token = "push-yamtrack" }
}

override_resource {
  target = uptimekuma_monitor_push.backup["openwebui"]
  values = { push_token = "push-openwebui" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["docker"]
  values = { push_token = "push-ssh-docker" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["demo-planning"]
  values = { push_token = "push-ssh-demo-planning" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["flip"]
  values = { push_token = "push-ssh-flip" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["pangolin"]
  values = { push_token = "push-ssh-pangolin" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["pi"]
  values = { push_token = "push-ssh-pi" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["newt-lxc"]
  values = { push_token = "push-ssh-newt-lxc" }
}

override_resource {
  target = uptimekuma_monitor_push.ssh_login["pve"]
  values = { push_token = "push-ssh-pve" }
}
# --- Liaisons et authentification faite main (binding_inventory.tf) ---------

# Identifiants des ressources privées et du client OLM de la CI : sans valeur
# fixe, le mock leur donne la même à toutes. Immich porte 10 dans la liste
# simulée des ressources publiques, avec un PIN.
override_resource {
  target = pangolin_client.ci_runner
  values = { id = 4001 }
}

override_resource {
  target = pangolin_site_resource.app_proxy
  values = { id = 501 }
}

override_resource {
  target = pangolin_site_resource.nas_web
  values = { id = 502 }
}

override_resource {
  target = pangolin_site_resource.monica_crm
  values = { id = 516 }
}

override_resource {
  target = pangolin_site_resource.printer
  values = { id = 503 }
}

override_resource {
  target = pangolin_site_resource.docker_apps
  values = { id = 504 }
}

override_resource {
  target = pangolin_site_resource.pi
  values = { id = 505 }
}

override_resource {
  target = pangolin_site_resource.proxmox
  values = { id = 506 }
}

override_resource {
  target = pangolin_site_resource.nas
  values = { id = 507 }
}

override_resource {
  target = pangolin_site_resource.dns
  values = { id = 508 }
}

override_resource {
  target = pangolin_site_resource.flip
  values = { id = 509 }
}

override_resource {
  target = pangolin_site_resource.vpn
  values = { id = 514 }
}

override_resource {
  target = pangolin_site_resource.vpn_flip
  values = { id = 515 }
}

# GET /v1/org/{org}/site-resources?pageSize=1000 : les seize ressources
# privées déclarées, avec les identifiants fixés plus haut.
override_data {
  target = data.http.pangolin_site_resources
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"siteResources": [
        {"siteResourceId": 501, "name": "BBOX", "mode": "http"},
        {"siteResourceId": 502, "name": "00-NTF-nas", "mode": "http"},
        {"siteResourceId": 503, "name": "Imprimante", "mode": "http"},
        {"siteResourceId": 504, "name": "Docker Apps", "mode": "host"},
        {"siteResourceId": 505, "name": "Raspberry PI", "mode": "host"},
        {"siteResourceId": 506, "name": "Proxmox", "mode": "host"},
        {"siteResourceId": 507, "name": "NAS", "mode": "host"},
        {"siteResourceId": 508, "name": "DNS", "mode": "host"},
        {"siteResourceId": 509, "name": "Flip", "mode": "host"},
        {"siteResourceId": 91, "name": "Jellyfin", "mode": "host"},
        {"siteResourceId": 93, "name": "MediaManager", "mode": "host"},
        {"siteResourceId": 95, "name": "Prowlarr", "mode": "host"},
        {"siteResourceId": 96, "name": "qBittorrent", "mode": "host"},
        {"siteResourceId": 97, "name": "HolyArrs", "mode": "host"},
        {"siteResourceId": 514, "name": "vpn", "mode": "gateway"},
        {"siteResourceId": 515, "name": "vpn-flip", "mode": "gateway"}
      ], "pagination": {"total": 16, "pageSize": 1000, "page": 1}},
      "success": true, "error": false, "message": "Site resources retrieved successfully", "status": 200}
    EOT
  }
}

# GET /v1/resource/{id}/roles : Admin seul sur toutes les ressources publiques
# (une surcharge sans clé vise toutes les instances du for_each) ; Immich porte
# en plus le rôle de ses ressources déclarées (3001), qui ne doit pas être
# reproché.
override_data {
  target = data.http.pangolin_resource_roles
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"roles": [
        {"roleId": 1, "name": "Admin", "description": "", "isAdmin": true}
      ]}, "success": true, "error": false, "message": "Resource roles retrieved successfully", "status": 200}
    EOT
  }
}

override_data {
  target = data.http.pangolin_resource_roles["10"]
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"roles": [
        {"roleId": 1, "name": "Admin", "description": "", "isAdmin": true},
        {"roleId": 3001, "name": "immich", "description": "", "isAdmin": null}
      ]}, "success": true, "error": false, "message": "Resource roles retrieved successfully", "status": 200}
    EOT
  }
}

# Aucun utilisateur lié, nulle part.
override_data {
  target = data.http.pangolin_resource_users
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"users": []}, "success": true, "error": false, "message": "Resource users retrieved successfully", "status": 200}
    EOT
  }
}

override_data {
  target = data.http.pangolin_site_resource_users
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"users": []}, "success": true, "error": false, "message": "Site resource users retrieved successfully", "status": 200}
    EOT
  }
}

# Admin seul sur les ressources privées, sauf Jellyfin (rôle 90) ; le client de
# la CI (4001) sur Docker Apps, aucun ailleurs.
override_data {
  target = data.http.pangolin_site_resource_roles
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"roles": [
        {"roleId": 1, "name": "Admin", "description": "", "isAdmin": true}
      ]}, "success": true, "error": false, "message": "Site resource roles retrieved successfully", "status": 200}
    EOT
  }
}

override_data {
  target = data.http.pangolin_site_resource_roles["91"]
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"roles": [
        {"roleId": 1, "name": "Admin", "description": "", "isAdmin": true},
        {"roleId": 90, "name": "jellyfin", "description": "", "isAdmin": null}
      ]}, "success": true, "error": false, "message": "Site resource roles retrieved successfully", "status": 200}
    EOT
  }
}

override_data {
  target = data.http.pangolin_site_resource_clients
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"clients": []}, "success": true, "error": false, "message": "Site resource clients retrieved successfully", "status": 200}
    EOT
  }
}

override_data {
  target = data.http.pangolin_site_resource_clients["504"]
  values = {
    status_code   = 200
    response_body = <<-EOT
      {"data": {"clients": [{"clientId": 4001, "name": "ci-runner", "subnet": "100.90.128.2/32"}]},
      "success": true, "error": false, "message": "Site resource clients retrieved successfully", "status": 200}
    EOT
  }
}


# ===========================================================================
# Runs `plan` : valeurs issues de la configuration
# ===========================================================================

# Moins de bruit de sondes (2026-10-29) : à une sonde par minute, les
# healthchecks Uptime Kuma faisaient 990k des 1,52M lignes du journal des
# requêtes de Pangolin, et Newt sondait sans fin les cibles des applis en
# pause. Chaque moniteur HTTP sonde toutes les 5 minutes et ne passe DOWN
# qu'après un nouvel essai une minute plus tard ; une sonde Pangolin par
# minute sur une cible active, aucune sur celle d'une appli en pause.
run "probes_are_sparse_and_paused_apps_are_not_probed" {
  command = plan

  # Tout moniteur HTTP du module, écrit à la main ou généré, lit sa cadence et
  # ses essais dans local.http_probe (uptime_globals.tf), qui seul fixe les
  # valeurs.
  assert {
    condition = alltrue(flatten([
      for f in fileset(path.module, "*.tf") : [
        for block in regexall("(?s)resource\\s+\"uptimekuma_monitor_http(?:_keyword)?\"\\s+\"\\w+\"\\s+\\{.*?\\n\\}", file("${path.module}/${f}")) : [
          for attribute in ["interval", "max_retries", "retry_interval", "resend_interval"] :
          length(regexall("(?m)^\\s*${attribute}\\s*=\\s*local\\.http_probe\\.${attribute}\\s*$", block)) == 1
        ]
      ]
    ]))
    error_message = "Un moniteur uptimekuma_monitor_http(_keyword) ne lit pas interval, max_retries, retry_interval et resend_interval dans local.http_probe."
  }

  assert {
    condition = alltrue([
      for key, t in pangolin_target.website :
      t.hc_enabled == (
        lookup(local.websites[local.website_targets[key].website], "enabled", true)
        && local.website_targets[key].site_id != pangolin_site.pangolin.id
      )
    ])
    error_message = "La sonde Pangolin d'une cible est coupée exactement quand son appli est en pause (enabled = false) ou sur le site local (aucun Newt ne la lancerait : la cible resterait unhealthy et Traefik la retirerait)."
  }

  # ntfy tourne sur le serveur Pangolin (ADR 0037) : sa cible est sur le site
  # local, et c'est la seule. Une autre cible posée là par mégarde perdrait sa
  # sonde sans le dire.
  assert {
    condition = (
      [for key, target in local.website_targets : key if target.site_id == pangolin_site.pangolin.id] == ["ntfy"]
      && pangolin_target.website["ntfy"].ip == "ntfy"
      && pangolin_target.website["ntfy"].port == yamldecode(file("${path.module}/../../ansible/roles/ntfy/defaults/main.yml")).ntfy_port
      && yamldecode(file("${path.module}/../../ansible/roles/ntfy/defaults/main.yml")).ntfy_network == "pangolin"
      && strcontains(file("${path.module}/../../ansible/roles/pangolin/templates/compose.yaml"), "\n    name: pangolin\n")
    )
    error_message = "ntfy, et lui seul, a sa cible sur le site local : conteneur « ntfy », port ntfy_port, sur le réseau Docker « pangolin » de la pile (ntfy_network, compose du rôle pangolin)."
  }
}

# Chaque cible sondée déclare hc_scheme / hc_mode / hc_port. Ils sont
# optionnels+calculés : non déclarés, Pangolin a stocké NULL pour gramps et
# scanopy, la sonde ne pouvait jamais réussir et les deux sites ont servi
# "no available server" pendant que `tofu plan` ne voyait rien.
#
# Les cibles des applications sont les instances de pangolin_target.website
# (websites.tf), toutes sondées sauf celles d'une appli en pause, dont la
# sonde est coupée mais garde ses réglages. hc_hostname est explicite et égal
# à `ip` : la sonde envoie le bon Host au bon conteneur, le provider ne le
# déduit pas de `ip`.
run "every_probed_target_declares_scheme_mode_and_port" {
  command = plan

  assert {
    condition = alltrue([
      for t in values(pangolin_target.website) :
      contains(["http", "https"], t.hc_scheme)
      && t.hc_mode == "http"
      && t.hc_port != null
      && t.hc_hostname == t.ip
    ])
    error_message = "Une cible sondée n'a pas hc_scheme (http/https), hc_mode = \"http\", hc_port, ou un hc_hostname égal à son ip : Pangolin stockerait NULL et la sonde échouerait toujours."
  }

  # local.website_targets fusionne par merge() les clés des applications et les
  # "<app>_<suffixe>" de leurs sub_targets : une collision (un sub_target `kc`
  # d'une application contre une autre application `<app>_kc`) écraserait une
  # cible sans un mot. Aucune clé perdue : autant de cibles que déclarées.
  assert {
    condition = length(local.website_targets) == sum(concat([0], [
      for website in values(local.websites) :
      (lookup(website, "target", null) == null ? 0 : 1) + length(lookup(website, "sub_targets", {}))
    ]))
    error_message = "Deux cibles de local.website_targets ont la même clé (une application et le sub_target d'une autre) : l'une écrase l'autre."
  }

  # Filet par fichier, indépendant de local.websites : tout bloc
  # `pangolin_target` du module, généré (websites.tf) ou écrit à la main
  # (celui qui viendra), qui ne coupe pas sa sonde en dur déclare aussi
  # hc_scheme, hc_mode, hc_port et hc_hostname, et sa cadence (hc_interval,
  # hc_unhealthy_interval), optionnelle+calculée elle aussi : non déclarée,
  # elle prendrait ce que l'API renvoie sans que le plan le voie.
  assert {
    condition = alltrue(flatten([
      for f in fileset(path.module, "*.tf") : [
        for block in regexall("(?s)resource\\s+\"pangolin_target\"\\s+\"\\w+\"\\s+\\{.*?\\n\\}", file("${path.module}/${f}")) :
        length(regexall("(?m)^\\s*hc_enabled\\s*=\\s*false\\s*$", block)) > 0 || alltrue([
          for attribute in ["hc_scheme", "hc_mode", "hc_port", "hc_hostname", "hc_interval", "hc_unhealthy_interval"] :
          length(regexall("(?m)^\\s*${attribute}\\s*=", block)) > 0
        ])
      ]
      ])) && length(flatten([
      for f in fileset(path.module, "*.tf") :
      regexall("resource\\s+\"pangolin_target\"\\s+\"", file("${path.module}/${f}"))
    ])) >= 1
    error_message = "Un bloc pangolin_target active sa sonde sans déclarer hc_scheme, hc_mode, hc_port, hc_hostname, hc_interval et hc_unhealthy_interval : Pangolin stockerait NULL (la sonde échouerait toujours) ou sa propre cadence."
  }
}

# Routage par chemin : la cible attrape-tout "/" doit avoir le numéro de
# priorité le PLUS BAS de sa ressource, sinon elle avale /db, /mail, /assets
# et /auth. Les priorités d'une même ressource sont toutes distinctes. Calculé
# sur chaque ressource qui a plusieurs cibles (sub_targets), sans liste.
run "catch_all_target_has_lowest_priority" {
  command = plan

  assert {
    condition = alltrue([
      for group in values({
        for key, t in pangolin_target.website : local.website_targets[key].website => t...
      }) :
      length(group) == 1 || (
        length([for t in group : t if t.path == "/"]) == 1
        # try : sans cible "/" (ou avec deux), one() échoue ; l'assertion doit
        # échouer avec son message, pas le run sur une erreur d'évaluation.
        && try(alltrue([
          for t in group :
          t.path == "/" || t.priority > one([for c in group : c.priority if c.path == "/"])
        ]), false)
        && length(distinct([for t in group : t.priority])) == length(group)
        && length(distinct([for t in group : t.path])) == length(group)
        && alltrue([for t in group : t.path_match_type == "prefix"])
      )
    ])
    error_message = "Une ressource multi-chemins n'a pas exactement une cible \"/\" au numéro de priorité le plus bas, ou ses cibles n'ont pas des priorités et des chemins distincts, en correspondance par préfixe."
  }

  # Garde-fou du test lui-même : sans ressource multi-chemins, l'assertion
  # ci-dessus serait vraie par construction.
  assert {
    condition     = length([for website in values(local.websites) : website if length(lookup(website, "sub_targets", {})) > 0]) >= 2
    error_message = "Les deux environnements de Flip Planning routent par chemin : ce run doit en voir au moins deux."
  }
}

# Les règles pays sont dérivées de la configuration : chaque ressource de
# local.managed_resources (les ressources gérées) a PASS FR, PASS DE et DROP ALL.
run "country_rules_cover_every_resource" {
  command = plan

  assert {
    condition     = length(pangolin_resource_rule.block_country) == length(local.managed_resources)
    error_message = "Il faut une règle DROP COUNTRY ALL par ressource couverte."
  }

  assert {
    condition     = length(pangolin_resource_rule.allow_countries) == length(local.managed_resources) * 2
    error_message = "Il faut une règle PASS par ressource couverte et par pays autorisé (FR, DE)."
  }

  assert {
    condition = alltrue([
      for name in keys(local.managed_resources) :
      contains(keys(pangolin_resource_rule.block_country), name)
      && contains(keys(pangolin_resource_rule.allow_countries), "${name}-FR")
      && contains(keys(pangolin_resource_rule.allow_countries), "${name}-DE")
    ])
    error_message = "Une ressource publique n'a pas ses trois règles pays (PASS FR, PASS DE, DROP ALL)."
  }

  assert {
    condition = alltrue([
      for rule in pangolin_resource_rule.block_country :
      rule.action == "DROP" && rule.match == "COUNTRY" && rule.value == "ALL" && rule.priority == 99
    ])
    error_message = "Le catch-all doit être DROP COUNTRY ALL à la priorité 99."
  }

  assert {
    condition = alltrue([
      for rule in pangolin_resource_rule.allow_countries :
      rule.action == "PASS" && rule.match == "COUNTRY" && rule.enabled == true
      && rule.priority == (rule.value == "FR" ? 10 : 11)
      && contains(["FR", "DE"], rule.value)
    ])
    error_message = "Les règles pays doivent être PASS COUNTRY FR (priorité 10) et DE (priorité 11)."
  }
}

# Un pays de voyage ouvre une règle PASS par ressource couverte, à sa propre
# priorité (20), sans toucher aux règles FR/DE ni à leurs priorités. Dates hors
# d'atteinte pour que le run ne dépende pas du jour où il tourne.
run "travel_countries_open_a_temporary_band" {
  command = plan

  variables {
    travel_countries = {
      IT = "2999-01-01T00:00:00Z"
      GB = "2999-01-01T00:00:00Z"
    }
  }

  assert {
    condition     = length(pangolin_resource_rule.allow_countries) == length(local.managed_resources) * 4
    error_message = "Chaque pays de voyage actif ajoute une règle PASS par ressource couverte."
  }

  assert {
    condition = alltrue([
      for key, rule in pangolin_resource_rule.allow_countries :
      rule.action == "PASS" && rule.match == "COUNTRY" && rule.enabled == true
      && endswith(key, "-${rule.value}")
      && rule.priority == lookup({ FR = 10, DE = 11, GB = 20, IT = 20 }, rule.value, 0)
    ])
    error_message = "FR et DE gardent 10 et 11 ; tous les pays de voyage partagent la priorité 20."
  }

  assert {
    condition     = length(pangolin_resource_rule.block_country) == length(local.managed_resources)
    error_message = "Un voyage n'ajoute aucune règle DROP : le catch-all reste unique par ressource."
  }

  assert {
    condition = alltrue([
      for name in keys(local.managed_resources) :
      contains(keys(pangolin_resource_rule.allow_countries), "${name}-GB")
      && contains(keys(pangolin_resource_rule.allow_countries), "${name}-IT")
    ])
    error_message = "Chaque ressource couverte s'ouvre aux pays de voyage actifs."
  }
}

# La priorité d'un pays de voyage ne dépend pas des autres : en ajouter ou en
# voir expirer un ne met pas à jour les règles de ceux qui restent ouverts.
run "travel_country_priority_ignores_the_other_trips" {
  command = plan

  variables {
    travel_countries = {
      ES = "2999-01-01T00:00:00Z"
      GB = "2999-01-01T00:00:00Z"
      IT = "2000-01-01T00:00:00Z"
    }
  }

  expect_failures = [check.travel_countries_stale]

  assert {
    condition = alltrue([
      for key, rule in pangolin_resource_rule.allow_countries :
      rule.priority == 20 if contains(["ES", "GB"], rule.value)
    ])
    error_message = "GB doit rester à 20 quand ES s'ouvre avant lui dans l'ordre alphabétique et qu'IT expire."
  }

  assert {
    condition     = length(pangolin_resource_rule.allow_countries) == length(local.managed_resources) * 4
    error_message = "ES et GB actifs, IT expiré : deux pays de voyage en plus de FR et DE."
  }
}

# Un voyage terminé ne produit plus aucune règle au plan suivant, et le check
# rappelle de retirer l'entrée. Un pays déjà autorisé n'est pas dupliqué.
run "expired_travel_country_opens_nothing" {
  command = plan

  variables {
    travel_countries = {
      GB = "2000-01-01T00:00:00Z"
      FR = "2999-01-01T00:00:00Z"
    }
  }

  expect_failures = [check.travel_countries_stale]

  assert {
    condition     = length(pangolin_resource_rule.allow_countries) == length(local.managed_resources) * 2
    error_message = "Un pays de voyage échu ou déjà autorisé ne doit ajouter aucune règle."
  }

  assert {
    condition = alltrue([
      for rule in pangolin_resource_rule.allow_countries :
      rule.priority == (rule.value == "FR" ? 10 : 11)
    ])
    error_message = "FR, même listé comme pays de voyage, garde sa règle permanente à la priorité 10."
  }
}

# La bande de priorités de rules.tf : la priorité 1 est au DROP antislash, les
# règles qui doivent décider quelle que soit l'origine (ACCEPT par chemin, PASS
# /mcp de TREK) sont entre 2 et 8, les ACCEPT d'IP maison à 9, tous AVANT les
# PASS pays (10-11, voyages à 20), et le DROP ALL en dernier (99).
run "bypass_rules_sit_in_their_priority_band" {
  command = plan

  # La procédure tRPC est écrite en entier : un joker dans ce segment laisserait
  # passer un lot `publicBookmarks.x,apiKeys.exchange`, échange mot de passe
  # contre clé d'API ouvert au monde entier.
  assert {
    condition = alltrue([
      for rule in pangolin_resource_rule.path_bypass :
      !strcontains(rule.value, "/api/trpc/") || !strcontains(rule.value, "*")
    ])
    error_message = "Aucun joker sous /api/trpc/ : tRPC regroupe plusieurs procédures dans un seul segment."
  }

  # Open WebUI : l'identifiant d'un partage est un UUID, donc un seul segment
  # portant un tiret. Un `*` seul à cet endroit ouvrirait aussi /s et
  # DELETE /api/v1/chats/share/all.
  assert {
    condition = alltrue([
      for path in keys(local.openwebui_share_paths) :
      !(startswith(path, "/s/") || startswith(path, "/api/v1/chats/share/")) || endswith(path, "/*-*")
    ])
    error_message = "Les chemins de partage d'Open WebUI (/s/, /api/v1/chats/share/) se terminent par `*-*` : jamais un `*` seul."
  }

  # Les dix règles par chemin autonomes (/mcp de TREK et de Monica, les points d'entrée
  # des agents Beszel et de journaux, l'export OPML de FreshRSS, les routes
  # que lit le build de sylvain.dev chez TREK et Dawarich) sont des PASS : elles sautent
  # les règles pays mais gardent l'authentification Pangolin (SSO ou jeton
  # d'accès).
  # Jamais un ACCEPT, toujours avant les règles pays ; Beszel et
  # VictoriaLogs n'ont aucune ouverture par chemin. Un seul joker,
  # `/api/v1/trips/**` : glob sur un segment (l'identifiant du voyage), jamais
  # un segment `*` seul, qui vaut zéro ou plusieurs segments.
  assert {
    condition = alltrue([
      for rule in [pangolin_resource_rule.trek_mcp, pangolin_resource_rule.monica_crm_mcp, pangolin_resource_rule.healthlog_mcp, pangolin_resource_rule.beszel_agent_connect, pangolin_resource_rule.victoria_logs_insert, pangolin_resource_rule.rss_opml, pangolin_resource_rule.trek_site_stats, pangolin_resource_rule.dawarich_site_stats, pangolin_resource_rule.trek_site_trips, pangolin_resource_rule.trek_site_trip, pangolin_resource_rule.dawarich_site_countries] :
      rule.action == "PASS" && rule.match == "PATH" && rule.enabled == true
      && (!strcontains(rule.value, "*") || rule.value == "/api/v1/trips/**")
      && !contains(split("/", rule.value), "*")
      && rule.priority >= 2 && rule.priority < 10
      ]) && [
      for rule in [pangolin_resource_rule.trek_mcp, pangolin_resource_rule.monica_crm_mcp, pangolin_resource_rule.healthlog_mcp, pangolin_resource_rule.beszel_agent_connect, pangolin_resource_rule.victoria_logs_insert, pangolin_resource_rule.rss_opml, pangolin_resource_rule.trek_site_stats, pangolin_resource_rule.dawarich_site_stats, pangolin_resource_rule.trek_site_trips, pangolin_resource_rule.trek_site_trip, pangolin_resource_rule.dawarich_site_countries] : rule.value
    ] == ["/mcp", "/mcp", "/mcp", "/api/beszel/agent-connect", "/insert/jsonline", "/api/query.php", "/api/v1/stats", "/api/v1/stats", "/api/v1/trips", "/api/v1/trips/**", "/api/v1/countries/visited"] && !contains(keys(local.path_bypasses), "Beszel") && !contains(keys(local.path_bypasses), "VictoriaLogs")
    error_message = "/mcp de TREK, de Monica et de HealthLog, /api/beszel/agent-connect et /insert/jsonline doivent être des PASS (pas des ACCEPT), /api/query.php (RSS), /api/v1/stats (TREK, Dawarich), /api/v1/trips et /api/v1/trips/** (TREK, un seul segment), /api/v1/countries/visited (Dawarich) sur ces chemins, avant les règles pays ; rien de Beszel ni de VictoriaLogs dans local.path_bypasses."
  }

  # La liste Karakeep que lit le build de sylvain.dev : un PASS sur ce chemin
  # exact, identifiant de la liste compris, à une priorité que ne partage
  # aucun ACCEPT des listes publiques ; son jeton est celui de Karakeep.
  assert {
    condition = [
      for rule in values(pangolin_resource_rule.karakeep_site_links) :
      "${rule.action} ${rule.match} ${rule.value} ${rule.priority} ${rule.enabled}"
      ] == ["PASS PATH /api/v1/lists/listefictive123/bookmarks 7 true"] && !contains(values(local.karakeep_public_paths), 7) && [
      for token in values(pangolin_resource_access_token.karakeep_site_build) : token.resource_id
    ] == [pangolin_resource.website["karakeep"].id]
    error_message = "La liste du build doit être un PASS (pas un ACCEPT) sur /api/v1/lists/<id>/bookmarks exactement, en priorité 7, avec un jeton rattaché à Karakeep."
  }

  # La démo publique : un PASS sur /* (ouverte à tous les pays, sans SSO donc
  # sans authentification à garder), après le ACCEPT /mcp/* de priorité 2,
  # jamais un ACCEPT, avant les règles pays.
  assert {
    condition = (
      pangolin_resource_rule.demo_planning_worldwide.action == "PASS"
      && pangolin_resource_rule.demo_planning_worldwide.match == "PATH"
      && pangolin_resource_rule.demo_planning_worldwide.value == "/*"
      && pangolin_resource_rule.demo_planning_worldwide.priority == 3
      && pangolin_resource_rule.demo_planning_worldwide.enabled == true
      && pangolin_resource.website["demo_planning"].sso == false
    )
    error_message = "La démo publique doit porter un PASS PATH /* en priorité 3 (ouverte à tous les pays), sur une ressource sans SSO."
  }

  # La démo d'Ardoise, de même : ouverte au monde, sans SSO, et servie par le
  # serveur de démo, jamais par la VM docker où tourne l'instance du foyer
  # (même nom de conteneur des deux côtés).
  assert {
    condition = (
      pangolin_resource_rule.demo_ardoise_worldwide.action == "PASS"
      && pangolin_resource_rule.demo_ardoise_worldwide.match == "PATH"
      && pangolin_resource_rule.demo_ardoise_worldwide.value == "/*"
      && pangolin_resource_rule.demo_ardoise_worldwide.priority == 3
      && pangolin_resource_rule.demo_ardoise_worldwide.enabled == true
      && pangolin_resource.website["demo_ardoise"].sso == false
      && pangolin_target.website["demo_ardoise"].site_id == pangolin_site.demo_planning.id
      && pangolin_target.website["ardoise"].site_id == pangolin_site.proxmox_docker.id
    )
    error_message = "La démo d'Ardoise doit porter un PASS PATH /* en priorité 3 sur une ressource sans SSO, sa cible sur le site demo-planning ; l'instance du foyer reste sur la VM docker."
  }

  # L'override donne le même identifiant à toutes les instances d'une règle
  # for_each : l'audit d'inventaire ne verrait pas qu'une d'elles manque à
  # declared_extra_rules. D'où une comparaison sur les chemins, connus au plan.
  assert {
    condition = alltrue([
      for rule in concat(
        values(pangolin_resource_rule.path_bypass),
        values(pangolin_resource_rule.backslash_guard),
        [pangolin_resource_rule.trek_mcp, pangolin_resource_rule.monica_crm_mcp, pangolin_resource_rule.healthlog_mcp, pangolin_resource_rule.beszel_agent_connect, pangolin_resource_rule.victoria_logs_insert, pangolin_resource_rule.rss_opml, pangolin_resource_rule.trek_site_stats, pangolin_resource_rule.dawarich_site_stats, pangolin_resource_rule.trek_site_trips, pangolin_resource_rule.trek_site_trip, pangolin_resource_rule.dawarich_site_countries, pangolin_resource_rule.demo_planning_worldwide, pangolin_resource_rule.demo_ardoise_worldwide],
        values(pangolin_resource_rule.karakeep_site_links),
      ) :
      contains([for declared in local.declared_extra_rules : declared.value], rule.value)
    ])
    error_message = "Chaque règle par chemin doit figurer dans local.declared_extra_rules, sinon l'audit d'inventaire fait échouer le plan en production."
  }

  assert {
    condition = alltrue([
      for rule in [
        pangolin_resource_rule.immich_home_ip,
        pangolin_resource_rule.dawarich_home_ip,
        pangolin_resource_rule.trek_home_ip,
      ] :
      rule.action == "ACCEPT" && rule.match == "IP" && rule.value == "203.0.113.10"
      && rule.priority < 10 && rule.enabled == true
    ])
    error_message = "Les ACCEPT de l'IP maison doivent être devant les PASS pays (10-11) : derrière, l'IP maison (française) n'atteignait jamais la règle."
  }

  assert {
    condition = alltrue([
      for rule in [pangolin_resource_rule.dawarich_site_stats, pangolin_resource_rule.dawarich_site_countries] :
      pangolin_resource_rule.dawarich_home_ip.priority < rule.priority
    ])
    error_message = "L'ACCEPT de l'IP maison de Dawarich doit précéder ses PASS par chemin : sa carte appelle ces deux routes, renvoyées sinon au SSO depuis la maison."
  }

  assert {
    condition     = pangolin_resource_rule.trek_mcp.priority < pangolin_resource_rule.trek_home_ip.priority
    error_message = "Le PASS de /mcp de TREK doit précéder l'ACCEPT de l'IP maison : un assistant y présente un jeton, même depuis la maison."
  }
}

# Les ouvertures par chemin de local.path_bypasses (rules.tf) : exactement les
# chemins relus dans les sources de chaque application, rien de plus large.
# Ajouter un chemin oblige à le lister ici.
run "path_bypasses_open_exactly_the_reviewed_paths" {
  command = plan

  assert {
    condition = toset(keys(pangolin_resource_rule.path_bypass)) == toset([
      "Ardoise /status.php",
      "Ardoise /ocs/v2.php/cloud/capabilities",
      "Ardoise /ocs/v2.php/apps/cospend/*",
      "Ardoise /index.php/apps/cospend/api/ping",
      "Ardoise /index.php/avatar/*",
      "Ardoise /index.php/apps/cospend/api/projects/*",
      "Ardoise /index.php/apps/cospend/apiv2/projects/*/bills",
      "Ardoise /i/*",
      "Ardoise /static/*",
      "Ardoise /api/v1/*",
      "Dawarich /s/*",
      "Dawarich /api/v1/shared/*",
      "Dawarich /cable",
      "Dawarich /shared/*",
      "Dawarich /api/v1/maps/hexagons",
      "Dawarich /assets/*",
      "Dawarich /maps_maplibre/*",
      "Dawarich /site.webmanifest",
      "Dawarich /favicon.ico",
      "Demo Planning /mcp/*",
      "Enclosed /0*",
      "Enclosed /assets/*",
      "Enclosed /api/notes/0*",
      "Enclosed /api/notes/0*/exists",
      "Flip Planning /mcp/*",
      "Flip Planning /auth/realms/planning/*",
      "Flip Planning /auth/resources/*",
      "Fraicheur /c/*",
      "Guestroll /e/*",
      "Guestroll /g/*",
      "Guestroll /api/e/*",
      "Guestroll /api/g/*",
      "Guestroll /api/media/*",
      "Guestroll /api/messages/*/audio",
      "Guestroll /unsubscribe/*",
      "Guestroll /api/unsubscribe/*",
      "Guestroll /_next/static/*",
      "Guestroll /favicon.ico",
      "Guestroll /icon.svg",
      "Guestroll /apple-icon.png",
      "HealthLog /api/withings/webhook/**",
      "HealthLog /api/version",
      "HealthLog /api/health-connect/pair",
      "HealthLog /api/health-connect/state",
      "HealthLog /api/health-connect/batch",
      "HealthLog /api/notifications/action/**",
      "HealthLog /.well-known/oauth-protected-resource",
      "HealthLog /.well-known/oauth-authorization-server",
      "HealthLog /.well-known/oauth-protected-resource/mcp",
      "HealthLog /.well-known/oauth-authorization-server/mcp",
      "HealthLog /api/mcp/oauth/register",
      "HealthLog /api/mcp/oauth/token",
      "Karakeep /public/lists/*",
      "Karakeep /_next/static/*",
      "Karakeep /api/public/*",
      "Karakeep /api/trpc/publicBookmarks.getPublicBookmarksInList",
      "Karakeep /api/v1/rss/lists/*",
      "Monica /.well-known/oauth-protected-resource/mcp",
      "Monica /.well-known/oauth-protected-resource",
      "Monica /.well-known/oauth-authorization-server",
      "Monica /.well-known/oauth-authorization-server/mcp",
      "Monica /oauth/register",
      "Monica /oauth/token",
      "Monica /dav",
      "Monica /dav/principals/*",
      "Monica /dav/calendars/*",
      "nextcloud /status.php",
      "nextcloud /index.php/204",
      "nextcloud /remote.php/*",
      "nextcloud /ocs/v1.php/*",
      "nextcloud /ocs/v2.php/*",
      "nextcloud /index.php/login/v2",
      "nextcloud /login/v2/poll",
      "nextcloud /index.php/login/v2/poll",
      "nextcloud /index.php/core/wipe/*",
      "nextcloud /index.php/core/preview",
      "nextcloud /index.php/core/preview.png",
      "nextcloud /index.php/apps/files_trashbin/preview",
      "nextcloud /index.php/apps/files_versions/preview",
      "nextcloud /index.php/apps/files/api/v1/thumbnail/*",
      "nextcloud /index.php/apps/cospend/api-priv/*",
      "nextcloud /index.php/apps/cospend/api/ping",
      "nextcloud /.well-known/caldav",
      "nextcloud /.well-known/carddav",
      "nextcloud /s/*",
      "nextcloud /index.php/s/*",
      "nextcloud /public.php/*",
      "nextcloud /apps/files_sharing/*",
      "nextcloud /index.php/apps/files_sharing/*",
      "nextcloud /apps/theming/*",
      "nextcloud /index.php/apps/theming/*",
      "nextcloud /dist/*",
      "nextcloud /core/css/*",
      "nextcloud /core/fonts/*",
      "nextcloud /core/img/*",
      "nextcloud /core/js/*",
      "nextcloud /core/l10n/*",
      "nextcloud /core/vendor/*",
      "nextcloud /apps/*/js/*",
      "nextcloud /apps/*/css/*",
      "nextcloud /apps/*/img/*",
      "nextcloud /apps/*/l10n/*",
      "nextcloud /custom_apps/*/js/*",
      "nextcloud /custom_apps/*/css/*",
      "nextcloud /custom_apps/*/img/*",
      "nextcloud /custom_apps/*/l10n/*",
      "nextcloud /apps/files_pdfviewer/*",
      "nextcloud /index.php/apps/files_pdfviewer/*",
      "nextcloud /csrftoken",
      "nextcloud /index.php/csrftoken",
      "nextcloud /index.php/apps/files/preview-service-worker.js",
      "nextcloud /apps/text/public/*",
      "ntfy /",
      "ntfy /*/json",
      "ntfy /*/ws",
      "ntfy /*/auth",
      "ntfy /uptime-kuma",
      "ntfy /scripts",
      "ntfy /github",
      "ntfy /canary",
      "ntfy /healthlog",
      "ntfy /mediamanager",
      "ntfy /guestroll",
      "ntfy /ardoise",
      "ntfy /fraicheur",
      "Open WebUI /s/*-*",
      "Open WebUI /_app/*",
      "Open WebUI /static/*",
      "Open WebUI /assets/*",
      "Open WebUI /manifest.json",
      "Open WebUI /api/config",
      "Open WebUI /api/v1/chats/share/*-*",
      "OpenPost /media/*",
      "Popote /agenda/*.ics",
      "Promptoramix /coup",
      "Promptoramix /health",
      "TREK /.well-known/oauth-protected-resource/mcp",
      "TREK /.well-known/oauth-protected-resource",
      "TREK /.well-known/oauth-authorization-server",
      "TREK /.well-known/oauth-authorization-server/mcp",
      "TREK /.well-known/openid-configuration",
      "TREK /mcp/.well-known/oauth-protected-resource",
      "TREK /mcp/.well-known/oauth-authorization-server",
      "TREK /mcp/.well-known/openid-configuration",
      "TREK /oauth/token",
      "TREK /assets/*",
      "TREK /theme-boot.js",
      "TREK /shell-guard.js",
      "TREK /icons/icon.svg",
      "TREK /icons/icon-white.svg",
      "TREK /icons/apple-touch-icon-180x180.png",
      "TREK /shared/*",
      "TREK /api/shared/*",
      "TREK /public/journey/*",
      "TREK /api/public/journey/*",
      "TREK /uploads/covers/*",
      "TREK /uploads/places/*",
      "TREK /api/feed/user/*.ics",
      "Wishlist /lists/*",
      "Wishlist /_app/*",
      "Wishlist /fonts/*",
      "Wishlist /api/assets/*",
      "Wishlist /api/users/public",
      "Wishlist /api/lists/*/items/*/claims",
    ])
    error_message = "Les chemins ouverts sans SSO ont changé : relire la liste dans website_<app>.tf et la mettre à jour ici."
  }

  # Les tables fusionnées par merge() ne doivent partager aucun chemin : une
  # clé commune garderait une seule des deux priorités, sans un mot. Même
  # contrôle sur la fusion finale de path_bypass_rules.
  assert {
    condition = (
      length(local.path_bypasses["TREK"]) == length(local.trek_mcp_public_paths) + length(local.trek_share_paths)
      && length(local.path_bypasses["Monica"]) == length(local.monica_crm_mcp_public_paths) + length(local.monica_crm_calendar_paths)
      && length(local.path_bypasses["ntfy"]) == 4 + length(local.ntfy_publish_topics)
      && length(local.path_bypass_rules) == sum([for paths in values(local.path_bypasses) : length(paths)])
    )
    error_message = "Deux tables de chemins fusionnées dans local.path_bypasses partagent une clé : l'une écrase l'autre."
  }

  assert {
    condition = alltrue([
      for key, rule in pangolin_resource_rule.path_bypass :
      rule.action == "ACCEPT" && rule.match == "PATH"
      && rule.enabled
      && rule.priority >= 2 && rule.priority < 10
    ])
    error_message = "Les ouvertures par chemin sont des ACCEPT PATH dans la bande 2 à 9 : derrière le DROP antislash (1), devant les règles pays (10)."
  }

  # Aucune ouverture ne doit rendre une interface d'administration ou d'API
  # entière : ni racine, ni `/api/*`, ni `/i/*` de FreshRSS. Promptoramix
  # n'ouvre que `/coup` (fonctions Supabase du tournoi Linkx, requêtes signées
  # en HMAC) et `/health` ; le reste est coupé par promptoramix_drop
  # (website_promptoramix.tf, run promptoramix_opens_only_coup_and_health).
  # Ardoise est la seule à ouvrir `/i/*`, qui n'y est pas l'interface (FreshRSS)
  # mais les pages d'un lien d'invité : chaque requête y porte le jeton du
  # lien, et ses pages de comptes (`/p/*`) restent derrière le SSO. Elle ouvre
  # aussi `/api/v1/*`, l'API de sa propre appli Android, qui n'a pas de session
  # Pangolin : chaque route y demande un jeton, sauf la connexion par Pocket ID
  # (website_ardoise.tf), et aucune ne lit Remote-User.
  assert {
    condition = alltrue([
      for key, rule in pangolin_resource_rule.path_bypass :
      !contains(["/*", "/api/*", "/api/v1/*", "/i/*", "/p/*"], rule.value) || contains(["Ardoise /i/*", "Ardoise /api/v1/*"], key)
    ])
    error_message = "Une ouverture par chemin couvre toute l'application ou toute son API."
  }

  # Nextcloud : les clients n'ont que la moitié « client » du login flow v2
  # (démarrage et poll) ; la moitié navigateur (flow, grant, apptoken), le
  # formulaire de connexion et les pages de réglages restent derrière le SSO,
  # comme le front controller, l'ensemble de /apps et /core/ajax (l'updater
  # web, sans login pendant une mise à jour en attente). Ce run ne dit rien de
  # ce que porte OCS, ouvert en entier pour les clients : avec un mot de passe
  # d'application administrateur, l'API de provisioning y répond aussi.
  assert {
    condition = alltrue([
      for key, rule in pangolin_resource_rule.path_bypass :
      !startswith(key, "nextcloud ") || (
        !contains(["/index.php/*", "/apps/*", "/index.php/apps/*", "/core/*", "/index.php/core/*", "/custom_apps/*", "/login", "/index.php/login", "/login/*", "/index.php/login/*", "/login/v2/*", "/index.php/login/v2/*"], rule.value)
        && length(regexall("/ajax(/|$)", rule.value)) == 0
        && length(regexall("/(flow|grant|apptoken|settings)(/|$)", rule.value)) == 0
      )
    ])
    error_message = "Nextcloud : le login web, la moitié navigateur du login flow v2 et les réglages doivent rester derrière le SSO."
  }
}

# Pangolin ne normalise pas l'antislash, que Node transforme en `/` : chaque
# ressource qui a une règle par chemin a son DROP en priorité 1, seul dans sa
# case, donc évalué avant toutes les autres. Qu'aucune ressource à règle par
# chemin n'en manque, c'est le run apply tied_rules_share_their_action qui le
# vérifie, sur les règles réellement déclarées.
run "backslash_guard_covers_every_path_rule" {
  command = plan

  assert {
    condition = alltrue([
      for rule in pangolin_resource_rule.backslash_guard :
      rule.action == "DROP" && rule.match == "PATH" && rule.value == "/*/*%5C*/*"
      && rule.priority == 1 && rule.enabled == true
    ])
    error_message = "Le garde antislash est un DROP PATH /*/*%5C*/* en priorité 1."
  }

  assert {
    condition = alltrue([
      for rule in concat(
        [pangolin_resource_rule.trek_mcp, pangolin_resource_rule.monica_crm_mcp, pangolin_resource_rule.healthlog_mcp, pangolin_resource_rule.beszel_agent_connect, pangolin_resource_rule.victoria_logs_insert, pangolin_resource_rule.rss_opml, pangolin_resource_rule.trek_site_stats, pangolin_resource_rule.dawarich_site_stats, pangolin_resource_rule.trek_site_trips, pangolin_resource_rule.trek_site_trip, pangolin_resource_rule.dawarich_site_countries, pangolin_resource_rule.demo_planning_worldwide, pangolin_resource_rule.demo_ardoise_worldwide],
        values(pangolin_resource_rule.karakeep_site_links),
        [pangolin_resource_rule.promptoramix_drop],
        values(pangolin_resource_rule.path_bypass),
      ) : rule.priority > 1
    ])
    error_message = "La priorité 1 est réservée au DROP antislash : une règle par chemin à égalité avec lui serait évaluée dans un ordre arbitraire."
  }
}

# Promptoramix est sans SSO : sans DROP, tout chemin hors ACCEPT atteindrait
# l'application depuis FR et DE. `/coup` (plateforme Linkx) et `/health` (sonde
# Kuma) sont ouverts à 2, le DROP `/*` vient à 3, devant les règles pays.
run "promptoramix_opens_only_coup_and_health" {
  command = plan

  assert {
    condition     = local.promptoramix_public_paths == { "/coup" = 2, "/health" = 2 }
    error_message = "Promptoramix n'ouvre que /coup et /health, à la priorité 2."
  }

  assert {
    condition = (
      pangolin_resource_rule.promptoramix_drop.action == "DROP"
      && pangolin_resource_rule.promptoramix_drop.match == "PATH"
      && pangolin_resource_rule.promptoramix_drop.value == "/*"
      && pangolin_resource_rule.promptoramix_drop.enabled == true
      && pangolin_resource_rule.promptoramix_drop.priority == 3
    )
    error_message = "Le DROP /* de Promptoramix doit être actif, à la priorité 3, derrière les ACCEPT (2) et devant les règles pays (10)."
  }
}

# Pangolin départage deux règles de même priorité selon l'ordre de sa base.
# Ce n'est sans conséquence que si elles ont la même action : une règle
# spécifique ne partage sa priorité, sur une même ressource, qu'avec des règles
# de la même action. Les identifiants de ressource sont calculés, d'où l'apply.
run "tied_rules_share_their_action" {
  command = apply

  assert {
    condition = alltrue([
      for slot, actions in {
        for rule in local.declared_extra_rules :
        "${rule.resource_id}:${rule.priority}" => rule.action...
      } : length(distinct(actions)) == 1
    ])
    error_message = "Deux règles d'une même ressource à la même priorité ont des actions différentes : leur ordre, laissé à Pangolin, change le résultat."
  }

  # Le garde antislash est posé d'après une liste de noms
  # (local.backslash_guarded_resources) : ce sont les règles réellement
  # déclarées qui disent si elle est complète. Toute règle PATH d'une
  # ressource, quelle qu'elle soit, impose un DROP antislash sur cette
  # ressource.
  assert {
    condition = alltrue([
      for rule in local.declared_extra_rules :
      contains([for guard in pangolin_resource_rule.backslash_guard : guard.resource_id], rule.resource_id)
      if rule.match == "PATH"
    ])
    error_message = "Une règle par chemin vise une ressource sans DROP antislash : ajouter son nom à local.standalone_path_rule_resources (rules.tf)."
  }
}

run "grocy_mobile_header_auth_stays_narrow" {
  command = apply

  # Les identifiants Basic de l'appli Android passent le SSO de Grocy, et de
  # Grocy seulement ; extended_compatibility ferait répondre aux navigateurs
  # un défi Basic au lieu de la page de connexion (website_grocy.tf).
  assert {
    condition = (
      pangolin_resource_header_auth.grocy_mobile.resource_id == pangolin_resource.website["grocy"].id
      && pangolin_resource_header_auth.grocy_mobile.extended_compatibility == false
    )
    error_message = "L'authentification Basic de l'appli Grocy vise une autre ressource, ou remplace la page de connexion des navigateurs."
  }

  # L'appli lit `user:password@` dans l'URL du serveur et l'encode en
  # Base64.DEFAULT d'Android, qui coupe la ligne à 76 caractères : un mot de
  # passe alphanumérique, `user:password` sous 58 octets.
  assert {
    condition = (
      can(regex("^[A-Za-z0-9]+$", random_password.grocy_mobile.result))
      && length("${pangolin_resource_header_auth.grocy_mobile.user}:${random_password.grocy_mobile.result}") <= 57
    )
    error_message = "Les identifiants Basic de l'appli Grocy casseraient l'URL du serveur ou son en-tête Authorization."
  }
}

# Les clients sans session Pangolin (MCP de TREK, agents Beszel et de journaux
# des hôtes Hetzner) passent avec un jeton d'accès Pangolin, pas par un
# ACCEPT ; ceux du LAN n'en ont pas. Les sorties qui les portent ont le format
# que leur lecteur découpe, et les playbooks les lisent sous la clé
# inventory_hostname.
run "access_token_outputs_follow_their_reader" {
  command = apply

  # Un jeton d'accès passe le SSO de SA ressource : un bloc copié qui garde le
  # resource_id d'une autre ouvrirait celle-ci au client. Identifiants simulés
  # distincts (override_resource plus haut).
  assert {
    condition = alltrue(flatten([
      for family in [
        { website = "karakeep", tokens = values(pangolin_resource_access_token.karakeep_clients) },
        { website = "immich", tokens = values(pangolin_resource_access_token.immich_clients) },
        { website = "openpost", tokens = values(pangolin_resource_access_token.openpost_clients) },
        { website = "openwebui", tokens = values(pangolin_resource_access_token.openwebui_clients) },
        { website = "papra", tokens = values(pangolin_resource_access_token.papra_clients) },
        { website = "trek", tokens = values(pangolin_resource_access_token.trek_mcp_clients) },
        { website = "monica_crm", tokens = values(pangolin_resource_access_token.monica_crm_mcp_clients) },
        { website = "healthlog", tokens = values(pangolin_resource_access_token.healthlog_mcp_clients) },
        { website = "beszel", tokens = values(pangolin_resource_access_token.beszel_agents) },
        { website = "victoria_logs", tokens = values(pangolin_resource_access_token.log_agents) },
        ] : [
        for token in family.tokens : token.resource_id == pangolin_resource.website[family.website].id
      ]
    ]))
    error_message = "Un jeton d'accès client (Karakeep, Immich, OpenPost, Open WebUI, Papra, MCP de TREK, de Monica et de HealthLog, agents Beszel ou de journaux) vise une autre ressource que la sienne."
  }

  # `?p_token=<id>.<jeton>` : Pangolin le découpe sur le point
  # (verifySession.ts) ; un autre séparateur et le jeton ne serait jamais lu.
  assert {
    condition = alltrue([
      for client in ["claude-ai", "claude-code"] :
      output.trek_mcp_client_access_tokens[client].connector_url == "https://travels.sylvain.cloud/mcp?p_token=tok-trek-mcp.jeton-trek-mcp"
      && output.trek_mcp_client_access_tokens[client].headers["P-Access-Token-Id"] == "tok-trek-mcp"
      && output.trek_mcp_client_access_tokens[client].headers["P-Access-Token"] == "jeton-trek-mcp"
      && output.monica_crm_mcp_client_access_tokens[client].connector_url == "https://crm.sylvain.cloud/mcp?p_token=tok-monica-mcp.jeton-monica-mcp"
      && output.monica_crm_mcp_client_access_tokens[client].headers["P-Access-Token-Id"] == "tok-monica-mcp"
    ]) && output.healthlog_mcp_client_access_tokens["claude-ai"].connector_url == "https://sante.sylvain.cloud/mcp?p_token=tok-healthlog-mcp.jeton-healthlog-mcp"
    error_message = "L'URL de connecteur (MCP de TREK, de Monica, de HealthLog) doit être https://<domaine>/mcp?p_token=<id>.<jeton>."
  }

  assert {
    condition = output.log_agent_access_tokens == {
      demo-planning = { id = "tok-log-agent", token = "jeton-log-agent" }
      flip          = { id = "tok-log-agent", token = "jeton-log-agent" }
      pangolin      = { id = "tok-log-agent", token = "jeton-log-agent" }
    }
    error_message = "log_agent_access_tokens doit donner à chaque agent distant (demo-planning, flip, pangolin) l'identifiant et le jeton de son accès Pangolin."
  }

  # HUB_HEADERS, au format « Nom: valeur » séparé par des virgules que lit
  # l'agent Beszel.
  assert {
    condition = output.beszel_agent_hub_headers == {
      demo-planning = "P-Access-Token-Id: tok-beszel-agent, P-Access-Token: jeton-beszel-agent"
      flip          = "P-Access-Token-Id: tok-beszel-agent, P-Access-Token: jeton-beszel-agent"
      pangolin      = "P-Access-Token-Id: tok-beszel-agent, P-Access-Token: jeton-beszel-agent"
    }
    error_message = "beszel_agent_hub_headers doit donner à chaque agent distant (demo-planning, flip, pangolin) ses en-têtes P-Access-Token-Id / P-Access-Token."
  }

  # Contrat Tofu <-> Ansible.
  assert {
    condition = alltrue([
      for playbook in ["demo-planning.yml", "flip.yml", "pangolin.yaml"] :
      strcontains(file("${path.module}/../../ansible/${playbook}"), "terraform_outputs.log_agent_access_tokens.value[inventory_hostname].id")
      && strcontains(file("${path.module}/../../ansible/${playbook}"), "terraform_outputs.log_agent_access_tokens.value[inventory_hostname].token")
      && strcontains(file("${path.module}/../../ansible/${playbook}"), "terraform_outputs.beszel_agent_hub_headers.value[inventory_hostname]")
    ])
    error_message = "demo-planning.yml, flip.yml et pangolin.yaml doivent lire terraform_outputs.log_agent_access_tokens.value[inventory_hostname].id et .token, et terraform_outputs.beszel_agent_hub_headers.value[inventory_hostname]."
  }
}

# Chaque liste de local.path_bypasses a été relue dans les sources d'UNE
# version de l'image : quand elle monte, une nouvelle route non authentifiée
# sous un préfixe ouvert (ou un partage déplacé) changerait en silence ce qui
# répond au monde entier sans SSO. path_bypass_images.json note cette version.
# Renovate l'y monte en même temps que le compose (customManagers de
# renovate.json). La PR ne fusionne jamais seule (dernière règle de
# renovate.json) : sa note demande de relire les sources de `reread` avant le
# merge, fait à la main, sans commit de plus.
#
# Ce run garantit que le fichier dit vrai. Le tag seul est comparé :
# l'épinglage du digest ne compte pas.
run "path_bypasses_follow_their_image" {
  command = plan

  # Une montée faite à la main, dans le compose sans le fichier (ou
  # l'inverse), contournerait la relecture : la version notée doit être celle
  # que le compose déploie, sur chaque service qui tourne cette image (Dawarich
  # en a deux : un seul monté à la main passerait sinon).
  assert {
    condition = alltrue([
      for app, pin in jsondecode(file("${path.module}/path_bypass_images.json")) :
      (
        length(regexall("image: ${replace(pin.image, ".", "\\.")}:", file("${path.module}/../../${pin.compose}"))) >= 1 &&
        length(regexall("image: ${replace(pin.image, ".", "\\.")}:", file("${path.module}/../../${pin.compose}"))) == length(regexall(
          "image: ${replace(pin.image, ".", "\\.")}:${replace(pin.version, ".", "\\.")}(@|\\s)",
          file("${path.module}/../../${pin.compose}")
        ))
      )
    ])
    error_message = "Une image de path_bypass_images.json n'est pas à la version notée dans son compose : monter les deux ensemble (Renovate le fait), la relecture des sources de reread précède le merge."
  }

  # Toute ressource ouverte par chemin est gardée, ou écartée ici avec sa
  # raison : nos propres images (planning-equipes, promptoramix, ardoise, popote, fraicheur), dont les
  # chemins suivent le code que nous écrivons. Flip Planning y compte aussi
  # pour son Keycloak (website_flip_planning.tf) : l'image officielle, mais
  # deux préfixes fixes de son realm `planning` et de ses ressources
  # statiques, que sa version n'y change pas.
  assert {
    condition = setunion(
      keys(jsondecode(file("${path.module}/path_bypass_images.json"))),
      ["Ardoise", "Demo Planning", "Flip Planning", "Fraicheur", "Popote", "Promptoramix"],
    ) == toset(keys(local.path_bypasses))
    error_message = "Une ressource de local.path_bypasses n'a pas d'entrée dans path_bypass_images.json (ou une entrée n'y correspond à aucune) : sa version relue ne serait pas gardée."
  }

  # La note de PR de Renovate (dernière règle de renovate.json) renvoie à ces
  # champs : releases et reread disent quoi relire avant le merge.
  assert {
    condition = alltrue([
      for app, pin in jsondecode(file("${path.module}/path_bypass_images.json")) :
      alltrue([for k in ["image", "version", "compose", "paths", "reread", "releases"] : try(length(pin[k]) > 0, false)])
    ])
    error_message = "Chaque entrée de path_bypass_images.json porte image, version, compose, paths, reread et releases."
  }
}

# apply_rules = false laisse les règles pays en place mais Pangolin ne les
# évalue pas : NAS et Proxmox ont ainsi répondu de partout, derrière le seul
# SSO, pendant que rules.tf affichait leurs règles. Toute ressource publique
# applique donc les siennes, et seules Betisier et Promptoramix se passent du SSO. Nextcloud l'a rejoint : ses clients et
# ses liens de partage passent par des chemins ouverts (website_nextcloud.tf),
# plus par une ressource entière sans SSO.
run "every_public_resource_applies_its_rules" {
  command = plan

  assert {
    condition     = alltrue([for r in pangolin_resource.website : r.apply_rules == true])
    error_message = "Une ressource publique a apply_rules = false : ses règles pays existent mais ne sont pas évaluées."
  }

  # Une ressource sans SSO n'a que son application pour la protéger. La liste
  # est fermée : en ajouter une est une décision, pas un oubli. Promptoramix y
  # est entrée par une décision explicite, validée par l'utilisateur : appelée
  # par les serveurs du tournoi Linkx (fonctions Supabase), pas par un
  # navigateur, elle ne peut pas passer de SSO et vérifie la signature HMAC de
  # chaque requête (website_promptoramix.tf).
  assert {
    condition     = toset([for r in pangolin_resource.website : r.name if r.sso == false]) == toset(["Betisier", "Demo Ardoise", "Demo Planning", "Promptoramix"])
    error_message = "Les ressources sans SSO doivent être exactement Betisier, Demo Ardoise et Demo Planning (démos publiques) et Promptoramix."
  }

  # Toutes les ressources publiques sont des instances de
  # pangolin_resource.website, de pangolin_resource.remote_desktop (support
  # à distance, remote_support.tf) ou de pangolin_resource.ai_gateway (sans règle
  # possible, local.unruled_resources) : aucune
  # n'échappe aux épinglages, à la page de maintenance ni à
  # local.managed_resources, qui en est dérivée.
  assert {
    condition = (
      length(flatten([
        for f in fileset(path.module, "*.tf") :
        regexall("resource\\s+\"pangolin_resource\"\\s+\"", file("${path.module}/${f}"))
      ])) == 3
      && toset(concat(
        [for r in pangolin_resource.website : r.name],
        [for r in pangolin_resource.remote_desktop : r.name],
      )) == toset(keys(local.managed_resources))
      && toset([for r in pangolin_resource.ai_gateway : r.name]) == toset(local.unruled_resources)
    )
    error_message = "Une ressource Pangolin est déclarée hors de pangolin_resource.website (websites.tf), pangolin_resource.remote_desktop (remote_support.tf) et pangolin_resource.ai_gateway (ai_gateway.tf), ou manque à local.managed_resources (local.unruled_resources pour la passerelle IA)."
  }

  # Prendre la main sur un PC : derrière le SSO, réservé au rôle support, en
  # VNC ou RDP vers la boucle locale du site, sans sonde (le PC s'éteint).
  assert {
    condition = alltrue([
      for key, r in pangolin_resource.remote_desktop :
      r.sso && r.apply_rules && contains(["vnc", "rdp"], r.mode)
      && pangolin_resource_role.remote_desktop[key].role_id == pangolin_role.support.id
      && pangolin_target.remote_desktop[key].ip == "127.0.0.1"
      && !pangolin_target.remote_desktop[key].hc_enabled
    ])
    error_message = "Une ressource de support à distance doit rester derrière le SSO, liée au seul rôle support, viser 127.0.0.1 sans sonde (remote_support.tf)."
  }

  # local.websites liste à la main les entrées local.<app>_website des
  # website_*.tf : une entrée oubliée là ne créerait rien, sans un mot.
  assert {
    condition = toset(flatten([
      for f in fileset(path.module, "website_*.tf") :
      [for m in regexall("(?m)^  (\\w+)_website = \\{", file("${path.module}/${f}")) : m[0]]
    ])) == toset(keys(local.websites))
    error_message = "Une entrée local.<app>_website d'un website_*.tf manque à local.websites (websites.tf), ou l'inverse."
  }
}

# Les attributs optionnels+calculés de pangolin_resource sont épinglés sur
# chaque ressource (resource_defaults.tf). Non déclaré, un attribut accepte ce
# que l'API renvoie et le plan ne voit plus rien ; `mode`, lui, force un
# remplacement : un changement de son défaut côté provider recréerait toutes
# les ressources qui s'y fient.
run "every_resource_declares_the_pinned_attributes" {
  command = plan

  # Aucune dérogation, sauf `enabled`, qu'une entrée de local.websites peut
  # surcharger pour mettre l'app en pause (websites.tf).
  assert {
    condition = alltrue([
      for key, r in pangolin_resource.website :
      r.mode == local.resource_pins.mode
      && r.ssl == local.resource_pins.ssl
      && r.enabled == lookup(local.websites[key], "enabled", local.resource_pins.enabled)
      && r.block_access == local.resource_pins.block_access
      && r.email_whitelist_enabled == local.resource_pins.email_whitelist_enabled
      && r.sticky_session == local.resource_pins.sticky_session
      && r.resource_policy_id == local.resource_pins.resource_policy_id
    ])
    error_message = "Une ressource Pangolin ne suit pas local.resource_pins (mode, ssl, enabled...)."
  }

  # La passerelle IA a son propre `mode` (inference) ; le reste suit les épingles.
  assert {
    condition = alltrue([
      for r in pangolin_resource.ai_gateway :
      r.mode == "inference"
      && r.ssl == local.resource_pins.ssl
      && r.enabled == local.resource_pins.enabled
      && r.block_access == local.resource_pins.block_access
      && r.email_whitelist_enabled == local.resource_pins.email_whitelist_enabled
      && r.sticky_session == local.resource_pins.sticky_session
      && r.resource_policy_id == local.resource_pins.resource_policy_id
    ])
    error_message = "La passerelle IA ne suit pas local.resource_pins (ssl, enabled...)."
  }

  # Sa sonde appelle sans clé et attend le 401 (curl du 11/11 : toutes les
  # routes), sur le FQDN de la passerelle, alertée comme les autres.
  assert {
    condition = (
      uptimekuma_monitor_http.ai_gateway["ia"].url == "https://${pangolin_resource.ai_gateway["ia"].full_domain}/v1/models"
      && toset(uptimekuma_monitor_http.ai_gateway["ia"].accepted_status_codes) == toset(["401"])
      && toset(uptimekuma_monitor_http.ai_gateway["ia"].notification_ids) == toset(local.app_notification_ids)
    )
    error_message = "La sonde de la passerelle IA doit appeler https://<FQDN>/v1/models sans clé, n'accepter que le 401 et alerter sur ntfy seul."
  }

  # Côté privé, chaque ressource déclare les siens, à la main : relu dans le
  # source, un attribut absent ne se voit pas dans le mock.
  assert {
    condition = alltrue(flatten([
      for f in fileset(path.module, "*.tf") : [
        for body in regexall("(?ms)^resource\\s+\"pangolin_site_resource\"\\s+\"\\w+\"\\s+\\{(.*?)\\n\\}", file("${path.module}/${f}")) :
        alltrue([
          for attr in ["site_ids", "ssl", "enabled"] :
          length(regexall("(?m)^\\s*${attr}\\s*=", body[0])) == 1
        ])
      ]
      ])) && length(flatten([
      for f in fileset(path.module, "*.tf") :
      regexall("(?m)^resource\\s+\"pangolin_site_resource\"\\s+\"", file("${path.module}/${f}"))
    ])) >= 10
    error_message = "Une pangolin_site_resource ne déclare pas site_ids, ssl et enabled : le plan ne verrait pas un changement fait dans l'UI."
  }

  # Les apps en pause, en toutes lettres (docs/runbooks/app-en-pause.md) : en
  # mettre une en pause ou la reprendre est une décision, pas un effet de bord.
  assert {
    condition     = [for key, r in pangolin_resource.website : key if !r.enabled] == ["grocy", "homebox", "yamtrack"]
    error_message = "Les apps en pause (enabled = false) ont changé : relire docs/runbooks/app-en-pause.md, puis cette liste."
  }

  # OpenPost : son interrupteur est dans host_vars/flip (le rôle n'y est
  # appliqué qu'une fois).
  assert {
    condition     = lookup(yamldecode(file("${path.module}/../../ansible/host_vars/flip/variables.yaml")), "openpost_enabled", true) == pangolin_resource.website["openpost"].enabled
    error_message = "openpost_enabled (ansible/host_vars/flip/variables.yaml) et enabled de l'entrée openpost (website_openpost.tf) doivent être égaux."
  }

  # Les applis de la VM docker qui ont un interrupteur : il est dans host_vars/docker.
  assert {
    condition = alltrue([
      for key in ["grocy", "homebox", "yamtrack"] :
      lookup(yamldecode(file("${path.module}/../../ansible/host_vars/docker/variables.yaml")), "${key}_enabled", true) == pangolin_resource.website[key].enabled
    ])
    error_message = "<app>_enabled (ansible/host_vars/docker/variables.yaml) et enabled de l'entrée (website_<app>.tf) doivent être égaux."
  }
}

# Deux ressources sur le même FQDN se marcheraient dessus dans Traefik.
run "resources_have_unique_fqdns" {
  command = plan

  assert {
    condition = length(distinct([
      for r in concat(values(pangolin_resource.website), values(pangolin_resource.remote_desktop), values(pangolin_resource.ai_gateway)) :
      "${r.subdomain == null ? "@" : r.subdomain}.${r.domain_id}"
    ])) == length(local.managed_resources) + length(local.unruled_resources)
    error_message = "Deux ressources Pangolin partagent le même sous-domaine sur le même domaine."
  }
}

# Page de maintenance coupée partout (la page d'erreur de Pangolin la remplace,
# maintenance.tf), et moniteurs à mot-clé inversé sur son titre : rallumée à la
# main, elle répondrait 200, et seul le mot-clé verrait le service tombé.
run "maintenance_page_and_inverted_keyword_monitors" {
  command = plan

  assert {
    condition = !local.maintenance.enabled && local.maintenance.type == "automatic" && alltrue([
      for r in concat(
        values(pangolin_resource.website),
        values(pangolin_resource.remote_desktop),
        values(pangolin_resource.ai_gateway),
      ) :
      r.maintenance_mode_enabled == local.maintenance.enabled
      && r.maintenance_mode_type == local.maintenance.type
      && r.maintenance_title == local.maintenance.title
      && r.maintenance_message == local.maintenance.message
    ])
    error_message = "La page de maintenance doit rester coupée sur chaque ressource (local.maintenance, maintenance.tf) : elle répond 200 et cache la page d'erreur de Pangolin."
  }

  # Un healthcheck par application, sauf le banc KC et Homepage
  # (healthcheck = false) : une application ajoutée l'a d'office, en retirer un
  # est une décision. Homepage n'a pas de connexion propre : son
  # jeton de sonde (sans expiration, dans un moniteur chez PikaPods) ouvrirait
  # le mur SSO ; sa panne se lit sur la santé de la cible Pangolin.
  assert {
    condition     = toset(keys(uptimekuma_monitor_http_keyword.healthcheck)) == setsubtract(toset(keys(local.websites)), ["homepage"])
    error_message = "Chaque application a son healthcheck, sauf homepage."
  }

  assert {
    condition = alltrue([
      for m in uptimekuma_monitor_http_keyword.healthcheck :
      m.invert_keyword == true
      && m.keyword == pangolin_resource.website["flip_planning"].maintenance_title
    ])
    error_message = "Chaque healthcheck doit chercher le titre de la page de maintenance en mot-clé inversé : sinon la page (HTTP 200) passe pour un service sain."
  }

  # Un healthcheck actif sur une ressource désactivée ne pourrait qu'être DOWN
  # et écrire : chaque healthcheck suit l'état de sa ressource.
  assert {
    condition = alltrue([
      for key, m in uptimekuma_monitor_http_keyword.healthcheck :
      m.active == pangolin_resource.website[key].enabled
    ])
    error_message = "Un healthcheck doit suivre l'état (enabled) de sa ressource."
  }
}

# L'URL du moniteur du dashboard Pangolin est celle que publie le rôle
# pangolin (host_vars/pangolin) : un renommage d'un seul côté laisserait le
# moniteur sonder un nom mort. Pas de mot-clé inversé ici : le dashboard n'est
# pas une ressource Pangolin, donc pas de page de maintenance à reconnaître.
run "pangolin_dashboard_monitor_follows_host_vars" {
  command = plan

  assert {
    condition = (
      uptimekuma_monitor_http.pangolin_dashboard.url == "https://hall.sylvain.cloud"
      && uptimekuma_monitor_http.pangolin_dashboard.active == true
      && uptimekuma_monitor_http.pangolin_dashboard_legacy_api.url == "https://pangolin.sylvain.cloud/api/v1/"
      && uptimekuma_monitor_http.pangolin_dashboard_legacy_api.active == true
      && uptimekuma_monitor_http.pangolin_dashboard.expiry_notification == true
      && uptimekuma_monitor_http.pangolin_dashboard_legacy_api.expiry_notification == false
      && strcontains(
        file("${path.module}/../../ansible/roles/homepage/defaults/main.yml"),
        "\n    href: https://${local.pangolin_dashboard_host}\n    group: Administration\n"
      )
      && pocketid_client.pangolin.launch_url == "https://hall.sylvain.cloud"
      && strcontains(
        file("${path.module}/../../ansible/host_vars/pangolin/variables.yaml"),
        "\npangolin_base_domain: \"sylvain.cloud\"\n"
      )
      && strcontains(
        file("${path.module}/../../ansible/host_vars/pangolin/variables.yaml"),
        "\npangolin_dashboard_url: \"hall.{{ pangolin_base_domain }}\"\n"
      )
      && strcontains(
        file("${path.module}/../../ansible/host_vars/pangolin/variables.yaml"),
        "\npangolin_dashboard_legacy_url: \"pangolin.{{ pangolin_base_domain }}\"\n"
      )
      && strcontains(
        file("${path.module}/../../ansible/host_vars/pangolin/variables.yaml"),
        "\npangolin_gerbil_endpoint: \"pangolin.{{ pangolin_base_domain }}\"\n"
      )
    )
    error_message = "Le moniteur du dashboard doit sonder pangolin_dashboard_url (ansible/host_vars/pangolin/variables.yaml), soit https://hall.sylvain.cloud, l'ancien nom (pangolin_dashboard_legacy_url) sondé sur /api/v1/ et le lanceur Pocket ID sur hall."
  }
}

# Un rôle Pangolin par slug de roles.tf, nommé comme lui, et un par
# environnement de Flip Planning.
run "one_role_per_app_slug" {
  command = plan

  assert {
    condition     = alltrue([for slug, role in pangolin_role.apps : role.name == slug])
    error_message = "Chaque rôle de pangolin_role.apps doit porter le nom de son slug."
  }

  assert {
    condition = alltrue([
      for slug in ["flip-planning"] :
      contains(keys(pangolin_role.apps), slug)
    ]) && !contains(keys(pangolin_role.apps), "demo-planning")
    error_message = "La production de Flip Planning a son propre rôle ; la démo, publique et sans SSO, n'en a aucun."
  }

  # Un rôle qu'aucun pangolin_resource_role ne lie n'ouvre rien et encombre la
  # liste des rôles (betisier et meerkat l'ont fait). Dans l'autre sens, une
  # entrée de local.websites qui nomme un rôle absent de roles.tf ferait
  # échouer le plan sur pangolin_role.apps[...].
  assert {
    condition = (
      toset(keys(pangolin_role.apps))
      == toset([for website in values(local.websites) : lookup(website, "role", null) if lookup(website, "role", null) != null])
    )
    error_message = "Un slug de roles.tf n'est lié à aucune ressource par une entrée de local.websites (champ role), ou l'inverse : le retirer, ou le lier."
  }

  # Une liaison par entrée qui nomme un rôle : toutes les applications sauf
  # Betisier et Promptoramix (sans SSO).
  assert {
    condition     = setsubtract(toset(keys(local.websites)), keys(pangolin_resource_role.website)) == toset(["betisier", "demo_ardoise", "demo_planning", "promptoramix"])
    error_message = "Chaque application derrière le SSO est liée à son rôle ; Betisier, les deux démos publiques et Promptoramix, sans SSO, à aucun."
  }

  # Chaque entrée prend le rôle de son propre slug (sa clé en kebab-case) : un
  # rôle emprunté ouvre l'application aux membres d'une autre (la production de
  # Flip Planning aux testeurs de la démo). Aucune dérogation.
  assert {
    condition = alltrue([
      for key, website in local.websites :
      lookup(website, "role", null) == null || website.role == replace(key, "_", "-")
    ])
    error_message = "Une entrée de local.websites emprunte le rôle d'une autre application."
  }

  # Immich Power Tools agit avec la clé d'API de son conteneur, sans
  # connexion : même règle, et pas de règle d'IP de la maison (son entrée n'en
  # déclare aucune). Même règle que le timelapse : un rôle propre,
  # jamais celui d'Immich (dont un membre n'y entre donc pas d'office).
  assert {
    condition = alltrue([
      for key in ["immich_selfie_timelapse", "immich_power_tools", "gazette"] :
      local.websites[key].role == replace(key, "_", "-")
      && length([for k, w in local.websites : k if lookup(w, "role", null) == local.websites[key].role]) == 1
    ])
    error_message = "Le timelapse, Power Tools et la page Gazette portent chacun un rôle propre, lié à leur seule ressource, jamais celui d'Immich."
  }
}

# ===========================================================================
# Runs `apply` : valeurs calculées (identifiants, jetons, FQDN)
# ===========================================================================

# La clé de local.managed_resources EST le nom Pangolin de la ressource : c'est
# ce que l'audit de couverture compare à l'API. Une clé décalée (ou pointant
# sur la mauvaise ressource) laisserait une application sans filtre pays tout
# en passant l'audit.
run "country_rules_attach_to_the_resource_named_by_their_key" {
  command = apply

  # Compte les ressources qui passent plutôt qu'un alltrue : une ressource
  # sans ses règles fait aussi échouer le run.
  assert {
    condition = length([
      for r in concat(values(pangolin_resource.website), values(pangolin_resource.remote_desktop)) :
      r.name if try(
        pangolin_resource_rule.block_country[r.name].resource_id == r.id
        && pangolin_resource_rule.allow_countries["${r.name}-FR"].resource_id == r.id
        && pangolin_resource_rule.allow_countries["${r.name}-DE"].resource_id == r.id,
        false
      )
    ]) == length(local.managed_resources)
    error_message = "Une entrée de local.managed_resources ne porte pas le nom exact de la ressource vers laquelle elle pointe (ou la ressource manque à la liste de ce run)."
  }

  # Garde-fou du test lui-même : sans identifiants distincts, l'égalité
  # ci-dessus serait vraie par construction.
  assert {
    condition     = length(distinct([for rule in pangolin_resource_rule.block_country : rule.resource_id])) == length(local.managed_resources)
    error_message = "Les identifiants simulés des ressources doivent être distincts pour que ce run prouve quelque chose."
  }

  # Chaque ouverture par chemin et chaque garde antislash vise la ressource
  # dont le nom préfixe sa clé ; les règles autonomes, celle de leur fichier.
  assert {
    condition = alltrue(concat(
      flatten([
        for name, paths in local.path_bypasses : [
          for path in keys(paths) :
          pangolin_resource_rule.path_bypass["${name} ${path}"].resource_id == one([for r in pangolin_resource.website : r.id if r.name == name])
        ]
      ]),
      [
        for name, rule in pangolin_resource_rule.backslash_guard :
        rule.resource_id == one([for r in pangolin_resource.website : r.id if r.name == name])
      ],
      [
        pangolin_resource_rule.immich_home_ip.resource_id == pangolin_resource.website["immich"].id,
        pangolin_resource_rule.dawarich_home_ip.resource_id == pangolin_resource.website["dawarich"].id,
        pangolin_resource_rule.trek_home_ip.resource_id == pangolin_resource.website["trek"].id,
        pangolin_resource_rule.trek_mcp.resource_id == pangolin_resource.website["trek"].id,
        pangolin_resource_rule.monica_crm_mcp.resource_id == pangolin_resource.website["monica_crm"].id,
        pangolin_resource_rule.healthlog_mcp.resource_id == pangolin_resource.website["healthlog"].id,
        pangolin_resource_rule.beszel_agent_connect.resource_id == pangolin_resource.website["beszel"].id,
        pangolin_resource_rule.victoria_logs_insert.resource_id == pangolin_resource.website["victoria_logs"].id,
        pangolin_resource_rule.rss_opml.resource_id == pangolin_resource.website["rss"].id,
        pangolin_resource_rule.trek_site_stats.resource_id == pangolin_resource.website["trek"].id,
        pangolin_resource_rule.trek_site_trips.resource_id == pangolin_resource.website["trek"].id,
        pangolin_resource_rule.trek_site_trip.resource_id == pangolin_resource.website["trek"].id,
        pangolin_resource_rule.dawarich_site_stats.resource_id == pangolin_resource.website["dawarich"].id,
        pangolin_resource_rule.dawarich_site_countries.resource_id == pangolin_resource.website["dawarich"].id,
        alltrue([for rule in values(pangolin_resource_rule.karakeep_site_links) : rule.resource_id == pangolin_resource.website["karakeep"].id]),
      ],
    ))
    error_message = "Une règle spécifique est rattachée à la mauvaise ressource."
  }
}

# Les sorties lues par les playbooks (`terraform_outputs.<nom>.value |
# default('')`) : une sortie renommée ou supprimée donne une chaîne vide sans
# erreur, et la sauvegarde ne signale plus jamais rien. Chacune doit exister et
# pointer sur le jeton de SON moniteur push.
run "outputs_read_by_ansible_point_at_their_own_push_monitor" {
  command = apply

  # Chaque sortie => le jeton push simulé de SON moniteur (override_resource
  # plus haut). Deux playbooks qui poussent sur le même moniteur se masquent
  # l'un l'autre : les URL sont distinctes, et autant que de sorties
  # uptime_*_url dans le module, si bien qu'une sortie ajoutée sans être
  # listée ici fait aussi échouer le run.
  assert {
    condition = alltrue([
      for urls in [{
        # docker.yml
        uptime_backup_nextcloud_url         = output.uptime_backup_nextcloud_url
        uptime_backup_wiki_url              = output.uptime_backup_wiki_url
        uptime_backup_rss_url               = output.uptime_backup_rss_url
        uptime_backup_monica_crm_url        = output.uptime_backup_monica_crm_url
        uptime_backup_betisier_url          = output.uptime_backup_betisier_url
        uptime_cron_betisier_reset_url      = output.uptime_cron_betisier_reset_url
        uptime_cron_demo_ardoise_reset_url  = output.uptime_cron_demo_ardoise_reset_url
        uptime_backup_dawarich_url          = output.uptime_backup_dawarich_url
        uptime_backup_trek_url              = output.uptime_backup_trek_url
        uptime_backup_healthlog_url         = output.uptime_backup_healthlog_url
        uptime_backup_karakeep_url          = output.uptime_backup_karakeep_url
        uptime_backup_homebox_url           = output.uptime_backup_homebox_url
        uptime_backup_speedtest_tracker_url = output.uptime_backup_speedtest_tracker_url
        uptime_backup_wishlist_url          = output.uptime_backup_wishlist_url
        uptime_backup_beszel_url            = output.uptime_backup_beszel_url
        uptime_backup_papra_url             = output.uptime_backup_papra_url
        uptime_backup_grocy_url             = output.uptime_backup_grocy_url
        uptime_backup_ardoise_url           = output.uptime_backup_ardoise_url
        uptime_backup_popote_url            = output.uptime_backup_popote_url
        uptime_backup_fraicheur_url         = output.uptime_backup_fraicheur_url
        uptime_backup_guestroll_url         = output.uptime_backup_guestroll_url
        uptime_backup_yamtrack_url          = output.uptime_backup_yamtrack_url
        uptime_backup_openwebui_url         = output.uptime_backup_openwebui_url
        uptime_cron_ci_key_audit_url        = output.uptime_cron_ci_key_audit_url
        uptime_cron_papra_ovh_url           = output.uptime_cron_papra_ovh_url
        uptime_cron_log_alerts_url          = output.uptime_cron_log_alerts_url
        uptime_cron_dav_copy_url            = output.uptime_cron_dav_copy_url
        # flip.yml (production, démo)
        uptime_backup_flip_planning_url = output.uptime_backup_flip_planning_url
        uptime_backup_openpost_url      = output.uptime_backup_openpost_url
        # pi.yml, lxc.yml
        uptime_backup_immich_url = output.uptime_backup_immich_url
        uptime_cron_dns_pi_url   = output.uptime_cron_dns_pi_url
        uptime_cron_dns_lxc_url  = output.uptime_cron_dns_lxc_url
        # pangolin.yaml
        uptime_backup_pangolin_url       = output.uptime_backup_pangolin_url
        uptime_cron_geoip_url            = output.uptime_cron_geoip_url
        uptime_backup_pocket_id_url      = output.uptime_backup_pocket_id_url
        uptime_backup_ntfy_url           = output.uptime_backup_ntfy_url
        uptime_cron_ntfy_subscribers_url = output.uptime_cron_ntfy_subscribers_url
        # nas.yml
        uptime_backup_jellyfin_url   = output.uptime_backup_jellyfin_url
        uptime_backup_media_url      = output.uptime_backup_media_url
        uptime_cron_nas_cert_url     = output.uptime_cron_nas_cert_url
        uptime_cron_kdrive_sync_url  = output.uptime_cron_kdrive_sync_url
        uptime_cron_media_cold_url   = output.uptime_cron_media_cold_url
        uptime_cron_git_mirror_url   = output.uptime_cron_git_mirror_url
        uptime_backup_git_mirror_url = output.uptime_backup_git_mirror_url
        uptime_health_nas_url        = output.uptime_health_nas_url
        # pve.yml
        uptime_cron_vzdump_restore_test_url = output.uptime_cron_vzdump_restore_test_url
        uptime_cron_pve_updates_url         = output.uptime_cron_pve_updates_url
        uptime_backup_pve_config_url        = output.uptime_backup_pve_config_url
        uptime_backup_vzdump_url            = output.uptime_backup_vzdump_url
        # update_notify : docker.yml, pi.yml, flip.yml, pangolin.yaml, lxc.yml
        uptime_cron_docker_updates_url   = output.uptime_cron_docker_updates_url
        uptime_cron_pi_updates_url       = output.uptime_cron_pi_updates_url
        uptime_cron_flip_updates_url     = output.uptime_cron_flip_updates_url
        uptime_cron_pangolin_updates_url = output.uptime_cron_pangolin_updates_url
        uptime_cron_lxc_updates_url      = output.uptime_cron_lxc_updates_url
        # smart_check : pve.yml, pi.yml, nas.yml
        uptime_cron_pve_smart_url = output.uptime_cron_pve_smart_url
        uptime_cron_pi_smart_url  = output.uptime_cron_pi_smart_url
        uptime_cron_nas_smart_url = output.uptime_cron_nas_smart_url
        # thin_pool_check : pve.yml
        uptime_cron_pve_thin_pool_url = output.uptime_cron_pve_thin_pool_url
        }] : alltrue([
        for name, url in urls :
        url == "https://uptime.example.test/api/push/push-${replace(trimsuffix(trimprefix(trimprefix(name, "uptime_"), "backup_"), "_url"), "_", "-")}"
        ]) && length(distinct(values(urls))) == length(flatten([
          for f in fileset(path.module, "*.tf") :
          regexall("output \"uptime_(?:backup|cron|health)_\\w+_url\"", file("${path.module}/${f}"))
      ]))
    ])
    error_message = "Une sortie uptime_*_url lue par Ansible ne pointe pas sur le jeton de SON moniteur push (push-<nom de la sortie>), deux pointent sur le même, ou une sortie manque à cette liste."
  }

  # Dans l'autre sens : un moniteur push dont aucun playbook ne lit l'URL ne
  # reçoit jamais de battement et reste rouge (searxng jusqu'à
  # leur ajout dans docker.yml, echo qui n'a pas de sauvegarde).
  assert {
    condition = alltrue([
      for name in flatten([
        for f in fileset(path.module, "*.tf") :
        regexall("output \"(uptime_(?:backup|cron|health)_\\w+_url)\"", file("${path.module}/${f}"))
      ]) :
      anytrue([
        for playbook in ["demo-planning.yml", "docker.yml", "flip.yml", "lxc.yml", "nas.yml", "pi.yml", "pangolin.yaml", "pve.yml"] :
        strcontains(file("${path.module}/../../ansible/${playbook}"), "terraform_outputs.${name}.value")
      ])
    ]) && output.uptime_backup_trek_url != ""
    error_message = "Une sortie uptime_*_url n'est lue par aucun playbook : son moniteur push ne recevra jamais rien."
  }
}

# demo-planning.yml lit ceux du site demo-planning de la même façon.
run "demo_planning_newt_credentials_come_from_its_site" {
  command = apply

  assert {
    condition     = output.demo_planning_newt_id == "newt-demo-planning" && output.demo_planning_newt_secret == "secret-demo-planning" && pangolin_site.demo_planning.docker_socket_enabled == true
    error_message = "demo_planning_newt_id / demo_planning_newt_secret doivent être ceux de pangolin_site.demo_planning."
  }
}

# L'appli Android de Monica : même nom et même conteneur que la ressource
# publique, par un client Pangolin seulement, Admin seul (aucune liaison).
run "monica_app_goes_through_the_private_resource" {
  command = plan

  assert {
    condition = (
      "${pangolin_site_resource.monica_crm.subdomain}.sylvain.cloud" == pangolin_resource.website["monica_crm"].full_domain
      && pangolin_site_resource.monica_crm.destination == pangolin_target.website["monica_crm"].ip
      && pangolin_site_resource.monica_crm.destination_port == pangolin_target.website["monica_crm"].port
      && pangolin_site_resource.monica_crm.mode == "http"
      && pangolin_site_resource.monica_crm.ssl == true
      && pangolin_site_resource.monica_crm.tcp_port_range == "443,80"
      && !anytrue([for pair in local.declared_site_resource_role_pairs : startswith(pair, "${pangolin_site_resource.monica_crm.name}|")])
    )
    error_message = "La ressource privée de Monica doit viser le conteneur de la ressource publique, sous le même nom (l'appli compare l'émetteur OAuth à l'adresse tapée), et rester à l'Admin."
  }
}

# flip.yml lit les identifiants Newt du site flip dans ce state (et échoue
# s'ils sont vides) : ils doivent venir de pangolin_site.flip, pas d'un autre
# site dont le Newt se connecterait à la place.
run "flip_newt_credentials_come_from_the_flip_site" {
  command = apply

  assert {
    condition     = output.flip_newt_id == "newt-flip" && output.flip_newt_secret == "secret-flip"
    error_message = "flip_newt_id / flip_newt_secret doivent être ceux de pangolin_site.flip."
  }

  # lxc.yml lit ceux du LXC de la même façon.
  assert {
    condition     = output.proxmox_lxc_newt_id == "newt-proxmox-lxc" && output.proxmox_lxc_newt_secret == "secret-proxmox-lxc"
    error_message = "proxmox_lxc_newt_id / proxmox_lxc_newt_secret doivent être ceux de pangolin_site.proxmox_lxc."
  }

  assert {
    condition     = pangolin_site.flip.docker_socket_enabled == true
    error_message = "Le Newt de flip lit le socket Docker pour joindre les conteneurs de Flip Planning."
  }

  # flip.internal : SSH manuel uniquement, servi par le Newt de flip vers l'IP
  # privée lue dans le state de tofu/pangolin.
  assert {
    condition = (
      pangolin_site_resource.flip.site_ids == toset([pangolin_site.flip.id])
      && pangolin_site_resource.flip.destination == "10.0.1.10"
      && pangolin_site_resource.flip.alias == "flip.internal"
      && pangolin_site_resource.flip.mode == "host"
      && pangolin_site_resource.flip.tcp_port_range == "22"
      && pangolin_site_resource.flip.udp_port_range == ""
    )
    error_message = "flip.internal doit viser l'IP privée de flip (remote state), sur le site flip, en TCP 22 (aucun UDP : plage vide, ufw sur flip ne laisse entrer que 22/tcp)."
  }
}

# Les alertes de Pangolin publient dans un topic où le jeton a le droit d'écrire,
# sur chaque événement prévu, et seules les sondes LAN passent par leur règle.
run "pangolin_alerts_publish_to_a_known_topic" {
  command = apply

  assert {
    condition = (
      contains(local.ntfy_publish_topics, local.alert_ntfy_topic)
      && alltrue([for rule in pangolin_alert_rule.ntfy : rule.enabled && length(rule.webhook_actions) == 1])
      && length(pangolin_alert_rule.ntfy) == 4
      && alltrue([for rule in pangolin_alert_rule.ntfy : jsondecode(rule.webhook_actions[0].body_template).topic == local.alert_ntfy_topic])
      && alltrue([for rule in pangolin_alert_rule.ntfy : rule.webhook_actions[0].url == "https://${pangolin_resource.website["ntfy"].full_domain}/"])
    )
    error_message = "Les règles d'alerte doivent rester actives, avec leur webhook vers un topic de ntfy_publish_topics."
  }

  # Un PC du support à distance s'éteint tous les soirs : son site n'alerte pas,
  # tous les autres oui.
  assert {
    condition = (
      pangolin_alert_rule.ntfy["site_offline"].site_ids == toset([2, 3, 1, 5, 7, 6, 4])
      && !pangolin_alert_rule.ntfy["site_offline"].all_sites
    )
    error_message = "« Site hors ligne » doit viser chaque site d'infra (local.alert_infra_sites), jamais un site du support à distance."
  }

  # Un site d'infra ajouté à nodes.tf sans entrer dans local.alert_infra_sites
  # tomberait sans prévenir.
  assert {
    condition     = length(regexall("(?m)^resource\\s+\"pangolin_site\"\\s+\"", file("${path.module}/nodes.tf"))) == length(local.alert_infra_sites)
    error_message = "Chaque pangolin_site de nodes.tf doit être dans local.alert_infra_sites (alerts.tf), sinon sa chute n'alerte pas."
  }

  assert {
    condition     = pangolin_alert_rule.ntfy["health_check_unhealthy"].health_check_ids == toset([91, 92])
    error_message = "La règle des sondes doit viser les sondes LAN, pas les sondes des cibles : leur délai est commun à la règle."
  }

  # Mêmes cadences que les cibles (websites.tf) : un seul échec n'alerte pas.
  assert {
    condition     = alltrue([for probe in pangolin_health_check.lan : probe.unhealthy_threshold == 3 && probe.healthy_threshold == 2])
    error_message = "Les sondes LAN doivent garder leurs seuils : au défaut de 1, un seul paquet perdu alerterait."
  }
}

# Aucune ressource privée en mode host n'ouvre tout l'UDP (audit ex5 du 11/11) :
# plage vide, sauf 53 pour le DNS (Blocky du Pi et du LXC). Un « * » revient si
# le provider cesse d'envoyer la chaîne vide ; une ressource qui a vraiment
# besoin d'UDP le déclare ici, avec sa raison.
run "host_resources_open_no_udp_but_dns" {
  command = plan

  assert {
    condition = alltrue([
      for r in [
        pangolin_site_resource.docker_apps, pangolin_site_resource.proxmox,
        pangolin_site_resource.nas, pangolin_site_resource.flip,
        pangolin_site_resource.jellyfin, pangolin_site_resource.mediamanager,
        pangolin_site_resource.prowlarr, pangolin_site_resource.qbittorrent,
        pangolin_site_resource.holyarrs,
      ] : r.udp_port_range == ""
    ]) && pangolin_site_resource.pi.udp_port_range == "53" && pangolin_site_resource.dns.udp_port_range == "53"
    error_message = "Les ressources privées en mode host n'ouvrent aucun UDP (plage vide), sauf le Pi et le DNS en 53 : un \"*\" ouvre tout l'UDP du serveur à ses clients."
  }
}

# L'interface de la Bbox est servie par les trois sites du LAN qui la joignent
# (vérifié depuis le Pi et le Newt du NAS le 18/11/2026).
run "bbox_is_served_by_the_lan_sites" {
  command = plan

  assert {
    condition = pangolin_site_resource.app_proxy.site_ids == toset([
      pangolin_site.proxmox_lxc.id,
      pangolin_site.pi.id,
      pangolin_site.nas.id,
    ])
    error_message = "La ressource BBOX doit rester sur les sites du LXC, du Pi et du NAS."
  }
}

# Les sorties VPN routent tout le trafic d'un client : leurs sites sont un choix.
run "vpn_gateways_exit_through_their_sites" {
  command = plan

  assert {
    condition = (
      pangolin_site_resource.vpn.mode == "gateway"
      && pangolin_site_resource.vpn.enabled == true
      && pangolin_site_resource.vpn.site_ids == toset([
        pangolin_site.proxmox_docker.id,
        pangolin_site.pi.id,
        pangolin_site.proxmox_lxc.id,
        pangolin_site.nas.id,
      ])
      && pangolin_site_resource.vpn_flip.mode == "gateway"
      && pangolin_site_resource.vpn_flip.enabled == true
      && pangolin_site_resource.vpn_flip.site_ids == toset([pangolin_site.flip.id])
    )
    error_message = "vpn et vpn-flip doivent rester des passerelles actives, vpn sortant par proxmox-docker, Raspberry PI, proxmox-lxc et nas, vpn-flip par le site flip."
  }
}

# Le Blocky du LXC newt (lxc.yml, rôle blocky en binaire), pour un téléphone
# en 4G par le client Pangolin : la ressource vise l'IP du LXC de l'inventaire,
# sur le site du LXC lui-même, en TCP et UDP 53 seulement.
run "dns_resource_points_at_the_lxc_blocky" {
  command = plan

  assert {
    condition = (
      pangolin_site_resource.dns.site_ids == toset([pangolin_site.proxmox_lxc.id])
      && pangolin_site_resource.dns.mode == "host"
      && pangolin_site_resource.dns.destination == "192.168.1.200"
      && strcontains(file("${path.module}/../../ansible/inventory/hosts"), "newt-lxc ansible_host=192.168.1.200 ")
      && pangolin_site_resource.dns.tcp_port_range == "53"
      && pangolin_site_resource.dns.udp_port_range == "53"
      && strcontains(file("${path.module}/../../ansible/lxc.yml"), "- role: blocky\n")
    )
    error_message = "La ressource dns doit viser le LXC newt de ansible/inventory/hosts (site proxmox-lxc), en TCP et UDP 53, et lxc.yml y déployer Blocky."
  }

  # Les noms fixes de Blocky (blocky_custom_dns) suivent les IP de
  # l'inventaire et de la VM docker (tofu/proxmox) ; les noms publics qui
  # pointent dans le LAN (A de tofu/dns vers le NAS) passent la protection
  # contre le rebinding, sinon ils ne résolvent plus à la maison.
  assert {
    condition = (
      yamldecode(file("${path.module}/../../ansible/roles/blocky/defaults/main.yml")).blocky_custom_dns == {
        "pve.lan"                = "192.168.1.26"
        "pve.sylvain.cloud"      = "192.168.1.26"
        "docker.lan"             = "192.168.1.216"
        "nas.lan"                = "192.168.1.137"
        "newt-lxc.lan"           = "192.168.1.200"
        "media.sylvain.cloud"    = "192.168.1.137"
        "nas.sylvain.cloud"      = "192.168.1.137"
        "holyarrs.sylvain.cloud" = "192.168.1.137"
      }
      && strcontains(file("${path.module}/../../ansible/inventory/hosts"), "pve ansible_host=192.168.1.26\n")
      && strcontains(file("${path.module}/../../ansible/inventory/hosts"), "nas ansible_host=192.168.1.137 ")
      && strcontains(file("${path.module}/../proxmox/proxmox_docker_vm.tf"), "address = \"192.168.1.216/24\"")
      && toset(yamldecode(file("${path.module}/../../ansible/roles/blocky/defaults/main.yml")).blocky_rebinding_allowed_domains) == toset([
        for f in fileset("${path.module}/../dns", "*.tf") : "${trimsuffix(f, ".tf")}.sylvain.cloud"
        if can(regex("(?m)^\\s*target\\s*=\\s*\"192\\.168\\.", file("${path.module}/../dns/${f}")))
      ])
    )
    error_message = "blocky_custom_dns doit suivre les IP de ansible/inventory/hosts et de tofu/proxmox, et blocky_rebinding_allowed_domains lister chaque A de tofu/dns vers une IP du LAN (fichier <sous-domaine>.tf)."
  }
}

# nas.yml lit les identifiants Newt du site nas dans ce state (et échoue s'ils
# sont vides), sous leur forme littérale : une sortie renommée donnerait un
# Newt sans identifiants.
run "nas_newt_credentials_and_media" {
  command = apply

  assert {
    condition = (
      output.nas_newt_id == "newt-nas" && output.nas_newt_secret == "secret-nas"
      && strcontains(file("${path.module}/../../ansible/nas.yml"), "terraform_outputs.nas_newt_id.value | default('')")
      && strcontains(file("${path.module}/../../ansible/nas.yml"), "terraform_outputs.nas_newt_secret.value | default('')")
    )
    error_message = "nas_newt_id / nas_newt_secret doivent être ceux de pangolin_site.nas, lus tels quels par ansible/nas.yml."
  }

  # Le Newt du NAS joint le Traefik du NAS (rôle nas_proxy) par son nom de
  # conteneur sur le réseau newt (nas_proxy_container_name, container_name de
  # son compose), en TCP 443 et 8443 (nas_proxy_https_port, l'entrée LAN de
  # Traefik) seulement : Jellyfin lui-même (8096) n'est plus joignable par
  # Pangolin. L'alias est le nom public dont le A vise l'IP LAN du NAS
  # (tofu/dns), pour une seule URL en LAN et dehors.
  assert {
    condition = (
      pangolin_site_resource.jellyfin.site_ids == toset([pangolin_site.nas.id])
      && pangolin_site_resource.jellyfin.mode == "host"
      && pangolin_site_resource.jellyfin.alias == "media.sylvain.cloud"
      && strcontains(file("${path.module}/../dns/media.tf"), "subdomain = \"media\"")
      && pangolin_site_resource.jellyfin.destination == "nas-proxy"
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_container_name: nas-proxy\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/templates/compose.yaml"), "container_name: {{ nas_proxy_container_name }}\n")
      && pangolin_site_resource.jellyfin.tcp_port_range == "443,8443"
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_https_port: 8443\n")
      && pangolin_site_resource.jellyfin.udp_port_range == ""
      && pangolin_site_resource.jellyfin.disable_icmp == true
    )
    error_message = "media.sylvain.cloud doit viser le conteneur nas-proxy (nas_proxy_container_name), sur le site nas, en TCP 443 et 8443 (nas_proxy_https_port) seuls, ICMP coupé."
  }

  # Une ressource privée, jamais publique, ouverte au seul rôle jellyfin.
  assert {
    condition = (
      pangolin_site_resource_role.jellyfin.site_resource_id == pangolin_site_resource.jellyfin.id
      && pangolin_site_resource_role.jellyfin.role_id == pangolin_role.jellyfin.id
      && pangolin_role.jellyfin.name == "jellyfin"
      && !contains(keys(local.websites), "jellyfin")
    )
    error_message = "media.sylvain.cloud doit être ouverte au rôle jellyfin, et Jellyfin n'avoir aucune ressource publique."
  }

  # MediaManager (essai, rôle mediamanager) comme Jellyfin : le Newt du NAS
  # joint le Traefik du NAS (nas-proxy) en TCP 443 et 8443 seuls, sous un
  # alias qui est le nom public de tofu/dns (mediamanager.tf), le même que
  # sert le routeur mediamanager de Traefik et que MediaManager donne comme
  # frontend_url ; ouvert au seul rôle mediamanager, sans ressource publique.
  # Le service de Traefik (nas_proxy_mediamanager_url) suit le conteneur et le
  # port de MediaManager, sur le réseau que crée l'un et rejoint l'autre.
  assert {
    condition = (
      pangolin_site_resource.mediamanager.site_ids == toset([pangolin_site.nas.id])
      && pangolin_site_resource.mediamanager.mode == "host"
      && pangolin_site_resource.mediamanager.alias == "mediamanager.sylvain.cloud"
      && strcontains(file("${path.module}/../dns/mediamanager.tf"), "subdomain = \"mediamanager\"")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_mediamanager_domain: mediamanager.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_frontend_url: https://mediamanager.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/templates/compose.yaml"), "\n    container_name: mediamanager\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_port: 8000\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_mediamanager_url: http://mediamanager:8000\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_network: mediamanager_proxy\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_mediamanager_network: mediamanager_proxy\n")
      && pangolin_site_resource.mediamanager.destination == pangolin_site_resource.jellyfin.destination
      && pangolin_site_resource.mediamanager.tcp_port_range == pangolin_site_resource.jellyfin.tcp_port_range
      && pangolin_site_resource.mediamanager.udp_port_range == ""
      && pangolin_site_resource.mediamanager.disable_icmp == true
      && pangolin_site_resource_role.mediamanager.site_resource_id == pangolin_site_resource.mediamanager.id
      && pangolin_site_resource_role.mediamanager.role_id == pangolin_role.mediamanager.id
      && pangolin_role.mediamanager.name == "mediamanager"
      && !contains(keys(local.websites), "mediamanager")
    )
    error_message = "mediamanager.sylvain.cloud (tofu/dns/mediamanager.tf, nas_proxy_mediamanager_domain, mediamanager_frontend_url) doit viser nas-proxy sur le site nas, en TCP 443 et 8443 comme media.sylvain.cloud, ouverte au seul rôle mediamanager, sans ressource publique ; nas_proxy_mediamanager_url doit viser le conteneur mediamanager sur mediamanager_port, et nas_proxy_mediamanager_network valoir mediamanager_network."
  }

  # Prowlarr et qBittorrent (rôle mediamanager, derrière gluetun) : même
  # nas-proxy et mêmes ports que MediaManager, un alias qui est le nom public de
  # tofu/dns (prowlarr.tf, qbittorrent.tf), le même que sert le routeur de Traefik ; liés au
  # seul rôle mediamanager-admin (jamais mediamanager), sans ressource publique.
  # L'URL du service de Traefik suit le conteneur de gluetun et les ports de
  # l'interface web de chacun, sur le réseau que crée nas_proxy.
  assert {
    condition = (
      alltrue([
        for r in [pangolin_site_resource.prowlarr, pangolin_site_resource.qbittorrent, pangolin_site_resource.holyarrs] :
        r.site_ids == toset([pangolin_site.nas.id])
        && r.mode == "host"
        && r.destination == pangolin_site_resource.jellyfin.destination
        && r.tcp_port_range == pangolin_site_resource.jellyfin.tcp_port_range
        && r.udp_port_range == ""
        && r.disable_icmp == true
        && r.ssl == false
        && r.enabled == true
      ])
      && pangolin_site_resource.prowlarr.alias == "prowlarr.sylvain.cloud"
      && pangolin_site_resource.qbittorrent.alias == "qbittorrent.sylvain.cloud"
      && strcontains(file("${path.module}/../dns/prowlarr.tf"), "subdomain = \"prowlarr\"")
      && strcontains(file("${path.module}/../dns/qbittorrent.tf"), "subdomain = \"qbittorrent\"")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_prowlarr_domain: prowlarr.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_qbittorrent_domain: qbittorrent.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_prowlarr_url: http://mediamanager-gluetun:9696\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_qbittorrent_url: http://mediamanager-gluetun:8080\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/templates/compose.yaml"), "\n    container_name: mediamanager-gluetun\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_prowlarr_port: 9696\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_qbittorrent_webui_port: 8080\n")
      && pangolin_site_resource_role.prowlarr.site_resource_id == pangolin_site_resource.prowlarr.id
      && pangolin_site_resource_role.qbittorrent.site_resource_id == pangolin_site_resource.qbittorrent.id
      && pangolin_site_resource_role.prowlarr.role_id == pangolin_role.mediamanager_admin.id
      && pangolin_site_resource_role.qbittorrent.role_id == pangolin_role.mediamanager_admin.id
      && pangolin_role.mediamanager_admin.name == "mediamanager-admin"
      && pangolin_role.mediamanager_admin.id != pangolin_role.mediamanager.id
      && !contains(keys(local.websites), "prowlarr")
      && !contains(keys(local.websites), "qbittorrent")
      # HolyArrs (essai) : même chemin, même rôle.
      && pangolin_site_resource.holyarrs.alias == "holyarrs.sylvain.cloud"
      && strcontains(file("${path.module}/../dns/holyarrs.tf"), "subdomain = \"holyarrs\"")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_holyarrs_domain: holyarrs.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_holyarrs_url: http://mediamanager-gluetun:6262\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_holyarrs_domain: holyarrs.sylvain.cloud\n")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "\nmediamanager_holyarrs_port: 6262\n")
      && pangolin_site_resource_role.holyarrs.site_resource_id == pangolin_site_resource.holyarrs.id
      && pangolin_site_resource_role.holyarrs.role_id == pangolin_role.mediamanager_admin.id
      && !contains(keys(local.websites), "holyarrs")
    )
    error_message = "prowlarr. et qbittorrent.sylvain.cloud (tofu/dns/prowlarr.tf et qbittorrent.tf, nas_proxy_*_domain) doivent viser nas-proxy sur le site nas, en TCP 443 et 8443 comme media.sylvain.cloud, ouvertes au seul rôle mediamanager-admin, sans ressource publique ; nas_proxy_prowlarr_url et nas_proxy_qbittorrent_url doivent viser le conteneur mediamanager-gluetun sur les ports de Prowlarr et de qBittorrent."
  }

  # ansible/pc-nas.yml monte un partage SMB du NAS (IP de l'entrée nas de
  # l'inventaire) : client Pangolin connecté, ce montage passe par la ressource
  # nas, qui doit viser la même IP et laisser passer TCP 445 (SMB). Elle laisse
  # aussi passer 22 (SSH d'administration, private_resources.tf), et l'UI :
  # 443 (relais du Traefik du NAS, nas_proxy_host_https_port), 8443 (Traefik
  # du NAS, nas_proxy_https_port) et 9999 (secours en HTTP).
  # L'alias est le nom public dont le A (tofu/dns/nas.tf) vise cette IP, et
  # que sert le routeur ugos de Traefik.
  assert {
    condition = (
      pangolin_site_resource.nas.destination == "192.168.1.137"
      && strcontains(file("${path.module}/../../ansible/inventory/hosts"), "nas ansible_host=192.168.1.137 ")
      && strcontains(file("${path.module}/../../ansible/pc-nas.yml"), "hostvars['nas'].ansible_host")
      && pangolin_site_resource.nas.tcp_port_range == "22,443,445,8443,9999"
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_host_https_port: 443\n")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_https_port: 8443\n")
      && pangolin_site_resource.nas.alias == "nas.sylvain.cloud"
      && strcontains(file("${path.module}/../dns/nas.tf"), "subdomain = \"nas\"")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_ugos_domain: nas.sylvain.cloud\n")
    )
    error_message = "La ressource nas doit viser l'IP du NAS de ansible/inventory/hosts, lue par ansible/pc-nas.yml, sous l'alias nas.sylvain.cloud (tofu/dns/nas.tf, nas_proxy_ugos_domain), en TCP 22 (SSH), 443 et 8443 (Traefik du NAS), 445 (SMB) et 9999 (UI en HTTP)."
  }
}

# Production et démo partagent un rôle Ansible mais rien côté Pangolin /
# Uptime Kuma : ressource, jeton d'accès, healthcheck et cibles sont
# distincts (les moniteurs de sauvegarde le sont par
# outputs_read_by_ansible_point_at_their_own_push_monitor, le SSO par
# every_public_resource_applies_its_rules), et chaque cible vise les conteneurs de
# son instance (préfixe flip_planning_container_prefix) sur le site flip.
run "demo_and_production_planning_share_nothing" {
  command = apply

  assert {
    condition = (
      pangolin_resource_access_token.healthcheck["flip_planning"].resource_id == pangolin_resource.website["flip_planning"].id
      && pangolin_resource_access_token.healthcheck["demo_planning"].resource_id == pangolin_resource.website["demo_planning"].id
      && pangolin_resource_access_token.healthcheck["flip_planning"].token != pangolin_resource_access_token.healthcheck["demo_planning"].token
    )
    error_message = "Chaque environnement doit avoir son propre jeton d'accès, rattaché à sa propre ressource."
  }

  assert {
    condition = (
      jsondecode(uptimekuma_monitor_http_keyword.healthcheck["flip_planning"].headers)["P-Access-Token-Id"] == "tok-flip-planning"
      && jsondecode(uptimekuma_monitor_http_keyword.healthcheck["flip_planning"].headers)["P-Access-Token"] == "jeton-flip-planning"
      && jsondecode(uptimekuma_monitor_http_keyword.healthcheck["demo_planning"].headers)["P-Access-Token-Id"] == "tok-demo-planning"
      && jsondecode(uptimekuma_monitor_http_keyword.healthcheck["demo_planning"].headers)["P-Access-Token"] == "jeton-demo-planning"
    )
    error_message = "Chaque healthcheck doit s'authentifier avec le jeton de SON environnement."
  }

  assert {
    condition = (
      jsondecode(output.flip_planning_access_token).token == "jeton-flip-planning"
      && jsondecode(output.demo_planning_access_token).token == "jeton-demo-planning"
    )
    error_message = "Les sorties *_access_token doivent exposer le jeton de leur propre environnement."
  }

  # Les cibles de Flip Planning (production et démos) sont sur le site flip.
  # Leur rattachement à la ressource, lui, est l'expression même de
  # websites.tf : le recalculer ici ne prouverait rien ; les rôles, distincts
  # par environnement, sont tenus par one_role_per_app_slug.
  assert {
    condition = alltrue([
      for key, t in pangolin_target.website :
      t.site_id == (local.website_targets[key].website == "demo_planning" ? pangolin_site.demo_planning.id : pangolin_site.flip.id)
      if contains(["flip_planning", "demo_planning"], local.website_targets[key].website)
    ])
    error_message = "Une cible de Flip Planning n'est pas sur le site flip, ou une cible de la démo pas sur le site demo-planning."
  }

  # Guestroll tourne sur le VPS de la démo (ADR 0039) : sa cible suit, sinon
  # Pangolin chercherait le conteneur sur un Newt qui ne le voit pas.
  assert {
    condition     = pangolin_target.website["guestroll"].site_id == pangolin_site.demo_planning.id && pangolin_target.website["guestroll"].ip == "guestroll"
    error_message = "La cible de Guestroll doit rester sur le site demo-planning, vers le conteneur guestroll."
  }

  assert {
    condition = (
      toset([
        pangolin_target.website["flip_planning"].ip,
        pangolin_target.website["flip_planning_mailpit"].ip,
        pangolin_target.website["flip_planning_assets"].ip,
        pangolin_target.website["flip_planning_keycloak"].ip,
        ]) == toset([
        "flip-planning", "flip-planning-mailpit", "flip-planning-assets", "flip-planning-keycloak",
      ])
      && toset([
        pangolin_target.website["demo_planning"].ip,
        pangolin_target.website["demo_planning_assets"].ip,
        ]) == toset([
        # demo-planning-proxy: the visitor cap in front of the demo's app.
        "demo-planning-proxy", "demo-planning-assets",
      ])
    )
    error_message = "Une cible vise un conteneur de l'autre instance : les noms doivent suivre flip_planning_container_prefix de chaque environnement."
  }
}

# Rangement et alerting des moniteurs : chaque sauvegarde dans le dossier
# Backup avec une fenêtre de 26 h sans essai (sauvegarde quotidienne, plus
# l'heure du changement d'heure d'octobre, plus une heure de marge ; un
# « down » poussé alerte aussitôt), chaque healthcheck dans Self-hosted, et
# tous reliés à ntfy, l'essentiel aussi à Telegram (un moniteur sans
# notification ne prévient personne, comme gramps et scanopy en 503 pendant des heures). Tout moniteur
# de sauvegarde est actif.
run "monitors_are_filed_and_alert" {
  command = apply

  # Les moniteurs de sauvegarde sont les instances de
  # uptimekuma_monitor_push.backup (entrées `backup = true` de local.websites),
  # plus ceux de Pangolin, de Jellyfin et des médias (NAS) ; leur liste est tenue par
  # .github/restore-test/apps.json, plus bas. « Sauvegarde vzdump » (contrôle
  # quotidien des archives du NAS, backup_vzdump.tf) suit la même règle sans
  # être un dépôt Borg : il n'est pas dans apps.json.
  assert {
    condition = alltrue([
      for m in concat(values(uptimekuma_monitor_push.backup), [uptimekuma_monitor_push.backup_pangolin, uptimekuma_monitor_push.backup_pocket_id, uptimekuma_monitor_push.backup_jellyfin, uptimekuma_monitor_push.backup_media, uptimekuma_monitor_push.backup_git_mirror, uptimekuma_monitor_push.backup_pve_config, uptimekuma_monitor_push.backup_vzdump]) :
      m.parent == uptimekuma_monitor_group.backups.id
      && m.interval == 26 * 3600
      && m.max_retries == 0
      && toset(m.notification_ids) == toset(local.alert_notification_ids)
    ])
    error_message = "Chaque moniteur de sauvegarde doit être dans le dossier Backup, à 26 h (le changement d'heure d'octobre espace deux sauvegardes de 25 h, plus une heure de marge), sans essai (max_retries = 0 : un échec poussé alerte aussitôt) et notifié sur Telegram et ntfy."
  }

  # FolderSync (téléphone, hors du dépôt) pousse une fois par jour : sans
  # essai, il alerte au bout de 26 h comme les sauvegardes (changement
  # d'heure compris), pas de quatre jours (3 essais d'un jour, le défaut du
  # provider).
  assert {
    condition = (
      uptimekuma_monitor_push.foldersync.parent == uptimekuma_monitor_group.backups.id
      && uptimekuma_monitor_push.foldersync.interval == 26 * 3600
      && uptimekuma_monitor_push.foldersync.max_retries == 0
      && toset(uptimekuma_monitor_push.foldersync.notification_ids) == toset(local.alert_notification_ids)
    )
    error_message = "FolderSync : dossier Backup, fenêtre de 26 h comme les sauvegardes, sans essai, notifié sur Telegram et ntfy."
  }

  # Actif tant que l'app tourne : une app en pause (enabled = false) n'a plus
  # de configuration borgmatic, donc plus de push à attendre.
  assert {
    condition = uptimekuma_monitor_push.backup_pangolin.active == true && alltrue([
      for key, m in uptimekuma_monitor_push.backup :
      m.active == pangolin_resource.website[key].enabled
    ])
    error_message = "Un moniteur de sauvegarde doit être actif exactement quand son app l'est (Pangolin toujours)."
  }

  # Test de restauration du 1er et du 15 (.github/workflows/restore-test.yaml,
  # restore_test_monitor.tf) : un seul moniteur, rangé avec les sauvegardes,
  # à 20 jours (17 au plus entre deux runs ; le provider plafonne à 24).
  assert {
    condition = (
      uptimekuma_monitor_push.restore_test.parent == uptimekuma_monitor_group.backups.id
      && uptimekuma_monitor_push.restore_test.interval == 20 * 86400
      && uptimekuma_monitor_push.restore_test.active == true
      && toset(uptimekuma_monitor_push.restore_test.notification_ids) == toset(local.alert_notification_ids)
    )
    error_message = "Le moniteur Restore test doit être dans le dossier Backup, à 20 jours, actif et notifié sur Telegram et ntfy."
  }

  # Remplissage de la Storage Box, chaque lundi
  # (.github/workflows/storage-box-quota.yaml) : un run par semaine, plus un
  # jour de marge, sous le plafond de 24 jours du provider.
  assert {
    condition = (
      uptimekuma_monitor_push.storage_box_quota.parent == uptimekuma_monitor_group.backups.id
      && uptimekuma_monitor_push.storage_box_quota.interval > 7 * 86400
      && uptimekuma_monitor_push.storage_box_quota.interval < 24 * 86400
      && uptimekuma_monitor_push.storage_box_quota.active == true
      && toset(uptimekuma_monitor_push.storage_box_quota.notification_ids) == toset(local.alert_notification_ids)
      && strcontains(file("${path.module}/../../.github/workflows/storage-box-quota.yaml"), "- cron: \"0 6 * * 1\"")
    )
    error_message = "Le moniteur Storage Box doit être dans le dossier Backup, entre une semaine et 24 jours, actif et notifié sur Telegram et ntfy, et le workflow hebdomadaire."
  }

  # Échéances de rotation des secrets, chaque lundi
  # (.github/workflows/secrets-rotation.yaml) : un run par semaine, plus un
  # jour de marge, sous le plafond de 24 jours du provider.
  assert {
    condition = (
      uptimekuma_monitor_push.secrets_rotation.parent == uptimekuma_monitor_group.self_hosted.id
      && uptimekuma_monitor_push.secrets_rotation.interval > 7 * 86400
      && uptimekuma_monitor_push.secrets_rotation.interval < 24 * 86400
      && uptimekuma_monitor_push.secrets_rotation.active == true
      && toset(uptimekuma_monitor_push.secrets_rotation.notification_ids) == toset(local.app_notification_ids)
      && strcontains(file("${path.module}/../../.github/workflows/secrets-rotation.yaml"), "- cron: \"30 6 * * 1\"")
    )
    error_message = "Le moniteur Rotation des secrets doit être dans le dossier Self-hosted, entre une semaine et 24 jours, actif et notifié sur ntfy seul, et le workflow hebdomadaire."
  }

  # Le workflow teste les dépôts de .github/restore-test/apps.json : un par
  # moniteur de sauvegarde, Pangolin et Jellyfin compris. Une app ajoutée avec
  # `backup = true` doit y entrer, une app retirée en sortir.
  assert {
    condition     = sort(keys(jsondecode(file("${path.module}/../../.github/restore-test/apps.json")))) == sort(concat(keys(uptimekuma_monitor_push.backup), ["pangolin", "pocket_id", "jellyfin", "media", "git_mirror", "pve_config"]))
    error_message = ".github/restore-test/apps.json doit lister exactement les apps qui ont un moniteur Backup, Pangolin, Jellyfin, les médias et le miroir GitHub du NAS et la config Proxmox compris."
  }

  # Une app en pause n'écrit plus d'archive : le test planifié la saute
  # ("paused": true), exactement quand son moniteur de sauvegarde est en pause.
  assert {
    condition = sort([
      for key, app in jsondecode(file("${path.module}/../../.github/restore-test/apps.json")) : key if lookup(app, "paused", false)
      ]) == sort([
      for key, m in uptimekuma_monitor_push.backup : key if !m.active
    ])
    error_message = "\"paused\": true dans .github/restore-test/apps.json doit marquer exactement les apps dont le moniteur Backup est en pause."
  }

  # Chaque dépôt est sous backup/<hôte>/ : l'hôte doit avoir un sous-compte
  # (backup_storage_box_hosts, ansible/host_vars/backups).
  assert {
    condition = alltrue([
      for app in values(jsondecode(file("${path.module}/../../.github/restore-test/apps.json"))) :
      contains(yamldecode(file("${path.module}/../../ansible/host_vars/backups/variables.yaml")).backup_storage_box_hosts, app.host)
    ])
    error_message = "Chaque entrée de .github/restore-test/apps.json doit nommer un hôte de backup_storage_box_hosts."
  }


  assert {
    condition = (
      uptimekuma_monitor_push.cron_geoip.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_geoip.notification_ids) == toset(local.alert_notification_ids)
      && uptimekuma_monitor_push.cron_geoip.interval < 60 * 60 * 24 * 24
      && uptimekuma_monitor_push.cron_geoip.interval > 60 * 60 * 24 * 7
      && uptimekuma_monitor_push.cron_nas_cert.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_nas_cert.notification_ids) == toset(local.app_notification_ids)
    )
    error_message = "Les crons GeoIP et du certificat du NAS ne sont pas des sauvegardes : ils sont rangés avec les healthchecks ; GeoIP notifié sur Telegram et ntfy, le certificat du NAS sur ntfy seul."
  }

  # Le reset du bêtisier tourne une fois par jour (betisier-reset.timer) : une
  # nuit manquée passe, pas deux.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_betisier_reset.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_betisier_reset.notification_ids) == toset(local.app_notification_ids)
      && strcontains(file("${path.module}/../../ansible/roles/betisier/templates/betisier-reset.timer.j2"), "OnCalendar=daily")
      && uptimekuma_monitor_push.cron_betisier_reset.interval > 60 * 60 * 24 * 2
      && uptimekuma_monitor_push.cron_betisier_reset.interval < 60 * 60 * 24 * 3
    )
    error_message = "Reset Betisier : rangé avec les healthchecks, notifié sur ntfy seul, timer quotidien et intervalle de deux à trois jours."
  }

  # La démonstration d'Ardoise est remise à zéro chaque heure
  # (ardoise_demo_reset_schedule) : deux passages manqués passent, pas trois.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_demo_ardoise_reset.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_demo_ardoise_reset.notification_ids) == toset(local.app_notification_ids)
      && strcontains(file("${path.module}/../../ansible/roles/ardoise/defaults/main.yml"), "ardoise_demo_reset_schedule: hourly")
      && uptimekuma_monitor_push.cron_demo_ardoise_reset.interval > 60 * 60 * 3
      && uptimekuma_monitor_push.cron_demo_ardoise_reset.interval < 60 * 60 * 4
    )
    error_message = "Reset Demo Ardoise : rangé avec les healthchecks, notifié sur ntfy seul, timer horaire et intervalle de trois à quatre heures."
  }

  # Le NAS pousse une fois par jour (nas-proxy-cert-check.timer, rôle
  # nas_proxy) : l'intervalle laisse passer une journée manquée, pas deux. Le
  # seuil reste sous les 30 jours avant l'échéance où Traefik renouvelle, sinon
  # chaque certificat frais serait « down ».
  assert {
    condition = (
      can(regex("^\\*-\\*-\\* [0-9]{2}:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml")).nas_proxy_cert_check_schedule))
      && uptimekuma_monitor_push.cron_nas_cert.interval > 60 * 60 * 24 * 2
      && uptimekuma_monitor_push.cron_nas_cert.interval < 60 * 60 * 24 * 3
      && yamldecode(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml")).nas_proxy_cert_check_min_days < 30
    )
    error_message = "Certificats NAS : timer quotidien, intervalle de deux à trois jours, seuil sous les 30 jours du renouvellement de Traefik."
  }

  # La copie de kDrive (kdrive-sync.timer, rôle kdrive_sync) : une fois par
  # nuit, entre 03:00 et 07:00, hors des sauvegardes borg (01:00 sur les autres
  # hôtes, 02:30 sur le NAS lui-même) et avant le test de restauration ;
  # l'intervalle laisse passer une nuit manquée, pas deux, et la copie est
  # bornée sous la journée pour que le timer du lendemain reparte.
  assert {
    condition = (
      can(regex("^\\*-\\*-\\* 0[3-6]:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/kdrive_sync/defaults/main.yml")).kdrive_sync_schedule))
      && can(regex("^([1-9]|1[0-9]|2[0-3])h$", yamldecode(file("${path.module}/../../ansible/roles/kdrive_sync/defaults/main.yml")).kdrive_sync_timeout))
      && uptimekuma_monitor_push.cron_kdrive_sync.interval > 60 * 60 * 24 * 2
      && uptimekuma_monitor_push.cron_kdrive_sync.interval < 60 * 60 * 24 * 3
      && uptimekuma_monitor_push.cron_kdrive_sync.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_kdrive_sync.notification_ids) == toset(local.alert_notification_ids)
    )
    error_message = "kDrive vers NAS : timer quotidien entre 03:00 et 07:00, copie bornée sous 24 h, intervalle de deux à trois jours, rangé avec les healthchecks et notifié sur Telegram et ntfy."
  }

  # La copie froide (media-cold.timer, rôle media_cold) : une fois par nuit,
  # entre 05:00 et 06:59, après les sauvegardes borg (02:30 sur le NAS), le
  # miroir GitHub (01:30) et la copie de kDrive (04:00), avant le test de
  # restauration ; bornée sous la journée pour que le timer du lendemain
  # reparte, intervalle de deux à trois jours (une nuit manquée passe, pas
  # deux), timer coupé tant que le premier envoi n'est pas fait à la main.
  assert {
    condition = (
      can(regex("^\\*-\\*-\\* 0[5-6]:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/media_cold/defaults/main.yml")).media_cold_schedule))
      && can(regex("^([1-9]|1[0-9]|2[0-3])h$", yamldecode(file("${path.module}/../../ansible/roles/media_cold/defaults/main.yml")).media_cold_timeout))
      && yamldecode(file("${path.module}/../../ansible/roles/media_cold/defaults/main.yml")).media_cold_timer_enabled == false
      && uptimekuma_monitor_push.cron_media_cold.interval > 60 * 60 * 24 * 2
      && uptimekuma_monitor_push.cron_media_cold.interval < 60 * 60 * 24 * 3
      && uptimekuma_monitor_push.cron_media_cold.max_retries == local.push_down_max_retries
      && uptimekuma_monitor_push.cron_media_cold.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_media_cold.notification_ids) == toset(local.alert_notification_ids)
    )
    error_message = "Films et séries vers OVH : timer quotidien entre 05:00 et 06:59 (coupé par défaut), envoi borné sous 24 h, intervalle de deux à trois jours, down poussé avec sa raison (max_retries), rangé avec les healthchecks et notifié."
  }

  # Santé des applis du NAS (nas-health-check.timer, rôle nas_proxy) : UN
  # moniteur pour toutes les entrées de nas_proxy_health_checks (retirer une
  # appli ne touche plus Tofu) ; fenêtre de deux périodes du timer, un essai
  # d'une période ; nas.yml lui donne son URL push.
  assert {
    condition = (
      uptimekuma_monitor_push.health_nas.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.health_nas.notification_ids) == toset(local.app_notification_ids)
      && uptimekuma_monitor_push.health_nas.active == true
      && uptimekuma_monitor_push.health_nas.upside_down == false
      && uptimekuma_monitor_push.health_nas.max_retries == 1
      && uptimekuma_monitor_push.health_nas.interval == 2 * 60 * tonumber(regex("^\\*:0/([0-9]+)$", yamldecode(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml")).nas_proxy_health_check_schedule)[0])
      && uptimekuma_monitor_push.health_nas.retry_interval == uptimekuma_monitor_push.health_nas.interval / 2
      && strcontains(file("${path.module}/../../ansible/nas.yml"), "nas_proxy_healthcheck_url: \"{{ terraform_outputs.uptime_health_nas_url.value | default('') }}\"")
    )
    error_message = "Santé des applis du NAS : un seul moniteur, rangé avec les healthchecks, ntfy seul, fenêtre de deux périodes de nas_proxy_health_check_schedule (*:0/N), un essai d'une période ; nas.yml lit uptime_health_nas_url dans nas_proxy_healthcheck_url."
  }

  # Le vérificateur de mises à jour (rôle update_notify) passe une fois par
  # semaine sur chaque hôte Debian : l'intervalle laisse passer une semaine
  # manquée, pas deux, sous le plafond de 24 jours d'Uptime Kuma. Chaque
  # playbook joue le rôle et lui donne le moniteur de SON hôte.
  assert {
    condition = (
      can(regex("^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \\*-\\*-\\* [0-9]{2}:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/update_notify/defaults/main.yml")).update_notify_schedule))
      && toset(keys(local.update_check_hosts)) == toset(["docker", "flip", "lxc", "pangolin", "pi", "pve"])
      && alltrue([
        for host, playbook in {
          pve      = "pve.yml"
          docker   = "docker.yml"
          pi       = "pi.yml"
          flip     = "flip.yml"
          pangolin = "pangolin.yaml"
          lxc      = "lxc.yml"
        } :
        uptimekuma_monitor_push.cron_updates[host].interval > 60 * 60 * 24 * 14
        && uptimekuma_monitor_push.cron_updates[host].interval < 60 * 60 * 24 * 24
        && uptimekuma_monitor_push.cron_updates[host].parent == uptimekuma_monitor_group.self_hosted.id
        && toset(uptimekuma_monitor_push.cron_updates[host].notification_ids) == toset(local.app_notification_ids)
        && strcontains(file("${path.module}/../../ansible/${playbook}"), "update_notify_healthcheck_url: \"{{ terraform_outputs.uptime_cron_${host}_updates_url.value | default('') }}\"")
        && strcontains(file("${path.module}/../../ansible/${playbook}"), "- role: update_notify\n")
      ])
    )
    error_message = "Mises à jour (update_notify) : timer hebdomadaire ; un moniteur par hôte (pve, docker, pi, flip, pangolin, lxc), rangé avec les healthchecks, ntfy seul, intervalle de deux semaines à 24 jours ; le playbook de l'hôte joue le rôle et lui donne son URL push."
  }

  # Le vérificateur S.M.A.R.T. (rôle smart_check) passe une fois par semaine
  # sur pve, le Pi et le NAS : même fenêtre que celui des mises à jour. Chaque
  # playbook joue le rôle et lui donne le moniteur de SON hôte.
  assert {
    condition = (
      can(regex("^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \\*-\\*-\\* [0-9]{2}:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/smart_check/defaults/main.yml")).smart_check_schedule))
      && toset(keys(local.smart_check_hosts)) == toset(["nas", "pi", "pve"])
      && alltrue([
        for host, playbook in {
          pve = "pve.yml"
          pi  = "pi.yml"
          nas = "nas.yml"
        } :
        uptimekuma_monitor_push.cron_smart[host].interval > 60 * 60 * 24 * 14
        && uptimekuma_monitor_push.cron_smart[host].interval < 60 * 60 * 24 * 24
        && uptimekuma_monitor_push.cron_smart[host].parent == uptimekuma_monitor_group.self_hosted.id
        && toset(uptimekuma_monitor_push.cron_smart[host].notification_ids) == toset(local.app_notification_ids)
        && strcontains(file("${path.module}/../../ansible/${playbook}"), "smart_check_healthcheck_url: \"{{ terraform_outputs.uptime_cron_${host}_smart_url.value | default('') }}\"")
        && strcontains(file("${path.module}/../../ansible/${playbook}"), "- role: smart_check\n")
      ])
    )
    error_message = "S.M.A.R.T. (smart_check) : timer hebdomadaire ; un moniteur par hôte (pve, pi, nas), rangé avec les healthchecks, ntfy seul, intervalle de deux semaines à 24 jours ; le playbook de l'hôte joue le rôle et lui donne son URL push."
  }

  # Le contrôle du thin pool (rôle thin_pool_check) pousse toutes les 6 heures
  # depuis pve : un jour de fenêtre, un down page tout de suite, et pve.yml
  # joue le rôle avec l'URL du moniteur.
  assert {
    condition = (
      can(regex("^\\*-\\*-\\* [0-9]{2}/6:[0-9]{2}:[0-9]{2}$", yamldecode(file("${path.module}/../../ansible/roles/thin_pool_check/defaults/main.yml")).thin_pool_check_schedule))
      # Un passage pendant le vzdump de 21:00 (tofu/proxmox/backup.tf), quand le
      # fleecing remplit le pool : l'heure de départ est congrue à 21 modulo 6.
      && (21 - tonumber(regex("^\\*-\\*-\\* ([0-9]{2})/6:", yamldecode(file("${path.module}/../../ansible/roles/thin_pool_check/defaults/main.yml")).thin_pool_check_schedule)[0])) % 6 == 0
      && uptimekuma_monitor_push.cron_thin_pool.interval == 60 * 60 * 24
      && uptimekuma_monitor_push.cron_thin_pool.max_retries == 0
      && uptimekuma_monitor_push.cron_thin_pool.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_thin_pool.notification_ids) == toset(local.app_notification_ids)
      && strcontains(file("${path.module}/../../ansible/pve.yml"), "thin_pool_check_healthcheck_url: \"{{ terraform_outputs.uptime_cron_pve_thin_pool_url.value | default('') }}\"")
      && strcontains(file("${path.module}/../../ansible/pve.yml"), "- role: thin_pool_check\n")
    )
    error_message = "Thin pool (thin_pool_check) : timer toutes les 6 heures ; un moniteur push d'un jour qui page tout de suite, rangé avec les healthchecks, ntfy seul ; pve.yml joue le rôle et lui donne son URL push."
  }

  # Blocky (rôle blocky) : chaque hôte pousse toutes les 5 minutes
  # (blocky-check.timer) ; l'intervalle laisse passer deux vérifications
  # manquées, pas trois. ntfy seul, comme les applis.
  assert {
    condition = alltrue([
      for m in values(uptimekuma_monitor_push.cron_dns) :
      m.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(m.notification_ids) == toset(local.app_notification_ids)
      && m.interval == 3 * 60 * tonumber(regex("^\\*:0/([0-9]+)$", yamldecode(file("${path.module}/../../ansible/roles/blocky/defaults/main.yml")).blocky_check_schedule)[0])
    ])
    error_message = "Moniteurs DNS : rangés avec les healthchecks, ntfy seul, intervalle de trois périodes de blocky_check_schedule (*:0/N)."
  }

  # Clé de CI (rôle ci_key_audit) : la VM docker pousse toutes les N minutes ;
  # deux passages manqués passent, pas trois. Sans max_retries : un down poussé
  # (connexion hors run) notifie tout de suite, Telegram compris. docker.yml lit
  # la sortie dans l'entrée du rôle.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_ci_key_audit.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_ci_key_audit.notification_ids) == toset(local.alert_notification_ids)
      && uptimekuma_monitor_push.cron_ci_key_audit.active == true
      && uptimekuma_monitor_push.cron_ci_key_audit.max_retries == 0
      && uptimekuma_monitor_push.cron_ci_key_audit.interval == 3 * 60 * tonumber(regex("^\\*:0/([0-9]+)$", yamldecode(file("${path.module}/../../ansible/roles/ci_key_audit/defaults/main.yml")).ci_key_audit_schedule)[0])
      && strcontains(file("${path.module}/../../ansible/docker.yml"), "terraform_outputs.uptime_cron_ci_key_audit_url.value")
    )
    error_message = "Clé de CI : rangé avec les healthchecks, Telegram et ntfy, actif, sans PENDING, intervalle de trois périodes de ci_key_audit_schedule (*:0/N), lu par docker.yml."
  }

  # Factures OVH (rôle papra) : un passage par jour, up même sans facture ;
  # un jour et demi sans push passe, pas davantage. Sans max_retries : un down
  # poussé notifie tout de suite. docker.yml lit la sortie dans l'entrée du rôle.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_papra_ovh.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_papra_ovh.notification_ids) == toset(local.app_notification_ids)
      && uptimekuma_monitor_push.cron_papra_ovh.active == true
      && uptimekuma_monitor_push.cron_papra_ovh.max_retries == 0
      && uptimekuma_monitor_push.cron_papra_ovh.interval == 36 * 60 * 60
      && strcontains(file("${path.module}/../../ansible/roles/papra/defaults/main.yml"), "papra_ovh_schedule: \"*-*-* 07:30:00\"")
      && strcontains(file("${path.module}/../../ansible/docker.yml"), "terraform_outputs.uptime_cron_papra_ovh_url.value")
    )
    error_message = "Factures OVH : rangé avec les healthchecks, ntfy seul, actif, sans PENDING, 36 h pour un passage quotidien, lu par docker.yml."
  }

  # Copie DAV (rôle dav_copy, temporaire) : la VM docker pousse toutes les heures
  # (dav_copy_schedule: hourly) ; deux passages manqués passent, pas trois. Sans
  # max_retries : un down poussé notifie tout de suite. docker.yml lit la sortie
  # dans l'entrée du rôle.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_dav_copy.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_dav_copy.notification_ids) == toset(local.app_notification_ids)
      && uptimekuma_monitor_push.cron_dav_copy.active == true
      && uptimekuma_monitor_push.cron_dav_copy.max_retries == 0
      && yamldecode(file("${path.module}/../../ansible/roles/dav_copy/defaults/main.yml")).dav_copy_schedule == "hourly"
      && uptimekuma_monitor_push.cron_dav_copy.interval == 3 * 60 * 60
      && strcontains(file("${path.module}/../../ansible/docker.yml"), "terraform_outputs.uptime_cron_dav_copy_url.value")
    )
    error_message = "Copie DAV : rangé avec les healthchecks, ntfy seul, actif, sans PENDING, intervalle de trois heures (dav_copy_schedule: hourly), lu par docker.yml."
  }

  # Alertes sur les journaux (rôle log_alerts) : la VM docker pousse toutes les N
  # minutes ; deux passages manqués passent, pas trois. Sans max_retries : le
  # moniteur ne tombe que sans battement (le contrôle est aveugle), les alertes
  # elles-mêmes passent par ntfy. docker.yml lit la sortie dans l'entrée du rôle.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_log_alerts.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_log_alerts.notification_ids) == toset(local.app_notification_ids)
      && uptimekuma_monitor_push.cron_log_alerts.active == true
      && uptimekuma_monitor_push.cron_log_alerts.max_retries == 0
      && uptimekuma_monitor_push.cron_log_alerts.interval == 3 * 60 * tonumber(regex("^\\*:0/([0-9]+)$", yamldecode(file("${path.module}/../../ansible/roles/log_alerts/defaults/main.yml")).log_alerts_schedule)[0])
      && strcontains(file("${path.module}/../../ansible/docker.yml"), "terraform_outputs.uptime_cron_log_alerts_url.value")
    )
    error_message = "Alertes sur les journaux : rangé avec les healthchecks, ntfy seul, actif, intervalle de trois périodes de log_alerts_schedule (*:0/N), lu par docker.yml."
  }

  # Abonnés ntfy (rôle ntfy) : la VM Pangolin pousse toutes les N minutes
  # (ntfy-subscribers-check.timer) ; l'intervalle laisse passer deux
  # vérifications manquées, pas trois, et la fenêtre relue couvre au moins
  # deux relevés « Server stats » (un par minute) ; elle peut dépasser
  # l'intervalle (8 h : un téléphone hors ligne une nuit n'alerte pas).
  # Telegram compris : ntfy, lui, ne joindrait plus les téléphones.
  assert {
    condition = (
      uptimekuma_monitor_push.cron_ntfy_subscribers.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(uptimekuma_monitor_push.cron_ntfy_subscribers.notification_ids) == toset(local.alert_notification_ids)
      && uptimekuma_monitor_push.cron_ntfy_subscribers.active == true
      && uptimekuma_monitor_push.cron_ntfy_subscribers.interval == 3 * 60 * tonumber(regex("^\\*:0/([0-9]+)$", yamldecode(file("${path.module}/../../ansible/roles/ntfy/defaults/main.yml")).ntfy_subscribers_check_schedule)[0])
      && yamldecode(file("${path.module}/../../ansible/roles/ntfy/defaults/main.yml")).ntfy_subscribers_check_window_minutes >= 2
    )
    error_message = "Abonnés ntfy : rangé avec les healthchecks, Telegram et ntfy, actif, intervalle de trois périodes de ntfy_subscribers_check_schedule (*:0/N), fenêtre d'au moins 2 minutes."
  }

  assert {
    condition = alltrue([
      for m in concat(values(uptimekuma_monitor_http_keyword.healthcheck), [uptimekuma_monitor_http.pangolin_dashboard, uptimekuma_monitor_http.pangolin_dashboard_legacy_api]) :
      m.parent == uptimekuma_monitor_group.self_hosted.id
      && toset(m.notification_ids) == toset(
        contains(["Healthcheck ntfy", "Dashboard Pangolin", "API Pangolin (ancien nom)"], m.name) ? local.alert_notification_ids : local.app_notification_ids
      )
    ])
    error_message = "Chaque healthcheck doit être dans le dossier Self-hosted et notifié sur ntfy ; Pangolin et ntfy lui-même sur Telegram aussi."
  }

  # Chaque healthcheck sonde le FQDN de SA ressource, suivi de son
  # monitor_path quand la racine ne répond pas 200 (POST seul, 404, 401,
  # redirection : voir le champ dans website_<app>.tf).
  assert {
    condition = alltrue([
      for key, m in uptimekuma_monitor_http_keyword.healthcheck :
      m.url == "https://${pangolin_resource.website[key].full_domain}${lookup(local.websites[key], "monitor_path", "")}"
    ])
    error_message = "Un healthcheck ne sonde pas https://<FQDN de sa ressource><monitor_path>."
  }

  # Telegram et ntfy, l'un ne passant pas par Pangolin, l'autre si : plus
  # de canal e-mail (supprimé le 2026-10-29).
  assert {
    condition = (
      toset(local.alert_notification_ids) == toset([uptimekuma_notification_telegram.supervision.id, uptimekuma_notification_ntfy.ntfy.id])
      && length(distinct(local.alert_notification_ids)) == 2
      && local.app_notification_ids == [uptimekuma_notification_ntfy.ntfy.id]
    )
    error_message = "L'essentiel alerte sur Telegram et ntfy (local.alert_notification_ids), le reste sur ntfy (local.app_notification_ids)."
  }

  # Les moniteurs de l'essentiel qu'aucune assertion ci-dessus ne couvre.
  assert {
    condition = alltrue([
      for ids in concat(
        [for m in values(uptimekuma_monitor_http.private_cert) : m.notification_ids],
        [
          uptimekuma_monitor_http.pocket_id.notification_ids,
          uptimekuma_monitor_push.cron_git_mirror.notification_ids,
          uptimekuma_monitor_push.cron_vzdump_restore_test.notification_ids,
        ],
      ) : toset(ids) == toset(local.alert_notification_ids)
    ])
    error_message = "Pocket ID, les certificats privés, le miroir GitHub et le test de restauration vzdump alertent sur Telegram et ntfy."
  }

  # Les moniteurs externes (external_monitors.tf) alertent comme les applis.
  assert {
    condition = alltrue([
      for m in [
        uptimekuma_monitor_http.actualbudget,
        uptimekuma_monitor_http.redirect,
        uptimekuma_monitor_http.blog,
        uptimekuma_monitor_http.blog_apex,
        uptimekuma_monitor_http.ref,
        uptimekuma_monitor_http.planning_site,
        uptimekuma_monitor_http.ardoise_site,
        uptimekuma_monitor_http.kdvc_site,
        uptimekuma_monitor_http.agent_ready_cloudflare,
        uptimekuma_monitor_http.kdrive,
        uptimekuma_monitor_http.simplelogin,
        uptimekuma_monitor_http.ustalence_tt,
      ] : toset(m.notification_ids) == toset(local.app_notification_ids)
    ])
    error_message = "Chaque moniteur externe alerte sur ntfy seul."
  }
}

# Certificats par nom des trois ressources privées (private_resources.tf) :
# surveillés à l'expiration, faute de joker qui les couvre.
run "private_resource_certificates_are_monitored" {
  command = plan

  assert {
    condition = (
      uptimekuma_monitor_http.private_cert["printer"].url == "https://print.sylvain.cloud"
      && uptimekuma_monitor_http.private_cert["app_proxy"].url == "https://bbox-internal.sylvain.cloud"
      && uptimekuma_monitor_http.private_cert["nas_web"].url == "https://nas-internal.sylvain.cloud"
      && alltrue([for m in values(uptimekuma_monitor_http.private_cert) : m.expiry_notification == true])
    )
    error_message = "Les certificats de print, bbox-internal et nas-internal doivent avoir un moniteur HTTP avec expiry_notification."
  }
}

# Un « down » poussé par un contrôle hebdomadaire ou bimensuel alerte tout de
# suite (uptime_globals.tf, push_down_max_retries) : avec des retries, il ne
# rend le moniteur que PENDING, et rien ne le revérifie avant la fin de sa
# fenêtre (jusqu'à 20 jours). Chaque contrôle nommé ici pousse bien un
# « down » ; s'il cessait, la règle serait à revoir.
run "pushed_down_pages_at_once" {
  command = plan

  assert {
    condition = alltrue([
      for m in concat(values(uptimekuma_monitor_push.cron_updates), values(uptimekuma_monitor_push.cron_smart), [
        uptimekuma_monitor_push.cron_vzdump_restore_test,
        uptimekuma_monitor_push.restore_test,
        uptimekuma_monitor_push.secrets_rotation,
        uptimekuma_monitor_push.storage_box_quota,
      ]) : m.max_retries == 0 && m.interval >= 7 * 86400
    ])
    error_message = "Les moniteurs des contrôles hebdomadaires et bimensuels qui poussent « down » (mises à jour, tests de restauration, rotation des secrets, Storage Box) doivent avoir max_retries = 0 et une fenêtre d'au moins 7 jours (sinon, revoir la règle)."
  }

  # Les contrôles quotidiens du NAS poussent aussi « down » (raison du rsync,
  # certificat sous le seuil) : même règle, fenêtre de deux jours.
  assert {
    condition = alltrue([
      for m in [uptimekuma_monitor_push.cron_kdrive_sync, uptimekuma_monitor_push.cron_git_mirror, uptimekuma_monitor_push.cron_nas_cert] :
      m.max_retries == local.push_down_max_retries
    ])
    error_message = "« kDrive vers NAS », « Miroir GitHub » et « Certificats NAS » poussent « down » : max_retries = local.push_down_max_retries, sinon un échec n'alerte qu'à la fin de la fenêtre de 49 h."
  }

  # Chemins écrits en entier, pas `${f}` : select_tests.py ne relie un fichier
  # à ce module que par un chemin littéral, et une modification d'un de ces
  # contrôles doit relancer ce test dans sa PR.
  assert {
    condition = alltrue([
      strcontains(file("${path.module}/../../ansible/roles/update_notify/files/update_notify.py"), "\"down\""),
      strcontains(file("${path.module}/../../ansible/roles/vzdump_restore_test/files/vzdump_restore_test.py"), "\"down\""),
      strcontains(file("${path.module}/../../.github/scripts/check_secret_rotation.py"), "\"down\""),
      strcontains(file("${path.module}/../../.github/scripts/storage_box_quota.py"), "\"down\""),
      strcontains(file("${path.module}/../../.github/workflows/restore-test.yaml"), "status=down"),
    ])
    error_message = "Un des contrôles ne pousse plus « down » : revoir push_down_max_retries (uptime_globals.tf)."
  }
}

# Alerte de connexion SSH (issue #451, ssh_login_monitors.tf) : un moniteur
# push inversé par hôte, notifié sur Telegram, et une URL par hôte lue par
# 00-setup.yaml sous la clé inventory_hostname. Un hôte renommé d'un côté et
# pas de l'autre donnerait une URL vide : le rôle ne poserait rien, en silence
# hormis un avertissement.
run "ssh_login_monitors_alert_on_every_login" {
  command = apply

  # Inversé : un push le fait passer DOWN (la notification), 60 s sans push le
  # ramènent UP. Non inversé, chaque hôte serait DOWN en permanence faute de
  # battement. max_retries = 0 : pas de PENDING, la première connexion alerte.
  assert {
    condition = alltrue([
      for m in values(uptimekuma_monitor_push.ssh_login) :
      m.upside_down == true
      && m.interval == 60
      && m.retry_interval == 60
      && m.max_retries == 0
      && m.resend_interval == 0
      && m.active == true
      && m.parent == uptimekuma_monitor_group.ssh_logins.id
    ])
    error_message = "Chaque moniteur SSH doit être inversé, sur 60 s, sans retry ni renvoi, actif, dans le dossier Connexions SSH."
  }

  # Telegram seul (notifications.tf) : une alerte de connexion doit arriver
  # tout de suite, sans passer par ntfy.
  assert {
    condition = alltrue([
      for m in values(uptimekuma_monitor_push.ssh_login) :
      toset(m.notification_ids) == toset([uptimekuma_notification_telegram.supervision.id])
    ])
    error_message = "Les moniteurs SSH notifient la notification Telegram, et elle seule."
  }

  # Ni canal par défaut ni rattachement en masse ; le chat vient de la clé
  # SOPS.
  assert {
    condition = (
      uptimekuma_notification_telegram.supervision.is_default == false
      && uptimekuma_notification_telegram.supervision.apply_existing == false
      && uptimekuma_notification_telegram.supervision.chat_id == "-100123456789"
    )
    error_message = "La notification Telegram n'est ni par défaut ni rattachée en masse, et lit son chat dans uptimekuma_telegram_chat_id."
  }

  assert {
    condition = output.uptime_ssh_login_urls == {
      "demo-planning" = "https://uptime.example.test/api/push/push-ssh-demo-planning"
      docker          = "https://uptime.example.test/api/push/push-ssh-docker"
      flip            = "https://uptime.example.test/api/push/push-ssh-flip"
      "newt-lxc"      = "https://uptime.example.test/api/push/push-ssh-newt-lxc"
      pangolin        = "https://uptime.example.test/api/push/push-ssh-pangolin"
      pi              = "https://uptime.example.test/api/push/push-ssh-pi"
      pve             = "https://uptime.example.test/api/push/push-ssh-pve"
    }
    error_message = "uptime_ssh_login_urls doit donner à chaque hôte l'URL de SON moniteur push."
  }

  # Contrat Tofu <-> Ansible : 00-setup.yaml lit la sortie sous la clé
  # inventory_hostname et applique le rôle ssh_login_notify.
  assert {
    condition = (
      strcontains(file("${path.module}/../../ansible/00-setup.yaml"), "terraform_outputs.uptime_ssh_login_urls.value[inventory_hostname]")
      && strcontains(file("${path.module}/../../ansible/00-setup.yaml"), "role: ssh_login_notify")
      && strcontains(file("${path.module}/../../ansible/pve.yml"), "terraform_outputs.uptime_ssh_login_urls.value[inventory_hostname]")
      && strcontains(file("${path.module}/../../ansible/pve.yml"), "role: ssh_login_notify")
    )
    error_message = "00-setup.yaml et pve.yml (l'hôte Proxmox, exclu de 00-setup) doivent lire terraform_outputs.uptime_ssh_login_urls.value[inventory_hostname] et appliquer le rôle ssh_login_notify."
  }

  # Seul le setup de base tolère un state illisible (terraform_outputs = {}) :
  # ailleurs une URL vide passerait en silence (sauvegardes sans moniteur,
  # Newt sans identifiants).
  assert {
    condition = (
      strcontains(file("${path.module}/../../ansible/00-setup.yaml"), "pangolin_config_outputs_optional: true")
      && alltrue([
        for playbook in ["docker.yml", "flip.yml", "lxc.yml", "nas.yml", "pangolin.yaml", "pi.yml", "pve.yml"] :
        !strcontains(file("${path.module}/../../ansible/${playbook}"), "pangolin_config_outputs_optional")
      ])
    )
    error_message = "pangolin_config_outputs_optional: true dans 00-setup.yaml, et dans aucun autre playbook."
  }

  # Les clés sont des inventory_hostname : chacune a son dossier host_vars.
  assert {
    condition = alltrue([
      for host in local.ssh_login_hosts :
      length(fileset("${path.module}/../../ansible/host_vars/${host}", "*")) > 0
    ])
    error_message = "Chaque hôte de local.ssh_login_hosts doit être un hôte de l'inventaire (ansible/host_vars/<hôte>)."
  }
}

# Homepage montre un lien par application publique : l'output homepage_links
# est tiré de local.websites (website_homepage.tf), lu par docker.yml, et ses
# groupes doivent être ceux que le rôle homepage sait ranger.
run "homepage_links_cover_every_public_app" {
  command = plan

  # Toutes les entrées, sauf Homepage elle-même et Promptoramix (racine en
  # POST seulement) : une application publiée sans lien fait échouer le plan
  # (champ homepage lu sur chaque entrée), une entrée masquée l'est ici.
  assert {
    condition     = toset(keys(output.homepage_links)) == setsubtract(toset([for key, website in local.websites : key if lookup(website, "enabled", true)]), ["homepage", "promptoramix"])
    error_message = "homepage_links doit couvrir chaque entrée de local.websites, sauf Homepage et Promptoramix (homepage = null)."
  }

  assert {
    condition = alltrue([
      for key, link in output.homepage_links :
      startswith(link.href, "https://") && length(link.name) > 0 && length(link.group) > 0 && length(link.description) > 0
    ])
    error_message = "Chaque lien de Homepage porte un nom, un groupe, une description et une URL https."
  }

  assert {
    condition = (
      output.homepage_links["trek"].href == "https://travels.sylvain.cloud"
      && output.homepage_links["trek"].name == "TREK"
      && output.homepage_links["rss"].name == "FreshRSS"
    )
    error_message = "Le lien de Homepage vise le full_domain de la ressource, sous le nom de la ressource ou le titre de son champ homepage."
  }

  # Adresse interne (widgets, pastille siteMonitor du rôle homepage) : la
  # cible de Pangolin et sa sonde, pour les seules cibles de la VM docker,
  # que Homepage joint par leur nom sur newt. Vide pour le Pi, flip et les
  # applis sans SSO (Bêtisier, sur newt-public, hors de portée de Homepage).
  assert {
    condition = (
      output.homepage_links["trek"].internal_url == "http://trek:3000"
      && output.homepage_links["trek"].site_monitor == "http://trek:3000/api/health"
      && output.homepage_links["betisier"].internal_url == ""
      && output.homepage_links["betisier"].site_monitor == ""
      && output.homepage_links["immich"].internal_url == ""
      && output.homepage_links["immich"].site_monitor == ""
      && output.homepage_links["flip_planning"].site_monitor == ""
    )
    error_message = "internal_url/site_monitor de homepage_links : la cible de Pangolin (et sa sonde) sur la VM docker seulement, vides ailleurs."
  }

  assert {
    condition = alltrue([
      for key, link in output.homepage_links :
      (link.internal_url == "") == (link.site_monitor == "")
    ])
    error_message = "Un lien de Homepage porte internal_url et site_monitor ensemble, ou aucun des deux."
  }

  assert {
    condition     = output.homepage_pangolin_org == "homelab"
    error_message = "homepage_pangolin_org doit être l'organisation du fournisseur (pangolin_org_id)."
  }

  assert {
    condition     = strcontains(file("${path.module}/../../ansible/docker.yml"), "homepage_pangolin_org: \"{{ terraform_outputs.homepage_pangolin_org.value | default('') }}\"")
    error_message = "docker.yml doit lire homepage_pangolin_org de l'output du même nom."
  }

  # Un groupe inconnu du rôle s'afficherait quand même, après les autres : la
  # liste du rôle fixe l'ordre, une faute de frappe la contournerait.
  assert {
    condition = length(setsubtract(
      toset([for link in values(output.homepage_links) : link.group]),
      toset(yamldecode(file("${path.module}/../../ansible/roles/homepage/defaults/main.yml")).homepage_groups),
    )) == 0
    error_message = "Un groupe de homepage_links manque à homepage_groups (ansible/roles/homepage/defaults/main.yml)."
  }

  assert {
    condition     = strcontains(file("${path.module}/../../ansible/docker.yml"), "terraform_outputs.homepage_links.value | default({})")
    error_message = "docker.yml doit passer l'output homepage_links au rôle homepage (homepage_websites)."
  }
}

# ntfy : les topics ouverts à la publication sans SSO (local.ntfy_publish_topics)
# sont exactement ceux des producteurs du rôle (ntfy_publishers), et la
# notification Uptime Kuma publie sur le sien, avec son jeton, sans être
# encore branchée sur aucun moniteur (décision de Sylvain), jeton que
# docker.yml relit dans ce state.
run "ntfy_topics_match_the_role" {
  command = plan

  assert {
    condition = sort(local.ntfy_publish_topics) == sort([
      for publisher in yamldecode(file("${path.module}/../../ansible/roles/ntfy/defaults/main.yml")).ntfy_publishers :
      publisher.topic
    ])
    error_message = "local.ntfy_publish_topics (website_ntfy.tf) doit lister les topics de ntfy_publishers (ansible/roles/ntfy/defaults/main.yml)."
  }

  assert {
    condition = (
      uptimekuma_notification_ntfy.ntfy.server_url == "https://ntfy.sylvain.cloud"
      && uptimekuma_notification_ntfy.ntfy.topic == "uptime-kuma"
      && uptimekuma_notification_ntfy.ntfy.authentication_method == "accessToken"
      && uptimekuma_notification_ntfy.ntfy.priority == 2
      && uptimekuma_notification_ntfy.ntfy.priority_down == 5
      && uptimekuma_notification_ntfy.ntfy.is_default == false
      && uptimekuma_notification_ntfy.ntfy.apply_existing == false
      && contains(local.ntfy_publish_topics, uptimekuma_notification_ntfy.ntfy.topic)
    )
    error_message = "La notification ntfy d'Uptime Kuma doit publier sur ntfy.sylvain.cloud/uptime-kuma avec un jeton, sans s'imposer aux moniteurs, et ne sonner que pour une panne."
  }

  assert {
    condition = (
      nonsensitive(output.ntfy_uptime_kuma_token == uptimekuma_notification_ntfy.ntfy.access_token)
      && strcontains(file("${path.module}/../../ansible/pangolin.yaml"), "terraform_outputs.ntfy_uptime_kuma_token.value | default('')")
    )
    error_message = "pangolin.yaml doit lire le jeton uptime-kuma de ntfy dans la sortie ntfy_uptime_kuma_token, celui de la notification."
  }

  # « / » est ouvert sans SSO et répond 404 à un GET (web-root: /app) : le
  # lien Homepage mène à /app, le moniteur sonde la route de santé.
  assert {
    condition = (
      output.homepage_links["ntfy"].href == "https://${pangolin_resource.website["ntfy"].full_domain}/app"
      && local.websites["ntfy"].monitor_path == "/v1/health"
      && strcontains(file("${path.module}/../../ansible/roles/ntfy/templates/server.yml.j2"), "\nweb-root: /app\n")
    )
    error_message = "ntfy : le lien Homepage doit viser /app, le moniteur /v1/health, et server.yml garder web-root: /app."
  }
}

# Le widget Uptime Kuma de Homepage lit une page de statut publiée par son slug
# (homepage_uptimekuma_status_pages du rôle homepage) : chaque slug du rôle
# doit être celui d'une page déclarée ici, sinon le widget affiche une erreur.
# Aucune page de statut des sauvegardes (décision de Sylvain : rien de public
# sur elles). docker.yml lit l'URL d'Uptime Kuma de son output.
run "homepage_status_pages_match_the_role" {
  command = plan

  assert {
    condition = toset([
      for page in yamldecode(file("${path.module}/../../ansible/roles/homepage/defaults/main.yml")).homepage_uptimekuma_status_pages : page.slug
    ]) == toset([uptimekuma_status_page.site.slug])
    error_message = "homepage_uptimekuma_status_pages (rôle homepage) doit lister exactement le slug de la page de statut sylvain-dev."
  }

  # homepage_link_widgets (rôle homepage) pose le widget Beszel sur le lien de
  # clé beszel : renommer l'entrée le ferait disparaître sans un mot.
  assert {
    condition = (
      strcontains(file("${path.module}/../../ansible/roles/homepage/defaults/main.yml"), "{{ {'beszel': {'type': 'beszel'")
      && contains(keys(output.homepage_links), "beszel")
    )
    error_message = "Le widget Beszel de Homepage est posé sur le lien de clé beszel de homepage_links : l'entrée beszel de local.websites ne doit pas être renommée sans homepage_link_widgets."
  }

  assert {
    condition     = output.homepage_uptimekuma_url == "https://uptime.example.test"
    error_message = "homepage_uptimekuma_url doit être l'URL d'Uptime Kuma (UPTIMEKUMA_ENDPOINT), sans chemin."
  }

  assert {
    condition     = strcontains(file("${path.module}/../../ansible/docker.yml"), "homepage_uptimekuma_url: \"{{ terraform_outputs.homepage_uptimekuma_url.value | default('') }}\"")
    error_message = "docker.yml doit lire homepage_uptimekuma_url de l'output du même nom."
  }
}

run "app_roles_open_no_ssh" {
  command = plan

  assert {
    condition = alltrue([
      for role in concat(values(pangolin_role.apps), [pangolin_role.jellyfin, pangolin_role.mediamanager, pangolin_role.mediamanager_admin]) :
      role.allow_ssh == false && role.ssh_sudo_mode == "none" && role.require_device_approval == false
    ])
    error_message = "Aucun rôle d'app n'ouvre de session SSH : chacun déclare local.role_pins."
  }
}

run "hand_made_leftovers_stay_as_imported" {
  command = plan

  assert {
    condition = (
      pangolin_alert_rule.resource_toggle.event_type == "resource_toggle"
      && pangolin_alert_rule.resource_toggle.all_resources
      && length(pangolin_alert_rule.resource_toggle.user_ids) == 1
      && pangolin_alert_rule.resource_toggle.webhook_actions == null
    )
    error_message = "Ressource Alerts couvre toutes les ressources et prévient un seul compte, par courriel."
  }

  assert {
    condition     = pangolin_alert_rule.resource_toggle.cooldown_seconds == 300
    error_message = "Ressource Alerts garde son délai : sans lui (0 par défaut), un site hors ligne envoie un courriel par ressource."
  }

  assert {
    condition = (
      pangolin_site_resource.nas_web.destination_port == 9999
      && pangolin_site_resource.nas_web.subdomain == "nas-internal"
    )
    error_message = "00-NTF-nas doit rester l'accès au port 9999 du NAS sur nas-internal."
  }
}

run "pocket_id_stays_outside_the_sso_wall_and_maps_groups_to_roles" {
  command = plan

  # Le fournisseur d'identité sert le login du mur SSO : jamais une ressource
  # Pangolin (derrière le mur, personne ne pourrait s'y connecter). Son routeur
  # est dans le rôle pangolin (ADR 0030) ; le nom d'hôte est celui que ce
  # routeur et le provider lisent.
  assert {
    condition = (
      length([for website in local.websites : website.name if try(website.subdomain, "") == "id"]) == 0
      && local.pocket_id_issuer == "https://id.sylvain.cloud"
      && strcontains(file("${path.module}/../../ansible/host_vars/pangolin/variables.yaml"), "pocket_id_host: \"id.{{ pangolin_base_domain }}\"")
      && strcontains(file("${path.module}/../../ansible/roles/pangolin/templates/traefik_dynamic_config.yml.j2"), "Host(`{{ pangolin_idp_host }}`)")
    )
    error_message = "Pocket ID ne doit jamais être une entrée de local.websites : elle le mettrait derrière le mur SSO qu'il sert."
  }

  # Les rôles Pangolin d'un utilisateur Pocket ID viennent de ses groupes :
  # création automatique, expression qui ne garde que les noms de rôles
  # d'applis (jamais Admin ni Member), et un groupe Pocket ID par rôle Pangolin
  # déclaré, du même nom (un rôle sans groupe ne serait plus attribuable).
  assert {
    condition = (
      pangolin_idp.pocket_id.auto_provision == true
      && pangolin_idp.pocket_id.variant == "oidc"
      && pangolin_idp.pocket_id.identifier_path == "preferred_username"
      && contains(split(" ", pangolin_idp.pocket_id.scopes), "groups")
      && startswith(pangolin_idp_org.pocket_id.role_mapping, "groups[?contains(`")
      && endswith(pangolin_idp_org.pocket_id.role_mapping, "`, @)]")
      && toset(jsondecode(regex("`(.*)`", pangolin_idp_org.pocket_id.role_mapping)[0])) == toset(concat([for role in pangolin_role.apps : role.name], [pangolin_role.jellyfin.name, pangolin_role.mediamanager.name, pangolin_role.mediamanager_admin.name, pangolin_role.support.name]))
      && !contains(local.pocket_id_role_groups, "Admin")
      && !contains(local.pocket_id_role_groups, "Member")
      && pangolin_idp_org.pocket_id.org_id == "homelab"
      && pangolin_idp.pocket_id.client_id == pocketid_client.pangolin.client_id
    )
    error_message = "L'IdP Pocket ID doit créer ses utilisateurs et ne leur donner que des rôles d'applis, lus dans le claim groups (pocket_id.tf)."
  }

  assert {
    # Même ensemble de noms, aucun en double (un doublon que Pocket ID
    # refuserait à l'apply), et la liste des groupes propres aux applis
    # branchées est bien celle que le for_each exclut.
    condition = (
      toset(concat(
        [for group in pocketid_group.pangolin_role : group.name],
        [pocketid_group.homebox.name, pocketid_group.trek.name, pocketid_group.healthlog.name, pocketid_group.beszel.name, pocketid_group.dawarich.name],
      )) == toset(concat([for role in pangolin_role.apps : role.name], [pangolin_role.jellyfin.name, pangolin_role.mediamanager.name, pangolin_role.mediamanager_admin.name, pangolin_role.support.name]))
      && length(pocketid_group.pangolin_role) + 5 == length(pangolin_role.apps) + 4
      && toset([pocketid_group.homebox.name, pocketid_group.trek.name, pocketid_group.healthlog.name, pocketid_group.beszel.name, pocketid_group.dawarich.name]) == local.pocket_id_app_groups
    )
    error_message = "Chaque rôle Pangolin d'appli doit avoir son groupe Pocket ID du même nom, et inversement (local.pocket_id_role_groups, pocket_id.tf)."
  }

  # Chaque client a son logo, jamais servi par une appli derrière le mur.
  assert {
    condition = alltrue([
      for client in [pocketid_client.homebox, pocketid_client.pangolin, pocketid_client.trek, pocketid_client.healthlog, pocketid_client.beszel, pocketid_client.dawarich, pocketid_client.immich, pocketid_client.wishlist, pocketid_client.karakeep, pocketid_client.papra, pocketid_client.yamtrack, pocketid_client.openwebui, pocketid_client.mediamanager, pocketid_client.nextcloud, pocketid_client.proxmox, pocketid_client.victoria_logs, pocketid_client.rss, pocketid_client.wiki, pocketid_client.actual, pocketid_client.jellyfin, pocketid_client.mediamanager_tools, pocketid_client.holyarrs, pocketid_client.openpost, pocketid_client.flip_planning, pocketid_client.guestroll, pocketid_client.monica_crm] :
      startswith(coalesce(client.logo_url, "absent"), "https://") && !strcontains(coalesce(client.logo_url, "absent"), "sylvain.cloud")
    ])
    error_message = "Chaque pocketid_client doit avoir un logo_url hors des applis du homelab (pocket_id.tf)."
  }

  # Clients OIDC déclarés par l'API de Pocket ID : confidentiels, PKCE exigé
  # (Pangolin et Homebox l'envoient), Homebox réservé au groupe homebox.
  assert {
    condition = (
      pocketid_client.homebox.is_public == false
      && pocketid_client.homebox.pkce_enabled == true
      && contains(pocketid_client.homebox.callback_urls, "https://homebox.sylvain.cloud/api/v1/users/login/oidc/callback")
      && pocketid_group.homebox.name == "homebox"
      && pocketid_client.pangolin.is_public == false
      && pocketid_client.pangolin.pkce_enabled == true
      && contains(pocketid_client.pangolin.callback_urls, "https://hall.sylvain.cloud/auth/idp/${pangolin_idp.pocket_id.id}/oidc/callback")
      && contains(pocketid_client.pangolin.callback_urls, "https://pangolin.sylvain.cloud/auth/idp/${pangolin_idp.pocket_id.id}/oidc/callback")
      && strcontains(file("${path.module}/../../ansible/roles/homebox/defaults/main.yml"), "terraform_outputs.pocket_id_homebox_client_secret.value")
      # Ardoise, appli Android : client public (pas de secret dans un APK),
      # PKCE, retour par le schéma de l'appli, groupe ardoise seul ; le rôle
      # lit l'identifiant et l'émetteur dans les sorties.
      && pocketid_client.ardoise_android.is_public == true
      && pocketid_client.ardoise_android.pkce_enabled == true
      && pocketid_client.ardoise_android.callback_urls == tolist(["dev.sylvain.ardoise:/oidc"])
      && pocketid_client.ardoise_android.allowed_user_groups == toset([pocketid_group.pangolin_role["ardoise"].id])
      && strcontains(file("${path.module}/../../ansible/roles/ardoise/defaults/main.yml"), "terraform_outputs.pocket_id_ardoise_android_client_id.value")
      && pocketid_client.trek.is_public == false
      && pocketid_client.trek.pkce_enabled == true
      && contains(pocketid_client.trek.callback_urls, "https://travels.sylvain.cloud/api/auth/oidc/callback")
      && pocketid_group.trek_admin.name == "trek-admin"
      && pocketid_client.healthlog.pkce_enabled == true
      && pocketid_client.beszel.callback_urls == tolist(["https://monitoring.sylvain.cloud/api/oauth2-redirect"])
      && pocketid_client.beszel.pkce_enabled == true
      && pocketid_client.dawarich.callback_urls == tolist(["https://tracks.sylvain.cloud/users/auth/openid_connect/callback"])
      && pocketid_client.dawarich.pkce_enabled == true
      && strcontains(file("${path.module}/../../ansible/roles/homebox/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      && strcontains(file("${path.module}/../../ansible/roles/trek/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      && strcontains(file("${path.module}/../../ansible/roles/healthlog/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      && strcontains(file("${path.module}/../../ansible/roles/dawarich/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      && length(pocketid_client.dawarich.allowed_user_groups) == 1
      && strcontains(file("${path.module}/../../ansible/roles/dawarich/defaults/main.yml"), "terraform_outputs.pocket_id_dawarich_client_secret.value")
      && length(pocketid_client.beszel.allowed_user_groups) == 1
      && pocketid_client.healthlog.callback_urls == tolist(["https://sante.sylvain.cloud/api/auth/oidc/callback"])
      && strcontains(file("${path.module}/../../ansible/roles/healthlog/defaults/main.yml"), "terraform_outputs.pocket_id_healthlog_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/trek/defaults/main.yml"), "terraform_outputs.pocket_id_trek_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/trek/defaults/main.yml"), "trek_oidc_admin_value: trek-admin")
      # Immich, Wishlist, Karakeep : confidentiels, PKCE, réservés à leur
      # groupe (rôle Pangolin du même nom) ; immich-admin porte immich_role.
      && alltrue([for c in [pocketid_client.immich, pocketid_client.wishlist, pocketid_client.karakeep] : c.is_public == false && c.pkce_enabled == true])
      && contains(pocketid_client.immich.callback_urls, "app.immich:///oauth-callback")
      && contains(pocketid_client.immich.callback_urls, "https://photos.sylvain.cloud/auth/login")
      && contains(pocketid_client.immich.allowed_user_groups, pocketid_group.immich_admin.id)
      && pocketid_group.immich_admin.custom_claims == tomap({ immich_role = "admin" })
      && pocketid_client.wishlist.callback_urls == tolist(["https://cadeaux.sylvain.cloud/login"])
      && pocketid_client.karakeep.callback_urls == tolist(["https://keep.sylvain.cloud/api/auth/callback/custom"])
      && strcontains(file("${path.module}/../../ansible/roles/karakeep/defaults/main.yml"), "terraform_outputs.pocket_id_karakeep_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/karakeep/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      # Papra, Yamtrack, Open WebUI : PKCE ; MediaManager n'en envoie pas, et son groupe
      # est sa seule barrière (pas d'interrupteur d'inscription).
      && alltrue([for c in [pocketid_client.papra, pocketid_client.yamtrack, pocketid_client.openwebui, pocketid_client.mediamanager] : c.is_public == false && length(c.allowed_user_groups) == 1])
      && pocketid_client.papra.pkce_enabled == true
      && pocketid_client.yamtrack.pkce_enabled == true
      && pocketid_client.openwebui.pkce_enabled == true
      && pocketid_client.mediamanager.pkce_enabled == false
      && pocketid_client.papra.callback_urls == tolist(["https://papra.sylvain.cloud/api/auth/oauth2/callback/pocket-id"])
      && pocketid_client.yamtrack.callback_urls == tolist(["https://yamtrack.sylvain.cloud/accounts/oidc/pocket-id/login/callback/"])
      && contains(pocketid_client.openwebui.callback_urls, "https://openwebui.sylvain.cloud/oauth/oidc/callback")
      && contains(pocketid_client.openwebui.allowed_user_groups, pocketid_group.pangolin_role["openwebui"].id)
      && contains(pocketid_client.mediamanager.callback_urls, "https://mediamanager.sylvain.cloud/api/v1/auth/oauth/callback")
      && strcontains(file("${path.module}/../../ansible/roles/papra/defaults/main.yml"), "terraform_outputs.pocket_id_papra_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/yamtrack/defaults/main.yml"), "terraform_outputs.pocket_id_yamtrack_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/openwebui/defaults/main.yml"), "terraform_outputs.pocket_id_openwebui_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/openwebui/templates/env.j2"), "OAUTH_CODE_CHALLENGE_METHOD=S256")
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "terraform_outputs.pocket_id_mediamanager_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/papra/templates/env.j2"), "\"providerId\": \"pocket-id\"")
      && strcontains(file("${path.module}/../../ansible/roles/yamtrack/templates/env.j2"), "\"provider_id\": \"pocket-id\"")
      # Nextcloud : PKCE, groupe nextcloud ; Proxmox sans PKCE (proxmox-openid
      # ne l'envoie pas), ses deux groupes, rôles lus par pve_hardening.
      && pocketid_client.nextcloud.pkce_enabled == true
      && pocketid_client.nextcloud.is_public == false
      && contains(pocketid_client.nextcloud.callback_urls, "https://sylvain.cloud/apps/user_oidc/code")
      && strcontains(file("${path.module}/../../ansible/roles/nextcloud/defaults/main.yml"), "terraform_outputs.pocket_id_nextcloud_client_secret.value")
      && pocketid_client.proxmox.pkce_enabled == false
      && pocketid_client.proxmox.is_public == false
      && contains(pocketid_client.proxmox.allowed_user_groups, pocketid_group.proxmox_auditor.id)
      && pocketid_group.proxmox_admin.name == "proxmox-admin"
      && pocketid_group.proxmox_auditor.name == "proxmox-auditor"
      && strcontains(file("${path.module}/../../ansible/roles/pve_hardening/defaults/main.yml"), "terraform_outputs.pocket_id_proxmox_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/pve_hardening/defaults/main.yml"), "proxmox-admin: Administrator")
      # VictoriaLogs : SSO de vmauth (sans PKCE), groupe victoria-logs ;
      # Immich porte aussi le rappel de Power Tools (OAuth par Immich).
      && pocketid_client.victoria_logs.pkce_enabled == false
      && pocketid_client.victoria_logs.is_public == false
      && pocketid_client.victoria_logs.callback_urls == tolist(["https://logs.sylvain.cloud/_vmauth/sso/callback"])
      && strcontains(file("${path.module}/../../ansible/roles/victoria_logs/defaults/main.yml"), "terraform_outputs.pocket_id_victoria_logs_client_secret.value")
      && contains(pocketid_client.immich.callback_urls, "https://power-tools.sylvain.cloud/api/auth/oauth/callback")
      # FreshRSS : mod_auth_openidc sans PKCE, rappel /i/oidc/, groupe rss.
      && pocketid_client.rss.pkce_enabled == false
      && pocketid_client.rss.callback_urls == tolist(["https://rss.sylvain.cloud/i/oidc/"])
      && strcontains(file("${path.module}/../../ansible/roles/rss/defaults/main.yml"), "terraform_outputs.pocket_id_rss_client_secret.value")
      # BookStack (rôle wiki) et Actual Budget (PikaPods, groupe dédié).
      && pocketid_client.wiki.callback_urls == tolist(["https://wiki.sylvain.cloud/oidc/callback"])
      && strcontains(file("${path.module}/../../ansible/roles/wiki/defaults/main.yml"), "terraform_outputs.pocket_id_wiki_client_secret.value")
      && pocketid_client.actual.callback_urls == tolist(["https://budget.sylvain.cloud/openid/callback"])
      && contains(pocketid_client.actual.allowed_user_groups, pocketid_group.actual.id)
      # Jellyfin (greffon SSO-Auth) : rappel du fournisseur pocketid, groupe du
      # rôle foyer et jellyfin-admin, secret lu par le rôle.
      && pocketid_client.jellyfin.is_public == false
      && contains(pocketid_client.jellyfin.callback_urls, "https://media.sylvain.cloud/sso/OID/redirect/pocketid")
      && contains(pocketid_client.jellyfin.allowed_user_groups, pocketid_group.jellyfin_admin.id)
      && contains(pocketid_client.jellyfin.allowed_user_groups, pocketid_group.pangolin_role["jellyfin"].id)
      && pocketid_group.jellyfin_admin.name == "jellyfin-admin"
      && strcontains(file("${path.module}/../../ansible/roles/jellyfin/defaults/main.yml"), "terraform_outputs.pocket_id_jellyfin_client_secret.value")
      # Prowlarr et qBittorrent : oauth2-proxy du NAS, un client pour les deux
      # noms (443 et 8443), PKCE, groupe mediamanager-admin seul, secret lu par
      # nas_proxy ; son --allowed-group suit ce groupe.
      && pocketid_client.mediamanager_tools.is_public == false
      && pocketid_client.mediamanager_tools.pkce_enabled == true
      && pocketid_client.mediamanager_tools.client_id == "mediamanager-tools"
      && toset(pocketid_client.mediamanager_tools.callback_urls) == toset([
        "https://prowlarr.sylvain.cloud/oauth2/callback",
        "https://prowlarr.sylvain.cloud:8443/oauth2/callback",
        "https://qbittorrent.sylvain.cloud/oauth2/callback",
        "https://qbittorrent.sylvain.cloud:8443/oauth2/callback",
      ])
      && toset(pocketid_client.mediamanager_tools.allowed_user_groups) == toset([pocketid_group.pangolin_role["mediamanager-admin"].id])
      && pocketid_group.pangolin_role["mediamanager-admin"].name == "mediamanager-admin"
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "terraform_outputs.pocket_id_mediamanager_tools_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/nas_proxy/defaults/main.yml"), "\nnas_proxy_oauth2_group: mediamanager-admin\n")
      # HolyArrs : confidentiel, PKCE, même groupe, rappel que donne le compose.
      && pocketid_client.holyarrs.is_public == false
      && pocketid_client.holyarrs.pkce_enabled == true
      && pocketid_client.holyarrs.callback_urls == tolist(["https://holyarrs.sylvain.cloud/api/v1/auth/oidc/callback"])
      && toset(pocketid_client.holyarrs.allowed_user_groups) == toset([pocketid_group.pangolin_role["mediamanager-admin"].id])
      && strcontains(file("${path.module}/../../ansible/roles/mediamanager/defaults/main.yml"), "terraform_outputs.pocket_id_holyarrs_client_secret.value")
      # OpenPost : confidentiel, PKCE, réservé à son groupe ; rappel du
      # fournisseur d'instance, lu par le rôle.
      && pocketid_client.openpost.is_public == false
      && pocketid_client.openpost.pkce_enabled == true
      && pocketid_client.openpost.callback_urls == tolist(["https://posts.sylvain.cloud/api/v1/auth/oidc/instance/callback"])
      && toset(pocketid_client.openpost.allowed_user_groups) == toset([pocketid_group.pangolin_role["openpost"].id])
      && strcontains(file("${path.module}/../../ansible/roles/openpost/defaults/main.yml"), "terraform_outputs.pocket_id_openpost_client_secret.value")
      # Guestroll : confidentiel, PKCE, réservé à son groupe ; rappel sous
      # /api/admin (derrière le mur), lu par le rôle.
      && pocketid_client.guestroll.is_public == false
      && pocketid_client.guestroll.pkce_enabled == true
      && pocketid_client.guestroll.callback_urls == tolist(["https://guestroll.sylvain.cloud/api/admin/oidc/callback"])
      && toset(pocketid_client.guestroll.allowed_user_groups) == toset([pocketid_group.pangolin_role["guestroll"].id])
      && strcontains(file("${path.module}/../../ansible/roles/guestroll/defaults/main.yml"), "terraform_outputs.pocket_id_guestroll_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/guestroll/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      # Monica (crm.sylvain.cloud) : fournisseur OpenID Connect générique.
      && pocketid_client.monica_crm.is_public == false
      && pocketid_client.monica_crm.pkce_enabled == true
      && pocketid_client.monica_crm.callback_urls == tolist(["https://crm.sylvain.cloud/sso/openidconnect/callback"])
      && toset(pocketid_client.monica_crm.allowed_user_groups) == toset([pocketid_group.pangolin_role["monica-crm"].id])
      && strcontains(file("${path.module}/../../ansible/roles/monica_crm/defaults/main.yml"), "terraform_outputs.pocket_id_monica_crm_client_secret.value")
      && strcontains(file("${path.module}/../../ansible/roles/monica_crm/defaults/main.yml"), "terraform_outputs.pocket_id_issuer.value")
      # Flip Planning : IdP fédéré du realm Keycloak, rappel = son endpoint
      # broker (alias pocket-id), lu par tofu/keycloak_planning.
      && pocketid_client.flip_planning.is_public == false
      && pocketid_client.flip_planning.pkce_enabled == true
      && pocketid_client.flip_planning.callback_urls == tolist(["https://flip-planning.sylvain.cloud/auth/realms/planning/broker/pocket-id/endpoint"])
      && toset(pocketid_client.flip_planning.allowed_user_groups) == toset([pocketid_group.pangolin_role["flip-planning"].id])
      && strcontains(file("${path.module}/../keycloak_planning/identity_provider.tf"), "outputs.pocket_id_flip_planning_client_secret")
    )
    error_message = "Les clients OIDC Homebox, Pangolin, TREK, HealthLog, Beszel, Dawarich, Immich, Wishlist, Karakeep, Papra, Yamtrack, Open WebUI, MediaManager, Nextcloud, Proxmox, VictoriaLogs, Jellyfin, Prowlarr/qBittorrent, OpenPost, Flip Planning, Guestroll et Monica de Pocket ID (pocket_id.tf) doivent rester confidentiels, avec PKCE, leurs groupes déclarés, et lus par leur rôle (Beszel : saisi à la main dans PocketBase)."
  }
  # Tuiles vitrine : chaque appli du mur (rôle, lien Homepage, active) a un
  # client, réel ou vitrine, jamais les deux ; une vitrine est publique,
  # réservée au groupe de son rôle, sans secret, avec un logo hors homelab.
  assert {
    condition = alltrue([
      for key, website in local.websites :
      contains(keys(pocketid_client.launcher), key) != contains(local.pocket_id_oidc_roles, website.role)
      if try(website.role, null) != null && website.homepage != null && try(website.enabled, true)
      ]) && alltrue([
      for key, client in pocketid_client.launcher :
      client.is_public && length(client.allowed_user_groups) == 1
      && startswith(coalesce(client.logo_url, "absent"), "https://") && !strcontains(coalesce(client.logo_url, "absent"), "sylvain.cloud")
    ]) && contains(keys(pocketid_client.launcher), "pairdrop")
    error_message = "Chaque appli du mur doit avoir un client Pocket ID, réel ou vitrine (pocket_id_launchers, pocket_id.tf), une vitrine publique, sans secret, réservée à son groupe et avec un logo."
  }


  assert {
    condition = (
      uptimekuma_monitor_http.pocket_id.url == "https://id.sylvain.cloud/.well-known/openid-configuration"
      && uptimekuma_monitor_push.backup_pocket_id.name == "Backup Pocket ID"
    )
    error_message = "Les moniteurs de Pocket ID (découverte OIDC, sauvegarde) sont déclarés dans pocket_id.tf."
  }
}

run "org_domains_are_the_imported_wildcards" {
  command = plan

  assert {
    condition = (
      toset(keys(pangolin_domain.org)) == toset(["sylvain.cloud", "sylvain.dev"])
      && alltrue([for domain in pangolin_domain.org : domain.type == "wildcard"])
    )
    error_message = "Changer base_domain ou type recrée le domaine : sylvain.cloud et sylvain.dev restent en wildcard."
  }

  # Le résolveur doit exister dans le Traefik de Pangolin (rôle pangolin,
  # pangolin_wildcard_resolver) : un nom inconnu, et aucun certificat n'est commandé.
  assert {
    condition = alltrue([
      for domain in pangolin_domain.org :
      domain.prefer_wildcard_cert && domain.cert_resolver == "letsencrypt-dns"
    ])
    error_message = "Un joker par domaine (ADR 0031) : prefer_wildcard_cert et cert_resolver letsencrypt-dns, le résolveur DNS-01 du rôle pangolin."
  }
}

# Redirections de domaine (redirects.tf), autrefois dans le Traefik du rôle
# pangolin : sylvain.dev en permanente avec son chemin, le mémoire en
# temporaire vers le PDF quel que soit le chemin, l'ancien site d'aide de
# Neonova en temporaire vers /fiches/ du site d'outils.
run "domain_redirects_keep_their_behaviour" {
  command = plan

  assert {
    condition = (
      pangolin_redirect.domain["sylvain_dev_apex"].destination_host == "https://www.sylvain.dev"
      && pangolin_redirect.domain["sylvain_dev_apex"].permanent
      && pangolin_redirect.domain["sylvain_dev_apex"].rewrite_path_type == null
      && pangolin_redirect.domain["memoire_epsi"].destination_host == "https://github.com"
      && !pangolin_redirect.domain["memoire_epsi"].permanent
      && pangolin_redirect.domain["memoire_epsi"].rewrite_path_type == "exact"
      && endswith(pangolin_redirect.domain["memoire_epsi"].rewrite_path, ".pdf")
      && pangolin_redirect.domain["neonova_aide"].subdomain == "aide-neonova"
      && pangolin_redirect.domain["neonova_aide"].destination_host == "https://outils-neonova.sylvain.dev"
      && !pangolin_redirect.domain["neonova_aide"].permanent
      && pangolin_redirect.domain["neonova_aide"].path_match_type == "prefix"
      && pangolin_redirect.domain["neonova_aide"].match_path == "/"
      && pangolin_redirect.domain["neonova_aide"].rewrite_path_type == "prefix"
      && pangolin_redirect.domain["neonova_aide"].rewrite_path == "/fiches/"
      && pangolin_domain.memoire_epsi.base_domain == "memoire.epsi.sylvainmetayer.fr"
      && pangolin_domain.memoire_epsi.type == "wildcard"
      && alltrue([for r in pangolin_redirect.domain : r.enabled && r.ssl])
    )
    error_message = "Redirections de domaine : sylvain.dev en 301 vers www avec le chemin, le mémoire en 302 vers son PDF, aide-neonova en 302 vers /fiches/ des outils (/x devient /fiches/x), toutes actives en HTTPS."
  }
}

# Les motifs français du masquage, sur des exemples inventés.
run "ai_guardrail_patterns_match_french_formats" {
  command = plan

  assert {
    condition = alltrue([for c in [
      ["IBAN", "IBAN : FR76 3000 6000 0112 3456 7890 189 merci", "FR76 3000 6000 0112 3456 7890 189"],
      ["IBAN", "FR76\u00a03000\u00a06000\u00a00112\u00a03456\u00a07890\u00a0189", "FR76\u00a03000\u00a06000\u00a00112\u00a03456\u00a07890\u00a0189"],
      ["IBAN", "FR7630006000011234567890189.", "FR7630006000011234567890189"],
      ["IBAN", "LE TP12 AVEC DEUX MOTS, 3f2504e0-4f89-11d3-9a0c-0305e82c3301", ""],
      ["TELEPHONE", "au 06 12 34 56 78 ce soir", "06 12 34 56 78"],
      ["TELEPHONE", "06\u202f12\u202f34\u202f56\u202f78", "06\u202f12\u202f34\u202f56\u202f78"],
      ["TELEPHONE", "tel 0612345678.", " 0612345678"],
      ["TELEPHONE", "+33 (0)5 56 00 00 00", "+33 (0)5 56 00 00 00"],
      ["TELEPHONE", "05.56.00.00.00", "05.56.00.00.00"],
      ["TELEPHONE", "01.02.2027 08:30, 01 02 2027 08:30, 36.0612345678, 1798728396000", ""],
      ["NUMERO_SECU", "1 84 12 33 063 123 45", "1 84 12 33 063 123 45"],
      ["NUMERO_SECU", "2 84 12 2A 063 123 45", "2 84 12 2A 063 123 45"],
      ["NUMERO_SECU", "184123306312345", "184123306312345"],
      ["NUMERO_SECU", "1798728396000 1798728396000123 5.433333333333334 72.433333333333333", ""],
    ] : join("|", regexall(local.ai_guardrail_patterns[c[0]], c[1])) == c[2]])
    error_message = "Un motif de local.ai_guardrail_patterns (ai_gateway.tf) manque son format, ou attrape autre chose."
  }

  assert {
    condition     = pangolin_ai_guardrail.org["ia"].enabled && pangolin_ai_guardrail.org["ia"].secrets_action == "redact" && pangolin_resource.ai_gateway["ia"].allow_ai_translation
    error_message = "Le masquage de la passerelle IA ou la traduction des formats est éteint (ai_gateway.tf)."
  }
}

# Passerelle IA (ai_gateway.tf) : Anthropic et OpenRouter, modèles en liste
# d'autorisation, chaque clé limitée à la passerelle et plafonnée (tokens
# bloquants, dollars en suivi, 30 jours glissants), journal hors de Tofu.
run "ai_gateway_keys_are_scoped_and_capped" {
  command = apply

  assert {
    condition = (
      pangolin_resource.ai_gateway["ia"].mode == "inference"
      && pangolin_resource.ai_gateway["ia"].subdomain == "ia"
      && !contains(keys(local.managed_resources), pangolin_resource.ai_gateway["ia"].name)
      && contains(local.unruled_resources, pangolin_resource.ai_gateway["ia"].name)
      && toset(pangolin_resource.ai_gateway["ia"].ai_provider_ids) == toset([pangolin_ai_provider.anthropic["ia"].id, pangolin_ai_provider.openrouter["ia"].id, pangolin_ai_provider.infomaniak["ia"].id, pangolin_ai_provider.maison["ia"].id])
      && pangolin_ai_provider.anthropic["ia"].type == "anthropic"
      && pangolin_ai_provider.anthropic["ia"].upstream_url == "https://api.anthropic.com"
      && !contains(pangolin_ai_provider.anthropic["ia"].capabilities, "openai_chat")
      && alltrue([for m in pangolin_ai_model.anthropic : m.list_type == "allow" && m.enabled && m.provider_id == pangolin_ai_provider.anthropic["ia"].id])
      && pangolin_ai_provider.openrouter["ia"].type == "openRouter"
      && pangolin_ai_provider.openrouter["ia"].upstream_url == "https://openrouter.ai/api/v1"
      && length(pangolin_ai_model.openrouter) == length(local.ai_openrouter_models)
      && alltrue([for m in pangolin_ai_model.openrouter : m.list_type == "allow" && m.enabled && m.provider_id == pangolin_ai_provider.openrouter["ia"].id])
      # Claude ne passe jamais par OpenRouter : sinon deux fournisseurs pour un modèle.
      && alltrue([for m in pangolin_ai_model.openrouter : !startswith(m.model_key, "anthropic/") && m.model_key != "*"])
    )
    error_message = "La passerelle IA doit rester en mode inference sur ia (sans règle possible, donc hors filtre FR/DE : local.unruled_resources), branchée à Anthropic et à OpenRouter, chacun avec ses modèles autorisés, sans Claude ni joker total chez OpenRouter."
  }

  # Infomaniak : tous ses modèles par `*`, moins précis que les clés exactes de
  # Claude et les jokers d'OpenRouter ; 5 € par mois, bloquant, sur le fournisseur.
  assert {
    condition = (
      pangolin_ai_provider.infomaniak["ia"].type == "custom"
      && pangolin_ai_provider.infomaniak["ia"].upstream_url == "https://api.infomaniak.com/2/ai/12345/openai/v1"
      && contains(pangolin_ai_provider.infomaniak["ia"].capabilities, "openai_chat")
      && pangolin_ai_model.infomaniak["ia"].model_key == "*"
      && pangolin_ai_model.infomaniak["ia"].list_type == "allow"
      && pangolin_ai_model.infomaniak["ia"].provider_id == pangolin_ai_provider.infomaniak["ia"].id
      && length(pangolin_ai_model.infomaniak_exact) == length(local.ai_infomaniak_exact_models)
      && alltrue([for m in pangolin_ai_model.infomaniak_exact : m.list_type == "allow" && m.provider_id == pangolin_ai_provider.infomaniak["ia"].id && !strcontains(m.model_key, "*")])
      && pangolin_ai_model.infomaniak_no_claude["ia"].model_key == "claude*"
      && pangolin_ai_model.infomaniak_no_claude["ia"].list_type == "block"
      && pangolin_ai_model.infomaniak_no_claude["ia"].provider_id == pangolin_ai_provider.infomaniak["ia"].id
      # Le joker total n'existe que chez Infomaniak, Claude en clés exactes :
      # sinon le motif le plus précis ne départage plus les fournisseurs.
      && alltrue([for m in pangolin_ai_model.anthropic : !strcontains(m.model_key, "*") && !strcontains(m.model_key, "?")])
      && alltrue([
        for b in [pangolin_ai_budget.infomaniak_usd["ia"], pangolin_ai_budget.infomaniak_tokens["ia"]] :
        b.provider_id == pangolin_ai_provider.infomaniak["ia"].id && b.virtual_api_key_id == null
        && b.period == "monthly" && b.enforcement == "hard" && b.enabled
      ])
      && pangolin_ai_budget.infomaniak_usd["ia"].unit == "usd"
      && pangolin_ai_budget.infomaniak_usd["ia"].amount <= 6
      && pangolin_ai_budget.infomaniak_tokens["ia"].unit == "tokens"
      && pangolin_ai_budget.infomaniak_tokens["ia"].amount <= 1400000
    )
    error_message = "Infomaniak doit rester un fournisseur custom sur /2/ai/<produit>/openai/v1, tous modèles autorisés, Claude bloqué chez lui, Claude en clés exactes chez Anthropic, plafonné à 5 € par mois (≤ 6 $ et ≤ 1,4 M tokens, bloquants) sur le fournisseur."
  }

  # L'IA du PC : jointe par sa seule boucle locale, sans sonde, un nom exact que
  # le joker d'Infomaniak ne peut pas prendre.
  assert {
    condition = (
      pangolin_ai_provider.maison["ia"].type == "custom"
      && pangolin_ai_provider.maison["ia"].routing_mode == "target"
      && pangolin_target.ai_maison["ia"].ai_provider_id == pangolin_ai_provider.maison["ia"].id
      && pangolin_target.ai_maison["ia"].site_id == pangolin_site.pc_sylvain.id
      && pangolin_target.ai_maison["ia"].ip == "127.0.0.1"
      && !pangolin_target.ai_maison["ia"].hc_enabled
      && pangolin_ai_model.maison["ia"].model_key == "maison"
      && pangolin_ai_model.maison["ia"].provider_id == pangolin_ai_provider.maison["ia"].id
      && pangolin_ai_model.infomaniak_no_maison["ia"].model_key == "maison*"
      && pangolin_ai_model.infomaniak_no_maison["ia"].list_type == "block"
      && pangolin_ai_model.infomaniak_no_maison["ia"].provider_id == pangolin_ai_provider.infomaniak["ia"].id
    )
    error_message = "L'IA maison doit rester sur 127.0.0.1 du site pc-sylvain, sans sonde, sous le nom exact « maison », bloqué chez Infomaniak : sinon une question part chez eux quand le PC est éteint."
  }

  assert {
    condition = (
      alltrue([
        for k, key in pangolin_virtual_api_key.ai :
        !key.all_resources && length(key.resource_ids) == 1 && contains(key.resource_ids, pangolin_resource.ai_gateway["ia"].id)
        && pangolin_ai_budget.key[k].virtual_api_key_id == key.id
        && pangolin_ai_budget.key_tokens[k].virtual_api_key_id == key.id
        && pangolin_ai_budget.key[k].amount <= pangolin_ai_budget.total["ia"].amount
        && pangolin_ai_budget.key_tokens[k].amount <= pangolin_ai_budget.total_tokens["ia"].amount
      ])
      # Dollars en suivi (soft), tokens bloquants (hard), tous mensuels.
      && alltrue([
        for b in concat(values(pangolin_ai_budget.key), values(pangolin_ai_budget.total)) :
        b.unit == "usd" && b.period == "monthly" && b.enforcement == "soft" && b.enabled
      ])
      && alltrue([
        for b in concat(values(pangolin_ai_budget.key_tokens), values(pangolin_ai_budget.total_tokens)) :
        b.unit == "tokens" && b.period == "monthly" && b.enforcement == "hard" && b.enabled
      ])
      && pangolin_ai_budget.total["ia"].amount == 30
      && pangolin_ai_budget.total_tokens["ia"].amount == local.ai_budget_total_tokens
      && alltrue([for b in values(pangolin_ai_budget.key_tokens) : b.amount > 0])
      && keys(pangolin_virtual_api_key.ai) == keys(pangolin_ai_budget.key)
      && keys(pangolin_virtual_api_key.ai) == keys(pangolin_ai_budget.key_tokens)
    )
    error_message = "Chaque clé virtuelle doit viser la seule passerelle IA et porter deux budgets mensuels : en tokens, bloquant, sous le plafond en tokens de l'organisation ; en dollars, en suivi seul, sous les 30 $ de l'organisation."
  }
}

# Passerelle allumée sans sa clé SOPS : le plan échoue au lieu de tout détruire.
run "ai_gateway_without_its_sops_key_fails_plan" {
  command = plan

  expect_failures = [terraform_data.ai_gateway_key]

  variables {
    ai_anthropic_api_key = ""
  }
}

# OpenRouter allumé sans sa clé SOPS : même refus.
run "ai_openrouter_without_its_sops_key_fails_plan" {
  command = plan

  expect_failures = [terraform_data.ai_gateway_key]

  variables {
    ai_openrouter_api_key = ""
  }
}

# Infomaniak allumé sans son jeton ou sans son produit : même refus.
run "ai_infomaniak_without_its_sops_keys_fails_plan" {
  command = plan

  expect_failures = [terraform_data.ai_gateway_key]

  variables {
    ai_infomaniak_product_id = ""
  }
}

# Une variable obligatoire vide (mapping TF_VAR_ de mise.toml perdu) refuse le
# plan au lieu de recréer les PIN avec une valeur vide.
run "empty_required_secret_variable_is_refused" {
  command = plan

  expect_failures = [var.immich_pin]

  variables {
    immich_pin = ""
  }
}

# flip.internal vise l'adresse privée de flip : la valeur en dur reste égale au
# défaut de tofu/pangolin (flip_server.private_ip), que ce module ne lit plus
# dans son state.
run "flip_private_ip_matches_tofu_pangolin_default" {
  command = plan

  assert {
    condition     = can(regex("private_ip\\s*=\\s*optional\\(string, \"${var.flip_private_ip}\"\\)", file("${path.module}/../pangolin/variables.tf")))
    error_message = "var.flip_private_ip doit valoir le défaut de flip_server.private_ip dans tofu/pangolin/variables.tf."
  }

  # La valeur appliquée est celle de terraform.tfvars, qui l'emporte sur le défaut.
  assert {
    condition     = can(regex("private_ip\\s*=\\s*\"${var.flip_private_ip}\"", file("${path.module}/../pangolin/terraform.tfvars")))
    error_message = "var.flip_private_ip doit valoir flip_server.private_ip dans tofu/pangolin/terraform.tfvars."
  }
}

# Le state chiffré range le sel PBKDF2 sous `key_provider.pbkdf2.<nom>` : les
# lecteurs de ce state (terraform_remote_state.pangolin_config de tofu/site,
# tofu/github et tofu/keycloak_planning) doivent nommer leur key_provider comme ce module, sinon ils
# dérivent une autre clé et ne le déchiffrent plus (encryption.tf).
run "state_readers_share_the_key_provider_name" {
  command = plan

  assert {
    condition = alltrue([
      for f in ["encryption.tf", "../site/encryption.tf", "../github/encryption.tf", "../keycloak_planning/encryption.tf"] :
      length(regexall("key_provider\\s+\"pbkdf2\"\\s+\"pangolin_config\"\\s+\\{\\s*passphrase\\s*=\\s*var\\.pangolin_config_state_passphrase\\s*\\}", file("${path.module}/${f}"))) == 1
    ])
    error_message = "tofu/pangolin_config, tofu/site, tofu/github et tofu/keycloak_planning doivent déclarer key_provider \"pbkdf2\" \"pangolin_config\" sur var.pangolin_config_state_passphrase (même nom : le sel est rangé sous ce nom)."
  }
}

# Plus de repli : un state en clair doit être refusé (audit sc1, migré le
# 12/11/2026). Lecture statique des quatre encryption.tf, comme ci-dessus.
run "state_encryption_has_no_fallback" {
  command = plan

  assert {
    condition = alltrue([
      for f in ["encryption.tf", "../site/encryption.tf", "../github/encryption.tf", "../keycloak_planning/encryption.tf"] :
      length(regexall("method\\s+\"unencrypted\"|fallback\\s*\\{", file("${path.module}/${f}"))) == 0
    ])
    error_message = "Aucun encryption.tf (pangolin_config, site, github, keycloak_planning) ne doit plus déclarer method \"unencrypted\" ni de bloc fallback."
  }
}

# L'organisation Pangolin est dans le state depuis le 12/11/2026 : sa
# destruction emporterait tout. Lecture statique d'org.tf (un lifecycle ne se
# lit pas dans le plan), plus la rétention du journal des requêtes.
run "org_cannot_be_destroyed" {
  command = plan

  assert {
    condition     = length(regexall("lifecycle\\s*\\{\\s*prevent_destroy\\s*=\\s*true", file("${path.module}/org.tf"))) == 1
    error_message = "pangolin_org.this doit garder lifecycle { prevent_destroy = true } (org.tf)."
  }

  assert {
    condition     = pangolin_org.this.log_retention_days_request <= 7
    error_message = "Le journal des requêtes reste à 7 jours au plus : c'est lui qui grossit la base de Pangolin."
  }
}

# Sans liste (pas de clé SOPS SITE_KARAKEEP_LIST_ID, le défaut) : ni règle ni
# jeton, et la sortie que lit tofu/site est nulle.
run "karakeep_site_build_needs_its_list" {
  command = plan

  variables {
    karakeep_site_list_id = ""
  }

  assert {
    condition = (
      length(pangolin_resource_rule.karakeep_site_links) == 0
      && length(pangolin_resource_access_token.karakeep_site_build) == 0
      && nonsensitive(output.karakeep_site_build == null)
    )
    error_message = "Sans identifiant de liste, rien ne doit être créé pour le build du site chez Karakeep."
  }
}

# L'identifiant entre tel quel dans le chemin de la règle : un joker ou une
# barre oblique en ferait une ouverture plus large.
run "karakeep_site_list_id_is_a_plain_identifier" {
  command = plan

  variables {
    karakeep_site_list_id = "abc/*"
  }

  expect_failures = [var.karakeep_site_list_id]
}

run "telegram_alert_is_escaped" {
  command = plan

  # Telegram refuse un message dont le HTML est cassé : chaque valeur est échappée.
  assert {
    condition = length([
      for v in regexall("\\{\\{[^}]*\\}\\}", local.alert_message.telegram) : v
      if !strcontains(v, "escape") && !strcontains(v, "date:") && !strcontains(v, "duree")
    ]) == 0
    error_message = "Une valeur du message Telegram n'est pas échappée (uptime_alert.liquid.tftpl)."
  }
}
