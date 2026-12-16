terraform {
  required_providers {
    vultr = {
      source  = "vultr/vultr"
      version = "~> 2.34"
    }
  }
}

variable "regions" {
  type = list(string)
}

variable "ssh_public_key" {
  type = string
}

variable "plan" {
  type    = string
  default = "vc2-1c-1gb"
}

data "vultr_os" "debian" {
  filter {
    name   = "name"
    values = ["Debian 13 x64 (trixie)"]
  }
}

resource "vultr_ssh_key" "darkirc" {
  name    = "darkirc"
  ssh_key = var.ssh_public_key
}

resource "vultr_instance" "darkirc" {
  for_each    = toset(var.regions)
  region      = each.key
  plan        = var.plan
  os_id       = data.vultr_os.debian.id
  label       = "darkirc-${each.key}"
  hostname    = "darkirc-${each.key}"
  enable_ipv6 = true
  backups     = "disabled"
  ssh_key_ids = [vultr_ssh_key.darkirc.id]
}

output "hosts" {
  value = join("\n", [for i in vultr_instance.darkirc : i.main_ip])
}
