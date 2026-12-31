# ---------------------------------------------------------------------------
# Passerelle IA de Pangolin (AI Gateway, Pangolin >= 1.22) : https://ia.sylvain.cloud
#
# Les applis du homelab appellent les modèles par cette ressource `inference`,
# chacune avec sa clé virtuelle, au lieu d'une clé Anthropic par appli. Phase
# d'essai : la clé « essai » et celles des applis (local.ai_keys) ;
# MCP viendra après l'essai et l'ADR 0032.
#
# Allumée par local.ai_gateway_enabled, jamais par la seule présence de sa
# clé : une clé SOPS perdue (fusion ratée dans le sous-module) détruirait sans
# un mot la passerelle et les clés virtuelles des applis, irrécupérables. Le
# plan échoue donc si l'interrupteur est vrai et que la clé
# `pangolin_ai_anthropic_api_key` (secrets/secrets.sops.yaml) manque : une clé
# de l'API Anthropic dans un workspace dédié, avec sa propre limite de dépense
# chez Anthropic (lue ici, pas dans secrets.tf, avec cette passerelle).
#
# Budgets (pangolin_ai_budget), deux par clé et deux pour l'organisation, tous
# `monthly` : en tokens, bloquants (hard) ; en dollars, en suivi seul (soft).
# `monthly` est une fenêtre GLISSANTE de 30 jours (Pangolin 1.27,
# server/lib/aiBudgetEnforcement.ts), pas le mois civil. Depuis 1.27.0 Pangolin
# compte aussi le coût des claude-*-5-5 ; les dollars restent en suivi par choix
# (Sylvain, 2026-11-22). Historique : retirés le 2026-11-13, un budget
# périodique ne bloquait jamais en 1.26 (fosrl/pangolin#4077).
#
# Journal des appels (« AI Gateway Session Log Retention », réglage de
# l'organisation : log_retention_days_ai_sessions dans org.tf) : 90 jours
# depuis le 12/11/2026 (décision de Sylvain). Il garde les prompts et les
# réponses en entier, sauf ce que masque pangolin_ai_guardrail ; 0 l'éteint.
#
# Second fournisseur, OpenRouter (essais, 2026-11-24) : une clé pour des
# centaines de modèles. Pangolin route par nom de modèle : `claude-*` reste chez
# Anthropic (fournisseur natif prioritaire), `mistralai/…`, `openai/…`,
# `google/…` ou `…:free` part chez OpenRouter (local.ai_openrouter_models).
# Toute clé virtuelle peut demander ces modèles : les applis restent sur les
# leurs, réglés à la main ; les modèles `:free` gardent souvent les prompts,
# jamais pour HealthLog, Papra ni le chat du foyer. Le vrai plafond en dollars
# est la limite de crédit du compte OpenRouter. Interrupteur et précondition
# comme pour Anthropic (local.ai_openrouter_enabled, clé SOPS
# `pangolin_ai_openrouter_api_key`).
#
# Troisième fournisseur, Infomaniak AI Tools (2026-11-25) : modèles ouverts
# hébergés en Suisse, prompts non gardés, type `custom` de Pangolin sur leur API
# compatible OpenAI (/2/ai/<produit>/openai/v1). Tous les modèles exposés, par
# le joker `*` : Pangolin préfère le motif le plus précis
# (server/routers/aiGateway/pipeline.ts), donc `claude-*` (clés exactes) reste
# chez Anthropic et `mistralai/*`, `openai/*`, `google/*`, `*:free` chez
# OpenRouter ; tout autre nom part chez Infomaniak, qui répond 404 s'il ne le
# connaît pas. Sauf `claude*` (liste de blocage) : un ancien nom de Claude
# resté dans une appli est refusé au lieu de partir chez Infomaniak. Plafond de 5 € par mois sur le fournisseur (local.ai_infomaniak_budget_*),
# bloquant. Clés SOPS `pangolin_ai_infomaniak_api_key` (jeton de l'API
# Infomaniak, portée AI Tools) et `pangolin_ai_infomaniak_product_id`
# (identifiant du produit AI Tools, GET /1/ai), interrupteur
# var.ai_infomaniak_enabled.
#
# Quatrième fournisseur, « maison » (essai, 2026-12-29) : Ollama sur le PC de
# Sylvain, joint par le Newt de ce PC (site pc-sylvain, remote_support.tf), donc
# sans adresse publique ni clé amont. Un seul nom, `maison`, bloqué chez
# Infomaniak : sans cela son joker `*` prendrait la question dès que ce
# fournisseur manque. PC éteint ou IA arrêtée (le cas normal) : une erreur,
# aucune bascule, et pas de sonde (Pangolin écarterait une cible en panne, et une
# alerte partirait chaque soir). Le journal garde ces prompts comme les autres.
#
# Tous les attributs optionnels+calculés sont déclarés (AGENTS.md), budgets
# compris (enabled, enforcement, period) : non déclarés, un changement fait dans
# l'interface passerait inaperçu au plan.
# ---------------------------------------------------------------------------

# Interrupteur d'Infomaniak, en variable pour que les tests le basculent ;
# allumé depuis le 2026-11-25, clés SOPS posées.
variable "ai_infomaniak_enabled" {
  description = "Branche Infomaniak AI Tools sur la passerelle IA (clés SOPS pangolin_ai_infomaniak_*)."
  type        = bool
  default     = true
}

locals {
  ai_gateway_enabled = true
  ai_gateway         = local.ai_gateway_enabled ? toset(["ia"]) : toset([])

  ai_openrouter_enabled = true
  ai_openrouter         = local.ai_openrouter_enabled ? local.ai_gateway : toset([])

  ai_infomaniak_enabled = var.ai_infomaniak_enabled
  ai_infomaniak         = local.ai_infomaniak_enabled ? local.ai_gateway : toset([])

  # 5 € par mois (30 jours glissants) sur tout Infomaniak, toutes clés
  # confondues, en deux budgets bloquants. Pangolin ne connaît pas le prix d'un
  # fournisseur `custom` (catalogue, server/lib/aiModelPricing.ts) : les
  # dollars ne comptent que les modèles qu'il retrouve ailleurs, en
  # approximation. Les tokens sont donc le vrai plafond : 1,4 M, soit 5,6 $ tout
  # en sortie du modèle le plus cher constaté (Kimi-K2.6, ~4 $ le million).
  ai_infomaniak_budget_usd = 5.8 # 5 € en dollars, unité imposée par Pangolin

  # Modèles d'Infomaniak que les jokers d'OpenRouter (`mistralai/*`,
  # `google/*`, plus précis que `*`) enverraient chez OpenRouter : une clé
  # exacte les ramène chez Infomaniak (une clé exacte bat tout motif ; la
  # casse compte, les noms OpenRouter sont en minuscules). Liste lue le
  # 2026-11-25 dans le 400 d'Infomaniak pour un modèle inconnu.
  ai_infomaniak_exact_models = toset([
    "mistralai/Mistral-Small-4-119B-2603",
    "mistralai/Ministral-3-14B-Instruct-2512",
    "google/gemma-4-31B-it",
  ])
  ai_infomaniak_budget_tokens = 1400000

  # Liste d'autorisation du fournisseur : seuls ces modèles passent.
  ai_models = {
    haiku  = { key = "claude-haiku-5-5", name = "Claude Haiku 5.5" }
    sonnet = { key = "claude-sonnet-5-5", name = "Claude Sonnet 5.5" }
    opus   = { key = "claude-opus-5-5", name = "Claude Opus 5.5" }
    # Pour HealthLog, qui envoie toujours `temperature: 0.3`, que les Claude à
    # partir de 4.7 refusent (400). Arrêt au plus tôt le 2027-02-17 : à retirer
    # dès que HealthLog n'envoie plus ce réglage (rôle healthlog, README).
    sonnet_4_6 = { key = "claude-sonnet-4-6", name = "Claude Sonnet 4.6" }
  }

  # Liste d'autorisation d'OpenRouter, en jokers (* et ?, Pangolin
  # server/lib/aiModelKeyMatch.ts) : pas de `anthropic/*`, Claude passe en
  # direct. `openai/*` inclut des modèles très chers : la limite de crédit du
  # compte OpenRouter est le garde-fou.
  ai_openrouter_models = {
    mistral = { key = "mistralai/*", name = "Mistral (OpenRouter)" }
    openai  = { key = "openai/*", name = "OpenAI (OpenRouter)" }
    google  = { key = "google/*", name = "Google (OpenRouter)" }
    free    = { key = "*:free", name = "Modèles gratuits (OpenRouter)" }
  }

  # Une clé virtuelle par appli : budget_tokens (bloquant) et budget_usd (suivi
  # seul), sur 30 jours glissants ; valeurs de Sylvain, 2026-11-22. `essai` a
  # déjà 154 k tokens dans la fenêtre : bloquée dès l'apply, exprès, elle sert à
  # vérifier le refus.
  ai_keys = {
    essai = {
      description   = "Essai de la passerelle (appel, puis refus au-delà du budget)"
      budget_tokens = 20000
      budget_usd    = 1
    }
    # Recherche « Find » (analyse de la requête), format OpenAI, Haiku. Clé
    # lue par ansible/pi.yml (terraform_outputs.ai_gateway_keys) pour le rôle
    # immich ; une clé remplacée (-replace) se redéploie par pi.yml.
    immich_power_tools = {
      description   = "Immich Power Tools : recherche Find"
      budget_tokens = 500000
      budget_usd    = 1
    }
    # Tags et résumés des favoris, format OpenAI, Haiku (rôle karakeep,
    # docker.yml). Usage courant : ~40 k tokens en 12 jours. Un rattrapage
    # complet en demande ~30 M (9-10/11/2026) : relever le plafond le temps
    # de la fenêtre de 30 jours.
    karakeep = {
      description   = "Karakeep : tags et résumés"
      budget_tokens = 5000000
      budget_usd    = 5
    }
    # Assistant de Nextcloud (appli integration_openai), format OpenAI, Haiku
    # (rôle nextcloud, docker.yml).
    nextcloud = {
      description   = "Nextcloud Assistant"
      budget_tokens = 500000
      budget_usd    = 1
    }
    # Coach et analyses, format OpenAI ; URL de base et clé saisies à la main
    # dans /settings/ai (README du rôle healthlog). Données de santé : le journal
    # des appels les garde en clair 90 jours (org.tf).
    healthlog = {
      description   = "HealthLog : coach et analyses"
      budget_tokens = 1000000
      budget_usd    = 2
    }
    # papra-enrich.timer (rôle papra, docker.yml), format OpenAI, Haiku :
    # Montant, Fin de validité et tags. ~3 650 tokens par document, ~400 en
    # arriéré (mesure du 2026-11-10).
    papra = {
      description   = "Papra : classement des documents"
      budget_tokens = 2000000
      budget_usd    = 2
    }
    # Chat du foyer (openwebui.sylvain.cloud), Haiku, Sonnet et Opus.
    openwebui = {
      description   = "Open WebUI : chat du foyer"
      budget_tokens = 2000000
      budget_usd    = 10
    }
    # Assistant d'écriture (texte alternatif des images, raccourcir un post),
    # format OpenAI, Haiku (rôle openpost, flip.yml).
    openpost = {
      description   = "OpenPost : assistant d'écriture"
      budget_tokens = 1000000
      budget_usd    = 2
    }
    # Photos (pages de livre, plats, frigo) et ingrédients à remplacer, Messages
    # API, Sonnet (rôle popote, docker.yml) : ~5 k tokens par photo
    # (estimation), soit une centaine de lectures. 500 k tokens tout en sortie
    # de Sonnet font 5 $, le plafond voulu.
    popote = {
      description   = "Popote : recettes en photo"
      budget_tokens = 500000
      budget_usd    = 5
    }
    # Essais des modèles d'OpenRouter (comparaison avec Haiku, modèles
    # gratuits). Dollars approximatifs : Pangolin estime le prix d'un modèle
    # OpenRouter par son catalogue, et ne connaît pas les `:free`.
    openrouter = {
      description   = "Essais des modèles d'OpenRouter"
      budget_tokens = 2000000
      budget_usd    = 5
    }
  }

  # Plafonds de toute l'organisation, toutes clés confondues (30 jours glissants).
  ai_budget_total_tokens = 50000000
  ai_budget_total_usd    = 30
}

resource "terraform_data" "ai_gateway_key" {
  input = local.ai_gateway_enabled

  lifecycle {
    precondition {
      condition     = !local.ai_gateway_enabled || nonsensitive(local.ai_anthropic_api_key != "")
      error_message = "Passerelle IA allumée (local.ai_gateway_enabled, ai_gateway.tf) sans la clé SOPS pangolin_ai_anthropic_api_key dans secrets/secrets.sops.yaml (ou son TF_VAR_ai_anthropic_api_key absent de mise.toml). La mettre (et son entrée dans secrets-rotation.yaml), ou passer l'interrupteur à false pour tout retirer."
    }
    precondition {
      condition     = length(local.ai_openrouter) == 0 || nonsensitive(local.ai_openrouter_api_key != "")
      error_message = "OpenRouter allumé (local.ai_openrouter_enabled, ai_gateway.tf) sans la clé SOPS pangolin_ai_openrouter_api_key dans secrets/secrets.sops.yaml (ou son TF_VAR_ai_openrouter_api_key absent de mise.toml). La mettre (et son entrée dans secrets-rotation.yaml), ou passer local.ai_openrouter_enabled à false."
    }
    precondition {
      condition     = length(local.ai_infomaniak) == 0 || (nonsensitive(local.ai_infomaniak_api_key != "") && local.ai_infomaniak_product_id != "")
      error_message = "Infomaniak allumé (var.ai_infomaniak_enabled, ai_gateway.tf) sans les clés SOPS pangolin_ai_infomaniak_api_key et pangolin_ai_infomaniak_product_id dans secrets/secrets.sops.yaml (ou leurs TF_VAR_ absents de mise.toml). Les mettre (et leurs entrées dans secrets-rotation.yaml), ou passer le défaut de var.ai_infomaniak_enabled à false."
    }
  }
}

resource "pangolin_ai_provider" "anthropic" {
  for_each = local.ai_gateway

  name         = "anthropic"
  type         = "anthropic"
  upstream_url = "https://api.anthropic.com"
  api_key      = local.ai_anthropic_api_key
  auth_type    = "x-api-key"
  # Pas d'openai_chat : le point compatible OpenAI d'Anthropic refuse (400) les
  # documents joints et `json_object`. Sans lui, Pangolin (>= 1.29) traduit les
  # appels au format OpenAI vers le format d'Anthropic (resource.ai_gateway).
  capabilities          = ["anthropic_messages", "v1_models"]
  routing_mode          = "url"
  enabled               = true
  skip_tls_verification = false
}

resource "pangolin_ai_model" "anthropic" {
  for_each = length(local.ai_gateway) > 0 ? local.ai_models : {}

  provider_id = pangolin_ai_provider.anthropic["ia"].id
  model_key   = each.value.key
  name        = each.value.name
  list_type   = "allow"
  enabled     = true
}

resource "pangolin_ai_provider" "openrouter" {
  for_each = local.ai_openrouter

  name         = "openrouter"
  type         = "openRouter"
  upstream_url = "https://openrouter.ai/api/v1"
  api_key      = local.ai_openrouter_api_key
  auth_type    = "bearer"
  # Les valeurs par défaut du type dans Pangolin (src/lib/aiProviderDefaults.ts).
  capabilities          = ["openai_chat"]
  routing_mode          = "url"
  enabled               = true
  skip_tls_verification = false
}

resource "pangolin_ai_model" "openrouter" {
  for_each = length(local.ai_openrouter) > 0 ? local.ai_openrouter_models : {}

  provider_id = pangolin_ai_provider.openrouter["ia"].id
  model_key   = each.value.key
  name        = each.value.name
  list_type   = "allow"
  enabled     = true
}

# Hors de local.managed_resources : Pangolin refuse les règles (pays, chemins)
# sur une ressource `inference`, elle n'est donc pas filtrée FR/DE
# (local.unruled_resources, rules.tf). L'authentification ne se coupe pas (clé
# virtuelle ou SSO) ; sans liaison de rôle, seuls les administrateurs de
# l'organisation y obtiennent une clé d'identité par le navigateur.
#
# allow_ai_translation (Pangolin 1.29, provider du fork) : éteint, toutes les
# applis au format OpenAI perdent Claude (403)
# (docs/runbooks/passerelle-ia.md, « Traduction des formats »).
resource "pangolin_resource" "ai_gateway" {
  for_each = local.ai_gateway

  name                 = "Passerelle IA"
  mode                 = "inference"
  subdomain            = each.key
  domain_id            = local.domain_ids["sylvain.cloud"]
  sso                  = true
  skip_to_idp_id       = pangolin_idp.pocket_id.id
  apply_rules          = true
  allow_ai_translation = true
  ai_provider_ids      = concat([pangolin_ai_provider.anthropic[each.key].id], [for p in pangolin_ai_provider.openrouter : p.id], [for p in pangolin_ai_provider.infomaniak : p.id], [pangolin_ai_provider.maison[each.key].id])

  # Mêmes épingles que pangolin_resource.website (resource_defaults.tf), sauf
  # `mode`.
  ssl                     = local.resource_pins.ssl
  enabled                 = local.resource_pins.enabled
  block_access            = local.resource_pins.block_access
  email_whitelist_enabled = local.resource_pins.email_whitelist_enabled
  sticky_session          = local.resource_pins.sticky_session
  resource_policy_id      = local.resource_pins.resource_policy_id

  maintenance_mode_enabled = local.maintenance.enabled
  maintenance_mode_type    = local.maintenance.type
  maintenance_title        = local.maintenance.title
  maintenance_message      = local.maintenance.message
}

# Masqué dans le texte des questions, pour toutes les clés, avant de partir chez
# un fournisseur et avant d'entrer dans le journal (Pangolin 1.29, choix de
# Sylvain du 2026-12-31). Une valeur devient [EMAIL], [IBAN]… et n'est pas remise
# dans la réponse. Les détecteurs intégrés ne connaissent que les formats
# américains : la France passe par local.ai_guardrail_patterns. Ce qui n'est pas
# vu : docs/runbooks/passerelle-ia.md, « Masquage ».
locals {
  # Espace, insécable et fine insécable : le web et les factures en français.
  ai_guardrail_space = "[ \u00a0\u202f]"

  # RE2, sensible à la casse ; exemples et contre-exemples dans les tests.
  # Collés, téléphone et numéro de sécu ne doivent suivre ni chiffre ni point :
  # sinon la fin d'un nombre à virgule (5.433333333333334) serait masquée. RE2
  # ne sait pas regarder en arrière : le caractère d'avant part avec.
  ai_guardrail_patterns = {
    # Deux lettres, clé, puis au moins huit chiffres : France, Belgique,
    # Allemagne, Espagne, Luxembourg ; ni Royaume-Uni, ni Italie, ni Pays-Bas.
    IBAN = join("", [
      "\\b[A-Z]{2}\\d{2}(?:${local.ai_guardrail_space}?\\d{4}){2}",
      "(?:${local.ai_guardrail_space}?[0-9A-Z]{4}){1,5}(?:${local.ai_guardrail_space}?[0-9A-Z]{1,3})?\\b",
    ])
    # Collé : avec sa clé seulement (quinze chiffres), sinon une date en
    # millisecondes (treize) serait masquée.
    NUMERO_SECU = join("|", [
      join(local.ai_guardrail_space, ["\\b[1-478]", "\\d{2}", "(?:0[1-9]|1[0-2]|[2-9]\\d)", "(?:\\d{2}|2[AB])", "\\d{3}", "\\d{3}(?:${local.ai_guardrail_space}\\d{2})?\\b"]),
      "(?:^|[^\\d.])[1-478]\\d{2}(?:0[1-9]|1[0-2]|[2-9]\\d)(?:\\d{2}|2[AB])\\d{6}${local.ai_guardrail_space}?\\d{2}\\b",
    ])
    TELEPHONE = join("|", [
      "(?:\\+33|\\b0033)${local.ai_guardrail_space}?(?:\\(0\\)${local.ai_guardrail_space}?)?[1-9](?:[ .\u00a0\u202f]?\\d{2}){4}\\b",
      "\\b0[1-9](?:(?:${local.ai_guardrail_space}\\d{2}){4}|(?:\\.\\d{2}){4})\\b",
      "(?:^|[^\\d.])0[1-9]\\d{8}\\b",
    ])
  }
}

resource "pangolin_ai_guardrail" "org" {
  for_each = local.ai_gateway

  secrets_action = "redact"
  enabled        = true

  pii_detectors = {
    EMAIL       = { action = "redact" }
    CREDIT_CARD = { action = "redact" }
  }

  regex_rules = [for name, pattern in local.ai_guardrail_patterns : {
    name               = name
    pattern            = pattern
    flags              = ""
    action             = "redact"
    redaction_strategy = "replace"
    entity_type        = name
    allowed_values     = []
  }]
}

resource "pangolin_virtual_api_key" "ai" {
  for_each = length(local.ai_gateway) > 0 ? local.ai_keys : {}

  name          = "ia-${each.key}"
  description   = each.value.description
  all_resources = false
  resource_ids  = [pangolin_resource.ai_gateway["ia"].id]
}

resource "pangolin_ai_provider" "infomaniak" {
  for_each = local.ai_infomaniak

  name         = "infomaniak"
  type         = "custom"
  upstream_url = "https://api.infomaniak.com/2/ai/${local.ai_infomaniak_product_id}/openai/v1"
  api_key      = local.ai_infomaniak_api_key
  auth_type    = "bearer"
  # `custom` n'a pas de capacités par défaut : le chat OpenAI seul, comme
  # OpenRouter (le /v1/models de la passerelle sort du catalogue de Pangolin).
  capabilities          = ["openai_chat"]
  routing_mode          = "url"
  enabled               = true
  skip_tls_verification = false
}

resource "pangolin_ai_model" "infomaniak" {
  for_each = local.ai_infomaniak

  provider_id = pangolin_ai_provider.infomaniak[each.key].id
  model_key   = "*"
  name        = "Tous les modèles (Infomaniak)"
  list_type   = "allow"
  enabled     = true
}

resource "pangolin_ai_model" "infomaniak_exact" {
  for_each = length(local.ai_infomaniak) > 0 ? local.ai_infomaniak_exact_models : toset([])

  provider_id = pangolin_ai_provider.infomaniak["ia"].id
  model_key   = each.value
  name        = "${each.value} (Infomaniak)"
  list_type   = "allow"
  enabled     = true
}

# La liste de blocage s'applique après le joker : `claude*` n'atteint jamais
# Infomaniak (403 propre pour un nom de Claude retiré ou mal tapé).
resource "pangolin_ai_model" "infomaniak_no_claude" {
  for_each = local.ai_infomaniak

  provider_id = pangolin_ai_provider.infomaniak[each.key].id
  model_key   = "claude*"
  name        = "Claude (jamais par Infomaniak)"
  list_type   = "block"
  enabled     = true
}

# De même pour l'IA du PC : éteinte, sa question ne part jamais chez Infomaniak.
resource "pangolin_ai_model" "infomaniak_no_maison" {
  for_each = local.ai_infomaniak

  provider_id = pangolin_ai_provider.infomaniak[each.key].id
  model_key   = "maison*"
  name        = "IA maison (jamais par Infomaniak)"
  list_type   = "block"
  enabled     = true
}

resource "pangolin_ai_provider" "maison" {
  for_each = local.ai_gateway

  name                  = "maison"
  type                  = "custom"
  auth_type             = "none"
  capabilities          = ["openai_chat"]
  routing_mode          = "target"
  enabled               = true
  skip_tls_verification = false
}

# 127.0.0.1, et pas un nom : Pangolin l'envoie en en-tête Host, et Ollama refuse
# tout autre hôte que la boucle locale.
resource "pangolin_target" "ai_maison" {
  for_each = local.ai_gateway

  ai_provider_id = pangolin_ai_provider.maison[each.key].id
  site_id        = pangolin_site.pc_sylvain.id
  ip             = "127.0.0.1"
  port           = 11434
  method         = "http"
  enabled        = true

  hc_enabled             = false
  hc_scheme              = "http"
  hc_mode                = "http"
  hc_port                = 11434
  hc_hostname            = "127.0.0.1"
  hc_path                = "/"
  hc_method              = "GET"
  hc_status              = 200
  hc_interval            = 60
  hc_unhealthy_interval  = 10
  hc_timeout             = 5
  hc_healthy_threshold   = 2
  hc_unhealthy_threshold = 3
}

resource "pangolin_ai_model" "maison" {
  for_each = local.ai_gateway

  provider_id = pangolin_ai_provider.maison[each.key].id
  model_key   = "maison"
  name        = "IA maison (PC allumé seulement)"
  list_type   = "allow"
  enabled     = true
}

# Plafond du fournisseur Infomaniak, pas d'une clé : bloquant (hard) dans les
# deux unités, contrairement aux budgets des clés.
resource "pangolin_ai_budget" "infomaniak_usd" {
  for_each = local.ai_infomaniak

  provider_id = pangolin_ai_provider.infomaniak[each.key].id
  amount      = local.ai_infomaniak_budget_usd
  unit        = "usd"
  period      = "monthly"
  enforcement = "hard"
  enabled     = true

  lifecycle {
    replace_triggered_by = [pangolin_ai_provider.infomaniak[each.key].id]
  }
}

resource "pangolin_ai_budget" "infomaniak_tokens" {
  for_each = local.ai_infomaniak

  provider_id = pangolin_ai_provider.infomaniak[each.key].id
  amount      = local.ai_infomaniak_budget_tokens
  unit        = "tokens"
  period      = "monthly"
  enforcement = "hard"
  enabled     = true

  lifecycle {
    replace_triggered_by = [pangolin_ai_provider.infomaniak[each.key].id]
  }
}

# Les budgets en dollars suivent seulement (soft), voir local.ai_keys.
resource "pangolin_ai_budget" "total" {
  for_each = local.ai_gateway

  amount      = local.ai_budget_total_usd
  unit        = "usd"
  period      = "monthly"
  enforcement = "soft"
  enabled     = true
}

resource "pangolin_ai_budget" "total_tokens" {
  for_each = local.ai_gateway

  amount      = local.ai_budget_total_tokens
  unit        = "tokens"
  period      = "monthly"
  enforcement = "hard"
  enabled     = true
}

resource "pangolin_ai_budget" "key" {
  for_each = length(local.ai_gateway) > 0 ? local.ai_keys : {}

  virtual_api_key_id = pangolin_virtual_api_key.ai[each.key].id
  amount             = each.value.budget_usd
  unit               = "usd"
  period             = "monthly"
  enforcement        = "soft"
  enabled            = true

  # Pangolin supprime le budget avec sa clé : une clé remplacée (-replace après
  # une fuite) laissait le provider tenter une mise à jour d'un budget disparu.
  lifecycle {
    replace_triggered_by = [pangolin_virtual_api_key.ai[each.key].id]
  }
}

resource "pangolin_ai_budget" "key_tokens" {
  for_each = length(local.ai_gateway) > 0 ? local.ai_keys : {}

  virtual_api_key_id = pangolin_virtual_api_key.ai[each.key].id
  amount             = each.value.budget_tokens
  unit               = "tokens"
  period             = "monthly"
  enforcement        = "hard"
  enabled            = true

  lifecycle {
    replace_triggered_by = [pangolin_virtual_api_key.ai[each.key].id]
  }
}

output "ai_gateway_url" {
  description = "URL de la passerelle IA (vide si local.ai_gateway_enabled est faux)"
  value       = try("https://${pangolin_resource.ai_gateway["ia"].full_domain}", "")
}

output "ai_gateway_keys" {
  description = "Clés virtuelles de la passerelle IA, par appli, prêtes à l'emploi (tofu output -json ai_gateway_keys)"
  # Le provider ne rend que le secret ; la passerelle attend pangolin-key-<id>.<secret>.
  value     = { for k, v in pangolin_virtual_api_key.ai : k => "pangolin-key-${v.id}.${v.secret}" }
  sensitive = true
}

# Sonde de la passerelle : un GET sans clé, qui doit répondre 401 (constaté sur
# toutes les routes : Pangolin refuse l'appel avant tout appel amont). Elle voit
# la ressource, Traefik et la passerelle vivants, sans clé de sonde ni appel
# facturé ; une clé Anthropic révoquée ne se voit pas ici. Pas de mot-clé de
# maintenance : la page de maintenance répond 200, hors des codes acceptés, donc
# DOWN comme il faut.
resource "uptimekuma_monitor_http" "ai_gateway" {
  for_each = local.ai_gateway

  name = "Passerelle IA"

  # Grouped under the Self-hosted folder. See uptime_globals.tf.
  parent          = uptimekuma_monitor_group.self_hosted.id
  url             = "https://${pangolin_resource.ai_gateway[each.key].full_domain}/v1/models"
  interval        = local.http_probe.interval
  timeout         = 30
  max_retries     = local.http_probe.max_retries
  retry_interval  = local.http_probe.retry_interval
  resend_interval = local.http_probe.resend_interval
  active          = true
  method          = "GET"

  accepted_status_codes = ["401"]
  expiry_notification   = true
  tags                  = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.app_notification_ids
}
