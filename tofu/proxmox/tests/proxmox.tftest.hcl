# Tests du module tofu/proxmox : VM Docker (toutes les apps) et LXC Newt.
#
# Aucun backend, aucun credential, aucune clé SOPS : tous les providers sont
# mockés et la data source SOPS est surchargée. Les variables viennent de
# terraform.tfvars, chargé automatiquement par `tofu test`.
#
# Les valeurs calculées d'un provider mocké sont inconnues au plan : les
# assertions ne portent que sur des valeurs issues de la configuration.

variables {
  state_encryption_passphrase = "tofu-test-passphrase-not-a-secret"
}

# Le provider valide dès le plan que les file_id référencés ont la forme
# `datastore:type/fichier` : les identifiants aléatoires du mock ne passent pas.
mock_provider "proxmox" {
  mock_resource "proxmox_download_file" {
    defaults = {
      id = "local:iso/mock-image.img"
    }
  }

  mock_resource "proxmox_virtual_environment_file" {
    defaults = {
      id = "local:snippets/mock-cloud-init.yaml"
    }
  }
}
mock_provider "sops" {}
mock_provider "random" {}

# Toutes les clés lues par secrets.tf.
override_data {
  target = data.sops_file.secrets
  values = {
    data = {
      PROXMOX_TOKEN = "fake@pve!tofu=00000000-0000-0000-0000-000000000000"
    }
  }
}

# Doctrine de AGENTS.md : 3 cœurs / 12 GiB, sur le SSD de l'hôte ; les mem_limit des
# composes sont calibrées sur cette RAM fixe.
run "docker_vm_sizing" {
  command = plan

  assert {
    condition     = proxmox_virtual_environment_vm.docker.cpu[0].cores == 3
    error_message = "La VM Docker doit avoir 3 cœurs (doctrine de ressources de AGENTS.md)."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.memory[0].dedicated == 12288
    error_message = "La VM Docker doit avoir 12 GiB de RAM (doctrine de ressources de AGENTS.md)."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.memory[0].floating == 0
    error_message = "Le ballooning de la VM Docker doit rester désactivé : les mem_limit sont calibrées sur une RAM fixe."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.disk[0].ssd == false
    error_message = "Disque virtio-blk : Proxmox n'y propose pas l'émulation SSD, laisser ssd = false."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.disk[0].discard == "on"
    error_message = "Le TRIM de la VM Docker (fstrim.timer) passe par discard = on jusqu'au SSD de l'hôte."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.disk[0].iothread == true && proxmox_virtual_environment_vm.docker.disk[0].interface == "virtio0"
    error_message = "Le disque de la VM Docker doit rester en virtio0 avec iothread."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.agent[0].enabled == true
    error_message = "Le qemu-guest-agent doit rester activé (adresses observées lues par ansible/inventory/proxmox.py)."
  }
}

# L'image cloud Debian démarre avec console=ttyS0 : sans port série,
# serial-getty@ttyS0 échoue en boucle. Et le provider ne doit jamais éteindre
# la VM de lui-même pour appliquer un changement (défaut : true).
run "docker_vm_serial_console_without_unattended_reboot" {
  command = plan

  assert {
    condition     = length(proxmox_virtual_environment_vm.docker.serial_device) == 1 && proxmox_virtual_environment_vm.docker.serial_device[0].device == "socket"
    error_message = "La VM Docker doit avoir un port série serial0 en socket (console=ttyS0 de l'image cloud Debian)."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.reboot_after_update == false
    error_message = "reboot_after_update doit rester false : le provider éteindrait la VM Docker (toutes les applis) pour appliquer un changement."
  }

  assert {
    condition     = length(proxmox_virtual_environment_vm.docker.vga) == 0
    error_message = "L'écran VGA par défaut (console noVNC) reste : un vga { type = \"serial0\" } supprimerait l'écran."
  }
}

# ansible/inventory/proxmox.py nomme l'hôte d'après `name` et prend en priorité
# l'adresse statique du cloud-init ip_config, si elle est dans le LAN.
run "docker_vm_matches_inventory" {
  command = plan

  assert {
    condition     = proxmox_virtual_environment_vm.docker.name == "docker"
    error_message = "La VM Docker doit s'appeler docker : c'est le nom d'hôte de l'inventaire proxmox.py (host_vars/docker, hosts: docker)."
  }

  assert {
    condition     = fileexists("${path.module}/../../ansible/host_vars/${proxmox_virtual_environment_vm.docker.name}/variables.yaml")
    error_message = "Le nom de la VM Docker doit correspondre à son dossier ansible/host_vars/."
  }

  assert {
    condition     = strcontains(file("${path.module}/../../ansible/docker.yml"), "hosts: \"{{ drill_target | default('${proxmox_virtual_environment_vm.docker.name}') }}\"")
    error_message = "Le nom de la VM Docker doit être celui que vise ansible/docker.yml par défaut (drill_target vise la copie jetable)."
  }

  assert {
    condition     = can(cidrhost(proxmox_virtual_environment_vm.docker.initialization[0].ip_config[0].ipv4[0].address, 0))
    error_message = "L'adresse de la VM Docker doit être statique (CIDR), pas dhcp : proxmox.py la préfère à l'adresse observée."
  }

  assert {
    condition     = cidrcontains("192.168.0.0/16", split("/", proxmox_virtual_environment_vm.docker.initialization[0].ip_config[0].ipv4[0].address)[0])
    error_message = "L'adresse de la VM Docker doit être dans le LAN_CIDR par défaut de proxmox.py (192.168.0.0/16)."
  }

  assert {
    condition     = cidrcontains(proxmox_virtual_environment_vm.docker.initialization[0].ip_config[0].ipv4[0].address, proxmox_virtual_environment_vm.docker.initialization[0].ip_config[0].ipv4[0].gateway)
    error_message = "La passerelle de la VM Docker doit être dans son sous-réseau."
  }

  assert {
    condition     = proxmox_virtual_environment_vm.docker.node_name == var.proxmox_node
    error_message = "La VM Docker doit être sur le nœud var.proxmox_node."
  }
}

run "docker_vm_cloud_init" {
  command = plan

  assert {
    condition     = strcontains(proxmox_virtual_environment_file.docker_user_config.source_raw[0].data, "- name: sylvain")
    error_message = "Le cloud-init de la VM Docker doit créer l'utilisateur sylvain (utilisateur SSH d'Ansible)."
  }

  assert {
    condition     = strcontains(proxmox_virtual_environment_file.docker_user_config.source_raw[0].data, trimspace(file("${path.module}/../../keys/perso.pub")))
    error_message = "Le cloud-init de la VM Docker doit autoriser keys/perso.pub."
  }

  assert {
    condition     = startswith(trimspace(proxmox_virtual_environment_file.docker_user_config.source_raw[0].data), "#cloud-config") && startswith(trimspace(proxmox_virtual_environment_file.docker_vendor_config.source_raw[0].data), "#cloud-config")
    error_message = "Les snippets user/vendor de la VM Docker doivent être des documents cloud-config."
  }

  assert {
    condition     = strcontains(proxmox_virtual_environment_file.docker_vendor_config.source_raw[0].data, "qemu-guest-agent")
    error_message = "Le vendor-config doit installer le qemu-guest-agent (agent activé sur la VM)."
  }

  assert {
    condition     = proxmox_virtual_environment_file.docker_user_config.content_type == "snippets" && proxmox_virtual_environment_file.docker_vendor_config.content_type == "snippets"
    error_message = "Les fichiers cloud-init doivent être des snippets Proxmox."
  }
}

# L'image cloud Debian est téléchargée par Proxmox : sans somme de contrôle,
# une image corrompue ou altérée passerait.
run "debian_image_is_checksummed" {
  command = plan

  assert {
    condition     = proxmox_download_file.debian_13.checksum_algorithm == "sha512"
    error_message = "L'image Debian 13 doit être vérifiée en SHA-512."
  }

  assert {
    condition     = can(regex("^[0-9a-f]{128}$", proxmox_download_file.debian_13.checksum))
    error_message = "La somme de contrôle de l'image Debian 13 doit être un SHA-512 hexadécimal (128 caractères), pas vide."
  }

  assert {
    condition     = startswith(proxmox_download_file.debian_13.url, "https://")
    error_message = "L'image Debian 13 doit être téléchargée en https."
  }
}

# Le gabarit LXC arrive en http (voir le README du module) : la somme est sa
# seule garantie d'intégrité.
run "lxc_template_is_checksummed" {
  command = plan

  assert {
    condition     = proxmox_download_file.debian.checksum_algorithm == "sha512"
    error_message = "Le gabarit LXC Debian doit être vérifié en SHA-512."
  }

  assert {
    condition     = can(regex("^[0-9a-f]{128}$", proxmox_download_file.debian.checksum))
    error_message = "La somme de contrôle du gabarit LXC doit être un SHA-512 hexadécimal (128 caractères), pas vide."
  }

  # Lu dans le fichier : un plan mocké ne montre pas le lifecycle.
  assert {
    condition     = can(regex("(?m)^\\s*ignore_changes\\s*=\\s*\\[operating_system\\[0\\]\\.template_file_id\\]", file("${path.module}/proxmox_newt_lxc.tf")))
    error_message = "Le LXC Newt doit ignorer template_file_id : remplacer le téléchargement du gabarit recréerait le conteneur."
  }
}

run "newt_lxc" {
  command = plan

  assert {
    condition     = proxmox_virtual_environment_container.newt.unprivileged == true
    error_message = "Le LXC Newt doit rester non privilégié."
  }

  assert {
    condition     = proxmox_virtual_environment_container.newt.features[0].nesting == false
    error_message = "Le nesting doit rester désactivé sur le LXC Newt."
  }

  assert {
    condition     = proxmox_virtual_environment_container.newt.vm_id == var.newt_lxc.vm_id
    error_message = "Le LXC Newt doit garder l'ID var.newt_lxc.vm_id."
  }

  assert {
    condition     = contains(proxmox_virtual_environment_container.newt.initialization[0].user_account[0].keys, trimspace(file("${path.module}/../../keys/perso.pub")))
    error_message = "Le LXC Newt doit autoriser keys/perso.pub."
  }

  assert {
    condition     = cidrcontains("192.168.0.0/16", split("/", proxmox_virtual_environment_container.newt.initialization[0].ip_config[0].ipv4[0].address)[0])
    error_message = "L'adresse du LXC Newt doit être statique et dans le LAN (192.168.0.0/16)."
  }

  assert {
    condition     = split("/", proxmox_virtual_environment_container.newt.initialization[0].ip_config[0].ipv4[0].address)[0] != split("/", proxmox_virtual_environment_vm.docker.initialization[0].ip_config[0].ipv4[0].address)[0]
    error_message = "Le LXC Newt et la VM Docker ne doivent pas avoir la même adresse IP."
  }
}

# Les sauvegardes vzdump vont sur le NAS, plus sur la racine de l'hôte
# (backup.tf) : le storage doit viser un export que nas.yml publie pour l'IP de
# l'hôte Proxmox (inventory/hosts), sinon le NAS refuse le montage.
run "vzdump_on_nas" {
  command = plan

  assert {
    condition     = proxmox_backup_job.nightly.storage == proxmox_storage_nfs.nas_backup.id
    error_message = "Le job vzdump doit écrire sur le storage NFS du NAS, pas sur `local` (racine de l'hôte)."
  }

  assert {
    condition     = proxmox_storage_nfs.nas_backup.server == regex("(?m)^nas ansible_host=([0-9.]+)", file("${path.module}/../../ansible/inventory/hosts"))[0]
    error_message = "Le storage nas-backup doit viser l'IP du NAS de ansible/inventory/hosts."
  }

  assert {
    condition = anytrue([
      for e in yamldecode(file("${path.module}/../../ansible/host_vars/nas/variables.yaml")).nas_nfs_exports :
      e.path == proxmox_storage_nfs.nas_backup.export && e.clients == [regex("(?m)^pve ansible_host=([0-9.]+)", file("${path.module}/../../ansible/inventory/hosts"))[0]]
    ])
    error_message = "ansible/host_vars/nas doit exporter var.nas_backup.export pour la seule IP de l'hôte Proxmox (ansible/inventory/hosts)."
  }

  assert {
    condition     = proxmox_storage_nfs.nas_backup.options == "vers=3" && proxmox_storage_nfs.nas_backup.content == toset(["backup"])
    error_message = "Le storage nas-backup ne porte que des sauvegardes, en NFSv3 (seule version servie par UGOS)."
  }

  assert {
    condition     = lookup(proxmox_backup_job.nightly.prune_backups, "keep-last", "") == tostring(proxmox_storage_nfs.nas_backup.backups.keep_last)
    error_message = "Le job et le storage doivent garder la même rétention."
  }

  assert {
    condition     = proxmox_backup_job.nightly.fleecing.enabled == true && proxmox_backup_job.nightly.fleecing.storage == var.docker_vm.storage && proxmox_backup_job.nightly.fleecing.storage != proxmox_storage_nfs.nas_backup.id
    error_message = "Le fleecing du job doit rester activé, sur le storage local du disque de la VM docker, jamais sur le NFS du NAS."
  }

  assert {
    condition = proxmox_backup_job.nightly.tmpdir == null && anytrue([
      for t in yamldecode(file("${path.module}/../../ansible/pve.yml"))[0].tasks :
      try(t["ansible.builtin.lineinfile"].path == "/etc/vzdump.conf" && t["ansible.builtin.lineinfile"].line == "tmpdir: /var/tmp", false)
    ])
    error_message = "Le dossier temporaire de vzdump doit rester local (sur le NFS, le tar du LXC non privilégié ne peut pas l'ouvrir), posé par pve.yml dans /etc/vzdump.conf : l'API refuse tmpdir à un jeton."
  }
}

# Contrôleur de déploiement (ADR 0043) : l'IP de l'inventaire, et jamais la clé
# que détient GitHub.
run "deployer_lxc" {
  command = plan

  assert {
    condition     = proxmox_virtual_environment_container.deployer.initialization[0].ip_config[0].ipv4[0].address == "${regex("(?m)^deployer ansible_host=([0-9.]+)", file("${path.module}/../../ansible/inventory/hosts"))[0]}/24"
    error_message = "L'adresse du LXC deployer doit être celle de ansible/inventory/hosts."
  }

  assert {
    condition     = proxmox_virtual_environment_container.deployer.unprivileged == true && proxmox_virtual_environment_container.deployer.features[0].nesting == false
    error_message = "Le LXC deployer doit rester non privilégié, sans nesting."
  }

  assert {
    condition = (
      can(regex(yamldecode(file("${path.module}/../../ansible/host_vars/deployer/variables.yaml")).setup_refused_key, "/x/keys/github-actions.pub"))
      && fileexists("${path.module}/../../keys/github-actions.pub")
      && strcontains(file("${path.module}/../../ansible/00-setup.yaml"), "reject('search', setup_refused_key | default('^$', true))")
    )
    error_message = "00-setup.yaml ne doit pas poser keys/github-actions.pub sur le contrôleur (setup_refused_key)."
  }
}
