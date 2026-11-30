output "pages_subdomain" {
  description = "Sous-domaine pages.dev du projet"
  value       = cloudflare_pages_project.planning.subdomain
}

output "web_analytics_site_tag" {
  description = "Identifiant du site Web Analytics (tableau de bord, API GraphQL)"
  value       = cloudflare_web_analytics_site.planning.site_tag
}

output "web_analytics_token" {
  description = "Jeton du beacon Web Analytics, à écrire dans site/src/_data/site.json (clé beaconToken) du dépôt planning-equipes"
  value       = cloudflare_web_analytics_site.planning.site_token
}

output "demo_web_analytics_token" {
  description = "Jeton du beacon Web Analytics de la démo publique, à écrire dans le vars: de l'entrée flip_planning de ansible/demo-planning.yml (flip_planning_cloudflare_web_analytics_token, à la place de la chaîne vide)"
  value       = cloudflare_web_analytics_site.demo.site_token
}
