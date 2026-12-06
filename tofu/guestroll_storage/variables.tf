variable "bucket_name" {
  description = "Bucket S3 OVH des fichiers de Guestroll (guestroll_s3_bucket du rôle Ansible guestroll)"
  type        = string
  default     = "guestroll-sylvain"
}

variable "region_name" {
  description = "Région OVH Object Storage. EU-WEST-PAR est la seule région 3-AZ : le bucket est répliqué sur 3 zones."
  type        = string
  default     = "EU-WEST-PAR"
}

variable "noncurrent_days" {
  description = "Jours pendant lesquels une photo supprimée ou écrasée se rattrape (version non courante), avant son expiration."
  type        = number
  default     = 30
}

# TF_VAR_state_encryption_passphrase : clé de secrets/secrets.sops.yaml, que
# mise charge dans l'environnement. Les tests en donnent une factice.
variable "state_encryption_passphrase" {
  description = "Passphrase PBKDF2 du chiffrement du state (la même que tofu/pangolin, tofu/github et tofu/s3_state)"
  type        = string
  sensitive   = true
}

variable "backup_bucket_name" {
  description = "Bucket S3 OVH des sauvegardes planifiées de Guestroll (guestroll_app_backup_s3_bucket du rôle Ansible guestroll)"
  type        = string
  default     = "guestroll-backup-sylvain"
}
