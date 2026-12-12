# Resource, target and monitors: local.websites (websites.tf).
#
# Public demonstration of Ardoise (ADR 0042), on the demo server next to the
# Flip Planning demo (site demo-planning, ansible/demo-planning.yml): the same
# role and image as the household's instance, started with -demo and
# -dev-user. Every visitor is the one account `demo`: nothing to sign in to,
# invented data reset every hour, no attachment, no file import, no ntfy, no
# Pocket ID, no backup. It is what a store reviewer or a curious visitor
# points the Android app at.
locals {
  demo_ardoise_website = {
    name      = "Demo Ardoise"
    subdomain = "demo-ardoise"
    domain_id = local.domain_ids["sylvain.dev"]

    # Public, open to every country (rule below), no SSO and so no role: the
    # instance holds invented data only and trusts no header.
    sso     = false
    enabled = true
    # No account on a probe: /status.php answers without touching the database.
    monitor_path = "/status.php"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      title       = "Démo Ardoise"
      group       = "Vie perso"
      description = "Démo publique d'Ardoise, données inventées"
      icon        = "mdi-cash-multiple"
    }

    target = {
      site_id = pangolin_site.demo_planning.id
      ip      = "ardoise" # container_name, ansible/roles/ardoise
      port    = 8080
      hc_path = "/status.php"
    }
  }
}

# Open to every country: a PASS on every path skips the country rules (FR and DE
# only, rules.tf) and keeps Pangolin's authentication, which this resource has
# none of (sso = false). Priority 3 like the Flip Planning demo's. Not an
# ACCEPT: every ACCEPT goes through local.path_bypasses.
resource "pangolin_resource_rule" "demo_ardoise_worldwide" {
  resource_id = pangolin_resource.website["demo_ardoise"].id
  action      = "PASS"
  match       = "PATH"
  value       = "/*"
  priority    = 3
  enabled     = true
}

# Remise à zéro de la démonstration (ardoise-demo-reset.timer, rôle ardoise,
# demo-planning.yml) : un succès pousse ici. Une remise ratée laisse en ligne
# ce que les visiteurs ont saisi, ou la démonstration arrêtée. Trois heures et
# quart : deux passages manqués passent, pas trois.
resource "uptimekuma_monitor_push" "cron_demo_ardoise_reset" {
  name = "Reset ${pangolin_resource.website["demo_ardoise"].name}"

  # Not a backup: grouped with the healthchecks. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.self_hosted.id

  interval = 60 * 195

  retry_interval = 20
  active         = true
  tags           = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.alert_notification_ids
}

output "uptime_cron_demo_ardoise_reset_url" {
  description = "DEMO ARDOISE - URL push de la remise à zéro (ardoise-demo-reset)"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.cron_demo_ardoise_reset.push_token}"
  sensitive   = true
}
