output "pages_subdomain" {
  description = "Sous-domaine pages.dev du projet"
  value       = cloudflare_pages_project.ardoise.subdomain
}

output "web_analytics_site_tag" {
  description = "Identifiant du site Web Analytics (tableau de bord, API GraphQL)"
  value       = cloudflare_web_analytics_site.ardoise.site_tag
}

output "web_analytics_token" {
  description = "Jeton du beacon Web Analytics, à écrire dans site/src/_data/site.json (clé beaconToken) du dépôt ardoise"
  value       = cloudflare_web_analytics_site.ardoise.site_token
}
