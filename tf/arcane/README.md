# Arcane Compose deployment

[OpenTofu overview](../README.md) · [Docker deployment](../../docker/README.md#automated-deployment)

This root computes pull syncs from `docker/<host>/<stack>/compose.yml`
on Racknerd and photo server. The
[Git Sync configuration](gitops.tofu) excludes controller stacks and
Compose paths handed over to Doco-CD. It uses the Compose project name,
or the folder name when Compose omits it. On a relevant push
to `main`, GitHub Actions applies the sync configuration over WireGuard.
Arcane polls `main` every five minutes. OpenTofu starts new projects on
creation, and Git Sync leaves previously stopped projects stopped.

## Create an Arcane API key

1. On the Arcane manager, open **System → API Keys → Create API Key**.
2. Name the key, for example `OpenTofu Arcane`, and choose an expiry.
3. Under **Permissions**, grant the following permissions. The API key
   form grants selected permissions globally, so selecting
   `projects:deploy` there covers both photo server and Racknerd.
   To restrict agent permissions to those two hosts, use the CLI or API
   with a grant for each agent ID. Use `0` for photo server and the
   connected agent's ID for Racknerd. The key owner's account must
   also have access to both agents.
   [Arcane API key scope options](https://getarcane.app/docs/access/roles#scope-api-keys)

   | Scope | Permissions |
   | --- | --- |
   | Global | `environments:list`, `environments:read`, `git-repositories:list`, `git-repositories:read` |
   | Global, when creating environments or repositories | `environments:create`, `git-repositories:create` |
   | Required on both agents | `gitops:list`, `gitops:read`, `gitops:create`, `gitops:update`, `projects:list`, `projects:read`, `projects:deploy`, `activities:list`, `activities:read` |

   The create permissions are only needed when OpenTofu is intended to
   create those resources. For hosts and repositories already in Arcane,
   follow [Bootstrap and cutover](#bootstrap-and-cutover) to import them.

4. Create the key and copy it from the dialog. Arcane shows the full key
   once.
5. For local OpenTofu, set the key in the Git-ignored
   `tf/arcane/terraform.tfvars` file:

   ```hcl
   arcane_api_key = "your-key-here"
   ```

   For CI, store it as `ARCANE_API_KEY` in the `open-tofu/arcane`
   Infisical environment. GitHub Actions passes it to OpenTofu as
   `TF_VAR_arcane_api_key`.

The key can read existing agents and repositories, manage
Pull syncs, and start new projects. Use an appropriately scoped key for
planned deletions or project renames.
[API keys](https://getarcane.app/docs/reference/api#generating-an-api-key)
[Arcane permission reference](https://getarcane.app/docs/reference/permissions)

## Bootstrap and cutover

1. Provision an HTTP state for the Arcane root. Apply the Infisical root
   to create `open-tofu/arcane` and its OIDC access. Populate that
   environment with `TF_ADDRESS`, `TF_USERNAME`, `TF_PASSWORD`,
   `VPN_CONFIG`, and [the Arcane API key](#create-an-arcane-api-key).
   Configure the GitHub `arcane`
   environment with the same deployment branch rules as the other OpenTofu
   environments so trusted PRs can plan.
2. Add the infrastructure repository to Arcane with read-only GitHub
   access. Use the Racknerd agent's **Sync** action to send the repository
   configuration to Racknerd.
3. On a machine that can reach Arcane, configure the local API key and
   export the Arcane root's `TF_ADDRESS`, `TF_USERNAME`, and `TF_PASSWORD`.
   Import the existing environments and repository into the same state CI
   uses. Substitute the actual Arcane IDs for the Racknerd agent and
   repository.

   ```bash
   cd tf/arcane
   bash ../init.sh
   tofu import 'arcane_environment.host["photo-server"]' 0
   tofu import 'arcane_environment.host["racknerd"]' "$RACKNERD_ENVIRONMENT_ID"
   tofu import arcane_git_repository.infrastructure "$REPOSITORY_ID"
   ```

   If `tofu plan` proposes creating either existing environment or the
   repository, check that its import succeeded and that OpenTofu is using
   the same remote state before applying. Missing imports can lead to a
   `403 Forbidden` for the create permissions above. The resource bindings
   preserve the existing agent settings and repository authentication.
   If `tofu providers` shows that the existing Arcane state uses
   `registry.terraform.io/hellscrimson/arcane`, migrate its provider
   address to `registry.opentofu.org/hellscrimson/arcane` before planning
   with this configuration.
4. Back up local configuration and data. In Arcane, link each existing
   project to a Pull sync on `main`, use its stack
   directory name as the sync name, and enable Sync Files. Pilot one
   project per host before linking the rest. Verify the first pull kept
   the project's identity, local environment, and mounts.
5. Import each linked sync using its Compose path as the OpenTofu key.
   For example, from `tf/arcane`:

   ```bash
   tofu import 'arcane_gitops_sync.stack["docker/racknerd/api/compose.yml"]' "$RACKNERD_ENVIRONMENT_ID:$SYNC_ID"
   ```

6. Review the Arcane plan before merging. Pushes to `main` touching either
   host's stack paths or the Arcane root automatically plan and apply Git
   Sync changes. A new stack with its startup inputs available deploys
   without a manual workflow run.

## Operating the deployment

- For a new stack that needs a host-local `.env` before it can start,
  stage its Compose file and `.env` in the host directory named for the
  stack. After the Compose path is on `main`, link and import the
  workspace's sync, then start the project in Arcane.
  Keep application secrets out of Git, OpenTofu inputs, and state.
  New stacks with all startup inputs in Git deploy on creation.
- The Compose workspaces are bind-mounted into Arcane from the host
  checkout. Run future deployments through Arcane and keep host-local
  data backups. Pull syncs can replace tracked files on the host.
- If the initial pull fails to create a project, OpenTofu reports the
  failed project binding. Fix the pull in Arcane, retry the sync, then
  start the project in Arcane before rerunning the plan.
- Removing or moving a Compose path is blocked by OpenTofu's
  `prevent_destroy` setting. Use a state move for a path rename or a
  deliberate decommission to retire the stack. Provider deletion can
  remove project containers and networks and move the workspace into
  Arcane's trash.
- For a Doco-CD handoff, disconnect the Git Sync in Arcane and exclude its
  Compose path from discovery. Review the OpenTofu plan for a state-only
  removal of the sync. Follow the [Doco-CD runbook](../../docker/photo-server/doco-cd/README.md#adopt-applications-and-manage-secrets)
  before enabling deployment through the new controller.
- Arcane guards against redeploying its own running project. Perform
  manager and agent upgrades through Arcane's upgrade action or from the
  host. Keep direct host access available for WireGuard, DNS, or reverse
  proxy recovery.
