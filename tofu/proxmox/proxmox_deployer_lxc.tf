# LXC du contrôleur de déploiement (ADR 0043, ansible/deployer.yml). Seul sur
# sa machine : il détiendra un jour les clés que GitHub a aujourd'hui. Sans
# donnée à garder (il se recrée), donc ni prevent_destroy ni vzdump. Pas de mot
# de passe : console par `pct enter 201`.
resource "proxmox_virtual_environment_container" "deployer" {
  node_name = var.proxmox_node
  vm_id     = 201

  initialization {
    hostname = "deployer"

    ip_config {
      ipv4 {
        address = "192.168.1.201/24"
        gateway = "192.168.1.254"
      }
    }

    user_account {
      keys = [trimspace(file("${path.root}/../../keys/perso.pub"))]
    }
  }

  operating_system {
    template_file_id = proxmox_download_file.debian.id
    type             = "debian"
  }

  cpu {
    cores = 1
  }

  # Un plafond, pas une réservation ; à recaler sur la mesure de l'étape 1.
  memory {
    dedicated = 1024
  }

  disk {
    datastore_id = var.newt_lxc.storage
    size         = 10
  }

  network_interface {
    name   = "eth0"
    bridge = var.newt_lxc.bridge
  }

  unprivileged = true
  features {
    nesting = false
  }

  # Après la VM docker et le LXC newt : rien ne dépend de lui.
  startup {
    order = 4
  }

  tags = ["managed-by-opentofu", "homelab", "deployer"]

  # Comme le LXC newt : retélécharger le gabarit ne doit pas recréer celui-ci.
  lifecycle {
    ignore_changes = [operating_system[0].template_file_id]
  }
}
