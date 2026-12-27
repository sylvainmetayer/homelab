# kdvc.sylvain.dev : projet Cloudflare Pages, domaine, et CNAME OVH qui
# court-circuite le joker *.sylvain.dev vers Pangolin.

variables {
  state_encryption_passphrase = "tofu-test-passphrase-not-a-secret"
}

mock_provider "cloudflare" {}
mock_provider "ovh" {}
mock_provider "sops" {}

override_data {
  target = data.sops_file.secrets
  values = {
    data = {
      CLOUDFLARE_API_TOKEN  = "fake-cloudflare-token"
      CLOUDFLARE_ACCOUNT_ID = "0123456789abcdef0123456789abcdef"
    }
  }
}

# Attribué par Cloudflare : connu au plan pour vérifier la cible du CNAME.
override_resource {
  target = cloudflare_pages_project.kdvc
  values = {
    subdomain = "kdvc-3f1.pages.dev"
  }
}

run "projet_pages" {
  command = plan

  assert {
    condition = (
      cloudflare_pages_project.kdvc.source.config.repo_name == "kdrive-version-cleaner" &&
      cloudflare_pages_project.kdvc.source.config.production_branch == "main"
    )
    error_message = "Le projet Pages doit publier main du dépôt kdrive-version-cleaner."
  }

  # La version et les liens de téléchargement viennent de Cargo.toml : sans
  # lui, une nouvelle version laisse le site sur l'ancienne.
  assert {
    condition     = toset(cloudflare_pages_project.kdvc.source.config.path_includes) == toset(["site/*", "Cargo.toml"])
    error_message = "site/ et Cargo.toml, et eux seuls, doivent déclencher un build."
  }

  assert {
    condition = (
      cloudflare_pages_project.kdvc.build_config.build_command == "npm test" &&
      cloudflare_pages_project.kdvc.build_config.destination_dir == "_site" &&
      cloudflare_pages_project.kdvc.build_config.root_dir == "site"
    )
    error_message = "Build Pages : npm test, dossier racine site, sortie _site."
  }
}

run "nom_de_domaine" {
  command = plan

  assert {
    condition     = cloudflare_pages_domain.kdvc.name == "kdvc.sylvain.dev"
    error_message = "Le domaine personnalisé doit être kdvc.sylvain.dev."
  }

  # Sans le point final, OVH complète la cible avec la zone.
  assert {
    condition = (
      ovh_domain_zone_record.kdvc.zone == "sylvain.dev" &&
      ovh_domain_zone_record.kdvc.subdomain == "kdvc" &&
      ovh_domain_zone_record.kdvc.fieldtype == "CNAME" &&
      ovh_domain_zone_record.kdvc.target == "kdvc-3f1.pages.dev."
    )
    error_message = "kdvc.sylvain.dev doit être un CNAME vers le sous-domaine pages.dev du projet, terminé par un point."
  }
}
