# Infisical

[OpenTofu overview](../README.md)

Manages the secret manager's projects, environments, machine identities,
GitHub OIDC authentication bindings, and project identity roles. The
application itself runs in
[the photo server stack](../../docker/photo-server/infisical/compose.yml).

## Configuration map

| File | Responsibility |
| --- | --- |
| [provider.tofu](provider.tofu) | Provider requirements, HTTP backend, inputs, and API configuration. |
| [projects.tofu](projects.tofu) | Projects and environments, including infrastructure host/security environments and OpenTofu provider environments. |
| [identities.tofu](identities.tofu) | Machine identities, OIDC issuer/audience/subject restrictions, and project access roles. |
| [organization.tofu](organization.tofu) | Reads the authenticated machine identity's organization for identity ownership. |
| [doco-cd.tofu](doco-cd.tofu) | One deployment project per Compose stack, host environments, and the central read-only Universal Auth identity. |

Provider sources: `Infisical/infisical`. See
`provider.tofu` for version constraints and `.terraform.lock.hcl` for
selected dependency versions.

## Inputs and dependencies

Declared inputs, supplied as `TF_VAR_<name>` or approved local inputs:

- `gitlab_username`
- `gitlab_access_token`
- `infisical_client_id`
- `infisical_client_secret`

Also supply the backend variables described in the
[shared local workflow](../README.md#local-workflow). Remote-state inputs:
[cloudflare](../cloudflare/README.md).

Reads the secret service hostname from Cloudflare state. Provider access
uses an existing Infisical client ID and client secret. This root manages
access configuration, not all secret values. Running CI requires the
secret service and its bootstrap credentials to exist first.

All managed machine identities use the organization ID returned by
`data.infisical_identity_details.current`. Authenticate with a machine
identity in the intended organization; changing those credentials to an
identity in another organization changes the organization selected by
this root. Review that plan before applying.

GitHub job `environment` names must match OIDC subject restrictions and
Infisical environment slugs. Review workflow permissions, audience,
identity ID, project slug, and role together when adding an environment.
Databasus is currently absent from the OpenTofu environment and subject
lists. Avoid removing the active identity or credentials needed to manage
this root without a separate recovery path.

The photo-server Doco-CD runtime identity is separate from GitHub's OIDC
identities. OpenTofu provisions its project access and authentication method.
Issue the client secret in Infisical and install it on photo-server using the
[Doco-CD setup guide](../../docker/photo-server/doco-cd/README.md#first-time-setup).

Register a Compose project in `doco_cd_stacks` when DoCo needs to read its
runtime secrets. Each entry creates a `deploy-<stack>` project with one
environment for each listed host. For a stack deployed on two hosts, add
both host names to the same entry. The DoCo identity has the Viewer role
across the whole deployment project, including all of its environments.
Store CI credentials in their existing projects.

## Validation and maintenance

From this directory, after backend and credential provisioning:

```bash
bash ../init.sh
tofu validate
tofu plan -out=tfplan
```

Review the plan before an authorized apply. Follow the
[shared workflow and CI caveats](../README.md) for state access and rollout.

**Maintenance:** review this README with every change in this directory.
Update the resource map, inputs, dependencies, operational notes, and any
affected state consumers or overview diagram in the same change. Follow
[the required documentation checklist](../../docs/documentation.md).
