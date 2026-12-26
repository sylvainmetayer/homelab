variable "bucket_name" {
  description = "Bucket S3 OVH de la copie froide des films et séries (media_cold_s3_bucket du rôle Ansible media_cold)"
  type        = string
  default     = "media-froid-sylvain"
}

variable "region_name" {
  description = "Région OVH Object Storage. EU-WEST-PAR est la seule où existe la classe Cold Archive (DEEP_ARCHIVE), répliquée sur 3 zones."
  type        = string
  default     = "EU-WEST-PAR"
}

# TF_VAR_state_encryption_passphrase : clé de secrets/secrets.sops.yaml, que
# mise charge dans l'environnement. Les tests en donnent une factice.
variable "state_encryption_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement du state (la même que tofu/pangolin, tofu/github et tofu/s3_state)"
  type        = string
  sensitive   = true
}
