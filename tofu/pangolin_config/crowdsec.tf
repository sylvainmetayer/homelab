# Hôtes derrière le SSO, pour la liste blanche CrowdSec de Pangolin (rôle
# pangolin, homelab-whitelist.yaml.j2, lu par pangolin.yaml) : une requête qui
# y atteint l'app (OriginStatus > 0 dans le journal de Traefik) a passé le mur
# SSO, ou porte un jeton d'accès Pangolin, ou vient de la maison (ACCEPT par IP,
# déjà en liste blanche). Personne sans session n'y arrive, sauf sous un chemin
# ouvert à tous (ACCEPT de local.path_bypasses) : ceux-là partent avec l'hôte et
# restent comptés par CrowdSec. Les règles PASS ne passent pas le SSO.
#
# Le rôle reconnaît un chemin ouvert à son début (jusqu'au premier `*`) : un
# hôte dont un chemin ouvert n'a pas de début exploitable (`/`, `/*/json` de
# ntfy) n'est pas listé, tout y reste compté.
locals {
  crowdsec_open_paths = {
    for key, website in local.websites : key => sort(keys(lookup(local.path_bypasses, website.name, {})))
  }
}

output "crowdsec_sso_hosts" {
  description = "SSO-protected hosts and their open (ACCEPT) path patterns, for the CrowdSec whitelist of the pangolin role."
  value = [
    for key, website in local.websites : {
      host       = pangolin_resource.website[key].full_domain
      open_paths = local.crowdsec_open_paths[key]
    }
    if pangolin_resource.website[key].sso && pangolin_resource.website[key].enabled && alltrue([
      for path in local.crowdsec_open_paths[key] : length(split("*", path)[0]) > 1
    ])
  ]

  # Le début d'un chemin ouvert part dans une chaîne entre apostrophes.
  precondition {
    condition     = alltrue(flatten([for paths in values(local.path_bypasses) : [for path in keys(paths) : !strcontains(path, "'")]]))
    error_message = "A path of local.path_bypasses holds an apostrophe: the CrowdSec whitelist of the pangolin role cannot exclude it."
  }
}
