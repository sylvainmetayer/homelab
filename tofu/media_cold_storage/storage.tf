# Copie froide, hors de la maison, des médias (partage media) du NAS, rôle Ansible
# media_cold (ADR 0043). Un bucket ordinaire : la classe Cold Archive est celle
# des objets, que rclone envoie en DEEP_ARCHIVE (storage_class du remote). Aucun
# cycle de vie : les objets partent directement dans la classe, et la ressource
# demanderait un jeton OVH renouvelé (LIFECYCLE_BUCKETS de ovh_credentials.py).
#
# Versionné : un film remplacé garde son ancienne version ; si une clé
# volée en écrasait un, l'original resterait (elle ne peut supprimer aucune
# version, user.tf). Facturé seulement pour ce qui est écrasé. Pas de SSE : les noms
# et les contenus sont déjà chiffrés par rclone (crypt) avant d'arriver.
resource "ovh_cloud_project_storage" "media_cold" {
  service_name = local.ovh_service_name
  region_name  = var.region_name
  name         = var.bucket_name

  versioning = {
    status = "enabled"
  }

  # Les films n'ont pas d'autre copie hors de la maison : un remplacement du
  # bucket la perdrait (et 180 jours minimum sont facturés par objet).
  lifecycle {
    prevent_destroy = true
  }
}
