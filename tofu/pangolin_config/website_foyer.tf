# Resource, target and monitors: local.websites (websites.tf).
#
# The household's page (role foyer): the state of the apps in plain words,
# what to do when something breaks, and a form that warns Sylvain through
# ntfy. Behind the SSO, for the household (Pocket ID group `foyer`, one per
# Pangolin role). On the Pangolin VM, not at home: it must answer when the
# house is cut, which is when it is read. Same shape as ntfy: the target is
# the container itself on the instance's `local` site, no Newt and no Pangolin
# probe (websites.tf, hc_enabled); the Uptime Kuma monitor probes it through
# the healthcheck access token like every other app. No backup: the only state
# is the time each app was first seen down, rebuilt at the next probe.
#
# The name of the page is the subdomain below and `foyer_domain` in
# ansible/roles/foyer/defaults/main.yml (the origin its form accepts): change
# both together.
locals {
  foyer_website = {
    name      = "Foyer"
    subdomain = "maison"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "foyer"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Page de la maison : l'état des applis du foyer"
      icon        = "mdi-home-outline"
    }

    target = {
      site_id = pangolin_site.pangolin.id
      ip      = "foyer"
      port    = 8080
      # Answers 200 without touching Uptime Kuma. Kept for the day the target
      # goes back behind a Newt: no probe runs on a local site.
      hc_path = "/healthz"
    }
  }
}
