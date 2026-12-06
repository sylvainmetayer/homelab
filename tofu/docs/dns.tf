# La zone sylvain.cloud est chez OVH, avec un joker *.sylvain.cloud vers
# Pangolin (tofu/dns/pangolin.tf) : cet enregistrement explicite le
# court-circuite : sans lui, docs.sylvain.cloud retombe sur Pangolin.
# subdomain du projet = <nom>.pages.dev, ou <nom>-xxx.pages.dev si le nom est pris.
resource "ovh_domain_zone_record" "docs" {
  zone      = var.domain_zone
  subdomain = var.subdomain
  fieldtype = "CNAME"
  ttl       = 300
  target    = "${cloudflare_pages_project.docs.subdomain}."
}
