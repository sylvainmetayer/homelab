# Alertes de Pangolin lui-même, en plus d'Uptime Kuma : un Newt déconnecté se voit
# ici tout de suite, sans attendre l'échec d'une sonde extérieure. Elles ne
# remplacent pas Uptime Kuma et son canal Telegram, seuls à couvrir ces cas :
#
# - Pangolin tombé : rien ne part, ntfy est derrière lui (et sur la même VM).
# - ntfy injoignable au moment de l'alerte : trois essais en quelques secondes
#   (sendAlertWebhook.ts), puis elle est perdue, sans reprise. Depuis que ntfy
#   tourne sur la VM Pangolin (ADR 0037), une coupure de courant ou d'Internet à
#   la maison ne le rend plus injoignable : « Site hors ligne » arrive.
# - Plusieurs pannes en cinq minutes : le délai est par règle, pas par site ni par
#   ressource (processAlerts.ts), et compte même si l'envoi a échoué. Seule la
#   première part, et rien ne rejoue les autres : un événement ne part qu'au
#   changement d'état. Sans délai, un site hors ligne enverrait une alerte par
#   ressource.
#
# Aucune règle de retour à la normale : il se lit dans Uptime Kuma.
#
# Le jeton du producteur uptime-kuma sert aussi ici : écriture seule sur ce topic,
# et il est déjà dans ce state (website_ntfy.tf), donc rien de plus n'y entre.
#
# La clé API de Pangolin doit porter les actions *AlertRule et *HealthCheck.
locals {
  alert_ntfy_topic = "uptime-kuma"

  # Les champs de `data` (siteName, resourceName, healthCheckName) varient selon
  # l'événement : server/lib/alerts/events/ de Pangolin. {{data}} entier ne se
  # met pas dans une chaîne JSON, il casserait le corps (renderTemplate).
  alert_rules = {
    site_offline = {
      name    = "Site hors ligne"
      message = "{{siteName}} ne répond plus : ses applis sont coupées."
      page    = "runbooks/"
    }
    resource_unhealthy = {
      name    = "Ressource en panne"
      message = "{{resourceName}} ne répond plus."
      page    = "runbooks/appli-en-panne/"
    }
    health_check_unhealthy = {
      name    = "Sonde en échec"
      message = "{{healthCheckName}} ne répond plus sur le réseau de la maison."
      page    = "supervision/#alertes-quoi-faire"
    }
    # Au moment où un budget est atteint, pas avant, et une seule fois par budget
    # en 30 jours. Budget commun ou d'un fournisseur : Pangolin n'envoie pas
    # apiKeyName, le message garde alors {{apiKeyName}} tel quel.
    ai_budget_exceeded = {
      name    = "Budget IA atteint"
      message = "{{amount}} {{unit}} sur 30 jours ({{budgetScope}}, {{apiKeyName}}). « hard » bloque les appels, « soft » prévient seulement : {{enforcement}}."
      page    = "runbooks/passerelle-ia/#budgets"
    }
  }

  # Les sites dont la chute alerte : tous sauf ceux du support à distance
  # (remote_support.tf), des PC souvent éteints. Un site d'infra ajouté
  # (nodes.tf) entre ici, sinon il tombe sans prévenir.
  alert_infra_sites = [
    pangolin_site.pangolin.id,
    pangolin_site.proxmox_docker.id,
    pangolin_site.proxmox_lxc.id,
    pangolin_site.flip.id,
    pangolin_site.demo_planning.id,
    pangolin_site.nas.id,
    pangolin_site.pi.id,
  ]

  # Sondes lancées par le Newt du LXC, depuis le LAN, pour ce qu'aucune sonde
  # extérieure ne joint. Pas l'imprimante : souvent éteinte, elle alerterait sans
  # raison.
  lan_probes = {
    bbox = {
      name     = "BBOX"
      hostname = pangolin_site_resource.app_proxy.destination
      port     = pangolin_site_resource.app_proxy.destination_port
    }
    nas = {
      name     = "NAS"
      hostname = pangolin_site_resource.nas.destination
      port     = 443
    }
  }
}

resource "pangolin_health_check" "lan" {
  for_each = local.lan_probes

  name     = each.value.name
  site_id  = pangolin_site.proxmox_lxc.id
  enabled  = true
  mode     = "tcp"
  hostname = each.value.hostname
  port     = each.value.port

  # Mêmes cadences que les cibles (websites.tf) : sans ces seuils, le provider
  # en met 1, et un seul paquet perdu alerterait. method et follow_redirects ne
  # servent pas en tcp ; ils gardent le défaut fixe du provider, relu à l'API.
  interval            = 60
  unhealthy_interval  = 10
  timeout             = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3
}

resource "pangolin_alert_rule" "ntfy" {
  for_each = local.alert_rules

  name       = each.value.name
  event_type = each.key
  enabled    = true
  # Aucun délai pour les budgets : celui de l'appli et le budget commun peuvent
  # tomber ensemble, et une alerte perdue ne revient pas avant 30 jours.
  cooldown_seconds = each.key == "ai_budget_exceeded" ? 0 : 300

  # Une seule famille par événement : le provider refuse les autres drapeaux.
  site_ids      = each.key == "site_offline" ? local.alert_infra_sites : null
  all_resources = each.key == "resource_unhealthy" ? true : null
  # Les sondes LAN seulement. all_health_checks prendrait aussi la sonde de chaque
  # cible : une panne d'appli alerterait déjà par resource_unhealthy, et elle
  # consommerait le délai de cette règle, masquant une panne de la BBOX ou du NAS.
  health_check_ids = each.key == "health_check_unhealthy" ? [for probe in pangolin_health_check.lan : probe.id] : null

  webhook_actions = [{
    url          = "https://${pangolin_resource.website["ntfy"].full_domain}/"
    auth_type    = "bearer"
    bearer_token = local.ntfy_uptime_kuma_token
    body_template = jsonencode({
      topic   = local.alert_ntfy_topic
      title   = "Pangolin : ${each.value.name}"
      message = "${each.value.message}\nQuoi faire : ${local.alert_docs_url}${each.value.page}"
      tags    = ["warning"]
      # Comme le canal ntfy d'Uptime Kuma (website_ntfy.tf) : un son, sans passer
      # outre le mode Ne pas déranger.
      priority = 4
    })
  }]
}

# Courriel aux changements de santé d'une ressource : malgré son nom,
# resource_toggle suit healthy, unhealthy, degraded et unknown (resourceEvents.ts),
# pas l'activation d'une ressource. Faite à la main dans l'UI, importée (id 3, voir
# README). Elle passe par Pangolin, pas par ntfy : le site proxmox-docker hors
# ligne ne l'empêche pas, mais Pangolin tombé, rien ne part. Le délai évite un
# courriel par ressource quand un site tombe : seul le premier part, et il ne nomme
# qu'une ressource. Il vaut pour toute la règle et tout événement, retours à la
# normale compris, et compte même si l'envoi a échoué : une panne de moins de 5
# minutes n'annonce pas son retour, et une panne qui suit le retour d'une autre
# dans ces 5 minutes n'envoie rien. user_ids : le compte Admin destinataire, un
# identifiant opaque (pas d'e-mail dans ce dépôt public).
resource "pangolin_alert_rule" "resource_toggle" {
  name             = "Ressource Alerts"
  event_type       = "resource_toggle"
  enabled          = true
  cooldown_seconds = 300
  all_resources    = true
  user_ids         = ["agxy5o5qekx2nkx"]
}
