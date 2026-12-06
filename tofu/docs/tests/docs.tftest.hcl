# docs.sylvain.cloud : le dossier docs/ du dépôt homelab rendu par le site
# Eleventy de docs-site/, projet Cloudflare Pages + domaine, et le CNAME OVH
# qui court-circuite le joker *.sylvain.cloud vers Pangolin.

variables {
  state_encryption_passphrase = "tofu-test-passphrase-not-a-secret"
}

mock_provider "github" {}
mock_provider "cloudflare" {}
mock_provider "ovh" {}
mock_provider "sops" {}

# secrets/secrets.sops.yaml : jeton et compte Cloudflare (secrets.tf).
override_data {
  target = data.sops_file.secrets
  values = {
    data = {
      CLOUDFLARE_API_TOKEN  = "fake-cloudflare-token"
      CLOUDFLARE_ACCOUNT_ID = "0123456789abcdef0123456789abcdef"
    }
  }
}

# Le sous-domaine pages.dev est attribué par Cloudflare (<nom>-xxx.pages.dev
# si le nom est pris) : une valeur réaliste pour que la cible du CNAME soit
# connue au plan.
override_resource {
  target = cloudflare_pages_project.docs
  values = {
    subdomain = "homelab-docs-3f1.pages.dev"
  }
}

run "projet_cloudflare_pages" {
  command = plan

  assert {
    condition     = cloudflare_pages_project.docs.name == "homelab-docs" && cloudflare_pages_project.docs.production_branch == "main"
    error_message = "Le projet Pages doit porter le name de docs-site/wrangler.toml et déployer main en production."
  }

  assert {
    condition = (
      cloudflare_pages_project.docs.source.type == "github" &&
      cloudflare_pages_project.docs.source.config.owner == "sylvainmetayer" &&
      cloudflare_pages_project.docs.source.config.repo_name == "homelab" &&
      cloudflare_pages_project.docs.source.config.production_branch == "main"
    )
    error_message = "Le projet Pages doit être relié au dépôt GitHub sylvainmetayer/homelab, branche main."
  }

  # Un commit d'infra ne doit pas reconstruire le site ; une page ou le site, si.
  assert {
    condition     = cloudflare_pages_project.docs.source.config.path_includes == tolist(["docs/*", "docs-site/*"])
    error_message = "Seuls les changements sous docs/ et docs-site/ doivent déclencher un build Pages."
  }

  assert {
    condition = (
      cloudflare_pages_project.docs.build_config.build_command == "npm run build" &&
      cloudflare_pages_project.docs.build_config.destination_dir == "_site" &&
      cloudflare_pages_project.docs.build_config.root_dir == "docs-site"
    )
    error_message = "Build Pages : npm run build, dossier racine docs-site, sortie _site."
  }

  assert {
    condition     = cloudflare_pages_domain.docs.name == "docs.sylvain.cloud" && cloudflare_pages_domain.docs.project_name == cloudflare_pages_project.docs.name
    error_message = "Le domaine personnalisé docs.sylvain.cloud doit être attaché au projet Pages."
  }
}

run "cname_ovh" {
  command = plan

  assert {
    condition = (
      ovh_domain_zone_record.docs.zone == "sylvain.cloud" &&
      ovh_domain_zone_record.docs.subdomain == "docs" &&
      ovh_domain_zone_record.docs.fieldtype == "CNAME" &&
      ovh_domain_zone_record.docs.target == "homelab-docs-3f1.pages.dev."
    )
    error_message = "docs.sylvain.cloud doit être un CNAME vers le sous-domaine pages.dev du projet."
  }
}

run "app_github_cloudflare" {
  command = plan

  variables {
    cloudflare_github_installation_id = 12345
  }

  assert {
    condition     = length(github_app_installation_repository.cloudflare) == 1 && github_app_installation_repository.cloudflare[0].repository == "homelab"
    error_message = "Avec un ID d'installation, l'app GitHub Cloudflare doit recevoir l'accès au dépôt homelab."
  }
}
