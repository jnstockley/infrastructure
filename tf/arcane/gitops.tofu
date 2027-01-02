locals {
  docker_root = "${path.module}/../../docker"

  # Controllers are bootstrapped separately from Arcane's application syncs.
  excluded_stacks = toset(["arcane", "arcane-agent", "doco-cd"])

  # These Compose paths are being handed over to Doco-CD.
  excluded_compose_paths = toset([
    "docker/photo-server/airflow/compose.yml",
    "docker/photo-server/beszel/compose.yml",
    "docker/photo-server/bitwarden/compose.yml",
    "docker/photo-server/forgejo/compose.yml",
    "docker/photo-server/immich/compose.yml",
    "docker/photo-server/jellyfin/compose.yml",
    "docker/photo-server/mcp-hub/compose.yml",
    "docker/photo-server/mend/compose.yml",
    "docker/photo-server/monopolygo-rewards/compose.yml",
    "docker/photo-server/paperless/compose.yml",
    "docker/photo-server/pve-ups/compose.yml",
    "docker/photo-server/syncthing/compose.yml",
    "docker/photo-server/unifi-mcp/compose.yml",
    "docker/photo-server/unifi-toolkit/compose.yml",
    "docker/photo-server/uptime-kuma/compose.yml",
    "docker/photo-server/wg-easy/compose.yml",
  ])

  compose_files = merge([
    for host in local.hosts : {
      for path in fileset("${local.docker_root}/${host}", "*/compose.yml") :
      "docker/${host}/${path}" => yamldecode(file("${local.docker_root}/${host}/${path}"))
    }
  ]...)

  stacks = {
    for path, compose in local.compose_files : path => {
      host         = split("/", path)[1]
      name         = basename(dirname(path))
      project_name = coalesce(try(compose.name, null), basename(dirname(path)))
    }
    if !contains(local.excluded_compose_paths, path) && !contains(local.excluded_stacks, basename(dirname(path))) && !try(contains(local.excluded_stacks, compose.name), false)
  }
}

# OpenTofu cannot target a for_each instance directly with a removed block.
moved {
  from = arcane_gitops_sync.stack["docker/photo-server/monopolygo-rewards/compose.yml"]
  to   = arcane_gitops_sync.monopolygo_rewards_handoff
}

removed {
  from = arcane_gitops_sync.monopolygo_rewards_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/pve-ups/compose.yml"]
  to   = arcane_gitops_sync.pve_ups_handoff
}

removed {
  from = arcane_gitops_sync.pve_ups_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/unifi-mcp/compose.yml"]
  to   = arcane_gitops_sync.unifi_mcp_handoff
}

removed {
  from = arcane_gitops_sync.unifi_mcp_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/jellyfin/compose.yml"]
  to   = arcane_gitops_sync.jellyfin_handoff
}

removed {
  from = arcane_gitops_sync.jellyfin_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/unifi-toolkit/compose.yml"]
  to   = arcane_gitops_sync.unifi_toolkit_handoff
}

removed {
  from = arcane_gitops_sync.unifi_toolkit_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/mcp-hub/compose.yml"]
  to   = arcane_gitops_sync.mcp_hub_handoff
}

removed {
  from = arcane_gitops_sync.mcp_hub_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/forgejo/compose.yml"]
  to   = arcane_gitops_sync.forgejo_handoff
}

removed {
  from = arcane_gitops_sync.forgejo_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/syncthing/compose.yml"]
  to   = arcane_gitops_sync.syncthing_handoff
}

removed {
  from = arcane_gitops_sync.syncthing_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/beszel/compose.yml"]
  to   = arcane_gitops_sync.beszel_handoff
}

removed {
  from = arcane_gitops_sync.beszel_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/uptime-kuma/compose.yml"]
  to   = arcane_gitops_sync.uptime_kuma_handoff
}

removed {
  from = arcane_gitops_sync.uptime_kuma_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/mend/compose.yml"]
  to   = arcane_gitops_sync.mend_handoff
}

removed {
  from = arcane_gitops_sync.mend_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/bitwarden/compose.yml"]
  to   = arcane_gitops_sync.bitwarden_handoff
}

removed {
  from = arcane_gitops_sync.bitwarden_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/paperless/compose.yml"]
  to   = arcane_gitops_sync.paperless_handoff
}

removed {
  from = arcane_gitops_sync.paperless_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/airflow/compose.yml"]
  to   = arcane_gitops_sync.airflow_handoff
}

removed {
  from = arcane_gitops_sync.airflow_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/wg-easy/compose.yml"]
  to   = arcane_gitops_sync.wg_easy_handoff
}

removed {
  from = arcane_gitops_sync.wg_easy_handoff

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/photo-server/immich/compose.yml"]
  to   = arcane_gitops_sync.immich_handoff
}

removed {
  from = arcane_gitops_sync.immich_handoff

  lifecycle {
    destroy = false
  }
}

resource "arcane_gitops_sync" "stack" {
  for_each = local.stacks

  environment_id      = try(arcane_environment.host[each.value.host].id, null)
  name                = each.value.name
  project_name        = each.value.project_name
  repository_id       = arcane_git_repository.infrastructure.id
  compose_path        = each.key
  branch              = "main"
  mode                = "deploy"
  target_type         = "project"
  auto_sync           = true
  sync_interval       = 5
  sync_directory      = true
  redeploy_after_sync = false
  start_project       = true
  fail_if_name_exists = true

  lifecycle {
    prevent_destroy = true

    precondition {
      condition = (
        can(regex("^[a-z0-9][a-z0-9_-]*$", each.value.project_name)) &&
        length([
          for stack in values(local.stacks) : stack
          if stack.host == each.value.host && stack.project_name == each.value.project_name
        ]) == 1
      )
      error_message = "Compose project names must be valid and unique within each Arcane environment."
    }

    postcondition {
      condition     = self.project_id != null && self.project_id != ""
      error_message = "Git Sync ${each.key} has no Arcane project. Check the initial pull in Arcane, retry it, and start the project before continuing."
    }
  }
}
