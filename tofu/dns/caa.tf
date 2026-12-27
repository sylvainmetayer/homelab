# CAA (RFC 8659) : quelles autorités peuvent délivrer un certificat pour les
# noms des quatre zones OVH. Procédure et inventaire : docs/runbooks/dmarc.md,
# section « CAA ».
#
# Qui délivre quoi (inventaire du 2026-10-28, openssl s_client et dig ; aucun
# CAA n'existait encore, rien à importer) :
# - Let's Encrypt : Traefik de Pangolin (HTTP-01 par nom hors jokers, DNS-01
#   pour les jokers), Traefik du NAS (DNS-01, media, nas, mediamanager, prowlarr et qbittorrent.sylvain.cloud),
#   et PikaPods pour budget.sylvain.cloud (CNAME posé hors Tofu vers
#   *.pikapod.net, qui ne publie aucun CAA : c'est donc celui de sylvain.cloud
#   qui s'applique ;
#   Let's Encrypt YE1 au 2026-10-28, à revoir si PikaPods change d'autorité).
# - GitHub Pages (*.talks.sylvain.dev) n'est pas concerné : ces noms sont des
#   CNAME vers sylvainmetayer.github.io, dont le CAA (digicert, letsencrypt,
#   sectigo) s'applique à leur place (RFC 8659 §3, le CNAME est suivi).
# - Cloudflare Pages (ref, www, r, planning, ardoise et kdvc.sylvain.dev : tofu/ref,
#   tofu/site, tofu/1y, tofu/planning, tofu/ardoise, tofu/kdvc ; docs.sylvain.cloud :
#   tofu/docs) :
#   Google Trust Services aujourd'hui (WE1), mais Cloudflare choisit seul entre
#   Let's Encrypt, Google Trust Services et SSL.com et peut changer au
#   renouvellement. Ces noms sont des CNAME vers *.pages.dev, qui ne publie
#   aucun CAA : la recherche remonte à l'apex de leur zone (RFC 8659 §3), dont
#   le CAA doit donc autoriser les trois, sinon le renouvellement échoue.
# - Ni les redirections web OVH (HTTP seulement) ni autodiscover/autoconfig
#   (CNAME vers infomaniak.com, certificat au nom d'Infomaniak) ne demandent
#   de certificat pour nos noms.
#
# Jokers (ADR 0031) : *.sylvain.cloud (Traefik de Pangolin et du NAS) et
# *.sylvain.dev (Pangolin), Let's Encrypt en DNS-01 seulement
# (validationmethods, RFC 8657) ; accounturi les réserve aux comptes ACME de
# ces Traefik une fois créés (un issuewild par compte). Ailleurs, issuewild ";"
# les interdit (sans issuewild, les issue s'appliqueraient aussi aux jokers).

locals {
  # Valeurs CAA documentées par Cloudflare
  # (developers.cloudflare.com/ssl/reference/certificate-authorities).
  cloudflare_pages_cas = ["letsencrypt.org", "pki.goog", "ssl.com"]

  caa_issuers = {
    "sylvainmetayer.fr" = ["letsencrypt.org"]
    "sylvain.dev"       = local.cloudflare_pages_cas
    "metayer.dev"       = ["letsencrypt.org"]
    "sylvain.cloud"     = local.cloudflare_pages_cas
  }

  # Comptes ACME (Registration.uri d'acme.json) : résolveur letsencrypt-dns de
  # Pangolin, résolveur letsencrypt du NAS. Un compte recréé (acme.json perdu)
  # est refusé tant que son URI n'est pas ici.
  acme_accounts = {
    pangolin = "https://acme-v02.api.letsencrypt.org/acme/acct/3975811502"
    nas      = "https://acme-v02.api.letsencrypt.org/acme/acct/3917830522"
  }
  wildcard_by_dns = "letsencrypt.org; validationmethods=dns-01; accounturi="

  caa_issuewild = {
    "sylvainmetayer.fr" = [";"]
    "sylvain.dev"       = ["${local.wildcard_by_dns}${local.acme_accounts.pangolin}"]
    "metayer.dev"       = [";"]
    "sylvain.cloud" = [
      "${local.wildcard_by_dns}${local.acme_accounts.pangolin}",
      "${local.wildcard_by_dns}${local.acme_accounts.nas}",
    ]
  }

  caa_records = merge(
    {
      for pair in flatten([
        for zone, cas in local.caa_issuers : [for ca in cas : { zone = zone, ca = ca }]
        ]) : "${pair.zone} issue ${pair.ca}" => {
        zone   = pair.zone
        target = "0 issue \"${pair.ca}\""
      }
    },
    # Clé du premier sans indice : celle des issuewild ";" d'avant les jokers.
    merge([
      for zone, values in local.caa_issuewild : {
        for i, value in values : (i == 0 ? "${zone} issuewild" : "${zone} issuewild ${i}") => {
          zone   = zone
          target = "0 issuewild \"${value}\""
        }
      }
    ]...),
    # Même alias que les rapports DMARC (mail.tf) : déjà public, dédié aux
    # rapports automatiques. Peu de CA l'utilisent, aucun ne s'en sert pour
    # refuser.
    { for zone in keys(local.caa_issuers) : "${zone} iodef" => { zone = zone, target = "0 iodef \"${local.dmarc_rua}\"" } },
  )
}

resource "ovh_domain_zone_record" "caa" {
  for_each = local.caa_records

  zone      = each.value.zone
  subdomain = ""
  fieldtype = "CAA"
  ttl       = 300
  target    = each.value.target
}
