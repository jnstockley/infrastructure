# Doco-CD on photo-server

[Photo server](../README.md) · [Docker deployment overview](../../README.md)

Doco-CD polls the infrastructure repository and deploys the explicit
photo-server target. Its active project contains Doco-CD and its Apprise
API. The Monopoly GO Rewards entry is staged with `pause: true`. Arcane
continues to manage existing applications until each one is handed over.

## How the pieces fit together

```mermaid
flowchart LR
    Renovate[Renovate] -->|image update PR| GitHub[GitHub main after review and CI]
    Controller[Doco-CD] -->|poll over HTTPS| GitHub
    Controller -->|apply Compose projects| Docker[Local Docker]
    Controller -->|Universal Auth and secret reads over private Docker network| Infisical
    Controller -->|deployment result| Apprise
    Apprise -->|HTTPS| Talk[Nextcloud Talk]
    Kuma[Local Uptime Kuma] -->|Docker checks| Docker
    Kuma -->|private HTTP health check| Controller
    Kuma -->|private HTTP health check| Apprise
```

| Component | Responsibility |
| --- | --- |
| [Photo-server target](../../../.doco-cd.photo-server.yml) | Chooses the branch, Compose project name, working directory, files, and retry policy. The entries are the deployment allowlist. |
| [Doco-CD and Apprise Compose project](compose.yml) | Sets image pins, five-minute polling, container health checks, credential paths, Docker networks, and the self-update strategy. |
| [Infisical access](../../../tf/infisical/doco-cd.tofu) | Defines deployment projects by Compose stack and environments by host. The central machine identity uses Universal Auth and gets Viewer access to the registered stack projects. |
| [Uptime Kuma](../../../tf/uptime-kuma/README.md) | Monitors both containers through the photo-server Docker connection and checks both health endpoints over the existing `private` network. |

Containers use the project network for outbound traffic and share the
`private` network with Uptime Kuma and Infisical. Doco-CD uses
`http://infisical-backend:8080` for Universal Auth and secret reads.
This connection uses HTTP inside Docker. Neither Doco-CD nor Apprise
publishes a host port. Doco-CD accesses Docker through the local Unix socket. Its
`doco-cd_data` volume holds deployment artifacts and self-update state.
Protect that volume and its backups because artifacts can hold decrypted
deployment inputs.

Apprise receives results over HTTP from Doco-CD and sends them to Nextcloud
Talk using the `nctalks://` destination. Uptime Kuma checks availability
independently, including when Doco-CD or Apprise is unable to send a
deployment notification.

## First-time setup

### 1. Provision identity and monitoring

- Review the change through a pull request and wait for CI. The
  [OpenTofu workflow](../../../.github/workflows/tf-state.yml) plans the
  affected roots in the PR and applies them on a qualifying push to
  `main`. Check that the Infisical and Uptime Kuma applies succeed. For
  a manual apply, use the
  [OpenTofu workflow](../../../tf/README.md#local-workflow) with the
  existing administrative credentials.
- In Infisical, open **Access Control → Machine Identities → Doco-CD
  Photo Server → Universal Auth**. Copy the client ID and issue a client
  secret. The identity and its access are managed by OpenTofu. Issue and
  store the credential itself outside OpenTofu state.
- Replace `REPLACE_WITH_INFISICAL_CLIENT_ID` in [compose.yml](compose.yml)
  with that identity's client ID. Merge the change to `main` before
  bootstrapping. The setup PR can provision the identity while the
  placeholder is still present.

### 2. Prepare photo-server

Use the host console. Have a local Docker Engine, Docker Compose with
`gw_priority` and raw `env_file` support, Bash, `jq`, and a clean checkout
of the reviewed `main` revision at `/home/jackstockley/infrastructure`.
Check that local Uptime Kuma and the Infisical backend
are attached to the existing Docker network named `private`. The host
needs outbound HTTPS to GitHub, the image registries, and Nextcloud.

From a root shell on photo-server, seed the project's ignored `.env`
from [`.env.example`](.env.example) if it does not exist.

```bash
cd /home/jackstockley/infrastructure/docker/photo-server/doco-cd
test -e .env || install -m 0600 -o root -g root .env.example .env
```

Fill in the two values using your approved secret transfer method. Keep
`.env` owned by `root:root` with mode `0600`. Compose reads values as
written, so enter them without shell quotes. Doco-CD mounts the project
directory read-only to read the host file during self-updates.

| Variable in `.env` | Contents |
| --- | --- |
| `SECRET_PROVIDER_CLIENT_SECRET` | The Universal Auth client secret issued in Infisical. |
| `APPRISE_NOTIFY_URLS` | The `nctalks://` URL for the approved Talk conversation and its configured authentication method. |

If you already created the two credential files under `/etc/doco-cd`,
copy their values into the corresponding variables. Keep the previous
files available until the new configuration is running.

For a Talk bot, make sure the bot can respond and is enabled in the
conversation. Copy the room token from the conversation link and follow
the [Apprise URL format](https://appriseit.com/services/nextcloudtalk/) for
the bot secret and URL encoding.

### 3. Bootstrap the controller

From the repository root in the same root shell, run the one-time bootstrap.
It creates the persistent volume and uses the Compose file's own poll
configuration to deploy the Git-managed project. This gives the running
container the labels it needs to update itself on the next image change.

```bash
(
    set -eu
    stack_dir=/home/jackstockley/infrastructure/docker/photo-server/doco-cd
    compose_file="$stack_dir/compose.yml"
    config=$(docker compose --env-file /dev/null -f "$compose_file" config --no-env-resolution --format json)
    if ! jq -e '.services["doco-cd"].environment.SECRET_PROVIDER_CLIENT_ID |
        type == "string" and length > 0 and . != "REPLACE_WITH_INFISICAL_CLIENT_ID"' \
        <<<"$config" >/dev/null; then
        echo "Set the Infisical client ID in $compose_file before bootstrapping." >&2
        exit 1
    fi
    if ! test -s "$stack_dir/.env"; then
        echo "Create $stack_dir/.env before bootstrapping." >&2
        exit 1
    fi
    docker network inspect private >/dev/null
    image=$(jq -er '.services["doco-cd"].image' <<<"$config")
    poll_config=$(jq -er '.services["doco-cd"].environment.POLL_CONFIG' <<<"$config")
    volume=$(jq -er '.volumes.data.name' <<<"$config")
    docker volume create "$volume" >/dev/null
    docker run --rm \
        --mount type=bind,source=/var/run/docker.sock,target=/var/run/docker.sock \
        --mount "type=bind,source=$stack_dir,target=$stack_dir,readonly" \
        --mount "type=volume,source=$volume,target=/data" \
        --env SELF_UPDATE_ENABLED=true \
        --env "POLL_CONFIG=$poll_config" \
        "$image" apply-self --bootstrap
)
```

### 4. Verify startup and delivery

Run these commands on photo-server, then check the logs again after the
next five-minute poll. Both containers should become healthy. Doco-CD
should log successful Infisical initialization and a poll for
`photo-server`.

```bash
docker inspect --format '{{.Name}} {{.State.Health.Status}}' doco-cd doco-cd-apprise
docker exec doco-cd-apprise curl -fsS http://infisical-backend:8080/api/status
docker logs --tail 100 doco-cd
docker logs --tail 100 doco-cd-apprise
```

In local Uptime Kuma, check that the Doco-CD group reports both container
checks and both HTTP checks up. Doco-CD's `/v1/health` should return
`details: healthy`. Apprise's `/status` should return `OK` in
`status.details` when requested as JSON.

The bootstrap command reports its result at the console. After bootstrap,
verify that a successful deployment and a controlled failure in a
disposable test reach the approved Talk conversation before transferring
an application. A successful health check alone does not verify delivery
to Talk or permission to read an application secret.

## Ongoing operation

1. Edit Compose or let [Renovate](../../../.github/README.md#security-reports-and-dependency-updates)
   open an image update PR. The image references include both a version
   and a digest. Doco-CD image PRs go through manual review under the
   repository's GHCR rules.
2. Review the PR and merge it after the required checks pass. Doco-CD
   fetches `main` on its next poll and applies relevant changes to the
   projects in the target. An unchanged project stays running.
3. When the Doco-CD container itself changes, its applier starts the
   replacement and waits for its health check. Expect a short restart.
   If the replacement fails the check, the applier attempts to restore
   the predecessor. Polling resumes from the persistent data volume.
4. Check the deployment result in Talk. Doco-CD sends success and failure
   results. Poll job failures alert after two consecutive failures.
   Identical failure notifications are suppressed for one hour.

To manage Racknerd, Synology, or another host from this controller, follow the
[remote Docker context guide](remote-contexts.md). Add and verify each
connection before enabling its Git target.

Fix the underlying cause before retrying a failed deployment. The target
allows two automatic retries after the first failed deployment, with a
five-minute delay before each retry is eligible. To poll immediately after
a fix, run the following on photo-server once Doco-CD has started. This
uses the current merged target and bypasses the automatic retry delay and
budget.

```bash
docker kill --signal=HUP doco-cd
```

### Adopt applications and manage secrets

Move one existing Compose project at a time. Record its live Compose
project name, mounts, networks, and running state. Ensure Arcane's CI
cannot re-enable the selected sync, and pause that sync before enabling
the entry in the Doco-CD target.
Keep Nextcloud AIO and the Arcane controller outside the target.

Register the Compose project and its hosts in
[`doco_cd_stacks`](../../../tf/infisical/doco-cd.tofu). Put application
secrets in the target host's environment in the resulting
`deploy-<stack>` project. For example, Monopoly GO Rewards values belong
in `deploy-monopolygo-rewards` → `photo-server`. Use individual
`external_secrets` references of the form `<project-id>:<host>:/<KEY>` for
values at the environment root. For a pilot, verify that the intended
service starts with the mapped value and that rotating it redeploys its
consumers without a Git commit.

For Monopoly GO Rewards, open **Secrets Management → deploy-monopolygo-rewards**
in Infisical and select **photo-server**. At the environment root, add
`EXPECTED_USERNAME` with the account's exact display name and `APPRISE_URL`
with the full notification URL. Copy the values from the local stack
`.env` without the variable names or shell quotes. The paused target maps
both keys. Before enabling it, update the stack's Compose file to pass
`EXPECTED_USERNAME` and `APPRISE_URL` into the service through
interpolation, then remove its service-level `env_file` entry. Manual
Compose runs can still use the local `.env` for interpolation.

For Doco-CD's own client secret or Talk URL, update the project's `.env`
and recreate the Doco-CD container from the reviewed Compose checkout
so Docker injects the new environment. Verify health and delivery before
revoking the previous credential when the destination permits overlap.
Doco-CD needs Infisical reachable at startup.
If Infisical is unavailable, keep healthy workloads running and use the
service's independent host recovery procedure.

### Pause or roll back

Run `docker stop doco-cd` on photo-server to suspend polling while managed
applications and Apprise remain up. Run `docker start doco-cd` to resume.
Keep `doco-cd_data` and the project's `.env` available. Revert a bad Git
change through the normal review process. A Git revert restores
configuration and image references. Restore application data separately
if required.
