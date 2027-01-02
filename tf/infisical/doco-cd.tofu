locals {
  # Register stacks as they migrate and add a host when it needs its own values.
  doco_cd_stacks = {
    airflow            = ["photo-server"]
    beszel             = ["photo-server"]
    bitwarden          = ["photo-server"]
    forgejo            = ["photo-server"]
    immich             = ["photo-server"]
    mcp-hub            = ["photo-server"]
    mend               = ["photo-server"]
    monopolygo-rewards = ["photo-server"]
    paperless          = ["photo-server"]
    unifi-mcp          = ["photo-server"]
    unifi-toolkit      = ["photo-server"]
    uptime-kuma        = ["photo-server"]
    wg-easy            = ["photo-server"]
  }

  doco_cd_environments = {
    for deployment in flatten([
      for stack, hosts in local.doco_cd_stacks : [
        for host in hosts : { stack = stack, host = host }
      ]
    ]) : "${deployment.stack}/${deployment.host}" => deployment
  }
}

resource "infisical_project" "doco_cd_stack" {
  for_each = local.doco_cd_stacks

  # The deploy prefix keeps runtime secrets separate from existing CI projects.
  name        = "Deploy ${each.key}"
  slug        = "deploy-${each.key}"
  description = "Doco-CD deployment secrets for the ${each.key} Compose stack"
  type        = "secret-manager"
}

resource "infisical_project_environment" "doco_cd_stack_host" {
  for_each = local.doco_cd_environments

  project_id = infisical_project.doco_cd_stack[each.value.stack].id
  name       = title(replace(each.value.host, "-", " "))
  slug       = each.value.host
}

resource "infisical_identity" "doco_cd_photo_server" {
  name   = "Doco-CD Photo Server"
  role   = "no-access"
  org_id = data.infisical_identity_details.current.organization.id
}

resource "infisical_project_identity" "doco_cd_stack" {
  for_each = infisical_project.doco_cd_stack

  project_id  = each.value.id
  identity_id = infisical_identity.doco_cd_photo_server.id
  roles = [
    {
      role_slug = "viewer"
    }
  ]
}

resource "infisical_identity_universal_auth" "doco_cd_photo_server" {
  # Manage the auth method here. Issue the client secret separately.
  identity_id          = infisical_identity.doco_cd_photo_server.id
  access_token_ttl     = 3600
  access_token_max_ttl = 86400
}
