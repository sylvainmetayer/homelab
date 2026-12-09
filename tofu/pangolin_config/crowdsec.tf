# Hôtes derrière le SSO, pour la liste blanche CrowdSec de Pangolin (rôle
# pangolin, homelab-whitelist.yaml.j2, lu par pangolin.yaml) : une requête qui
# y atteint l'app (OriginStatus > 0 dans le journal de Traefik) a passé le mur
# SSO, ou porte un jeton d'accès Pangolin, ou vient de la maison (ACCEPT par IP,
# déjà en liste blanche). Personne sans session n'y arrive, sauf sous un chemin
# ouvert à tous (ACCEPT de local.path_bypasses) : ceux-là partent avec l'hôte et
# restent comptés par CrowdSec. Les règles PASS ne passent pas le SSO.
output "crowdsec_sso_hosts" {
  description = "SSO-protected hosts and their open (ACCEPT) path patterns, for the CrowdSec whitelist of the pangolin role."
  value = [
    for key, website in local.websites : {
      host       = pangolin_resource.website[key].full_domain
      open_paths = sort(keys(lookup(local.path_bypasses, website.name, {})))
    }
    if pangolin_resource.website[key].sso && lookup(website, "enabled", true)
  ]
}
