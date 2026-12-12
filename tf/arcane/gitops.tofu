locals {
  docker_root = "${path.module}/../../docker"

  excluded_stacks = toset(["arcane", "arcane-agent"])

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
    if !contains(local.excluded_stacks, basename(dirname(path))) && !try(contains(local.excluded_stacks, compose.name), false)
  }
}

# Forget the existing manager and agent syncs without deleting their projects.
moved {
  from = arcane_gitops_sync.stack["docker/photo-server/arcane/compose.yml"]
  to   = arcane_gitops_sync.excluded_manager
}

removed {
  from = arcane_gitops_sync.excluded_manager

  lifecycle {
    destroy = false
  }
}

moved {
  from = arcane_gitops_sync.stack["docker/racknerd/arcane-agent/compose.yml"]
  to   = arcane_gitops_sync.excluded_agent
}

removed {
  from = arcane_gitops_sync.excluded_agent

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

output "git_syncs" {
  description = "Arcane API endpoint and managed Git Sync IDs by Compose path."
  value = {
    endpoint = var.arcane_endpoint
    stacks = {
      for path, sync in arcane_gitops_sync.stack : path => {
        environment_id = sync.environment_id
        sync_id        = sync.id
      }
    }
  }
}
