# HolyArrs à l'essai (ansible/roles/mediamanager, derrière gluetun, sur le NAS)
# en HTTPS : https://holyarrs.sylvain.cloud (ou :8443), servi par le Traefik du
# NAS comme mediamanager.sylvain.cloud (mediamanager.tf) : A privé vers le NAS,
# qui prime sur le joker *.sylvain.cloud, client Pangolin dehors
# (pangolin_site_resource.holyarrs, site nas, rôle mediamanager-admin), Blocky
# le laisse passer (blocky_rebinding_allowed_domains).
resource "ovh_domain_zone_record" "holyarrs" {
  zone      = "sylvain.cloud"
  subdomain = "holyarrs"
  fieldtype = "A"
  ttl       = 300
  target    = "192.168.1.137"
}
