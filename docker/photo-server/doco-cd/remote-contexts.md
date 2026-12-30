# Manage additional Docker hosts from photo-server

[Doco-CD runbook](README.md) · [Doco-CD Docker contexts](https://github.com/kimdre/doco-cd/blob/v0.146.0/wiki/docs/Advanced/Docker-Contexts.md)

Keep Doco-CD and Apprise on photo-server. A named Docker context gives
that controller a connection to another host's Docker daemon. A separate
Git target selects which projects it can deploy on that host. Keep the
Doco-CD self-stack on the local default context so it can update itself.

| Host | Docker context | Git target | Deployment file |
| --- | --- | --- | --- |
| Photo server | `default` (local Docker socket) | `photo-server` | `.doco-cd.photo-server.yml` |
| Racknerd | `racknerd` | `racknerd` | `.doco-cd.racknerd.yml` |
| Synology | `synology` | `synology` | `.doco-cd.synology.yml` |

Racknerd and Synology are prospective targets. Set up and verify one host
at a time. This guide uses Docker over SSH on a private management route.
For a host that already has a mutually authenticated TLS Docker endpoint,
use a named TLS context with its own CA and client certificate instead.
[Docker daemon access options](https://docs.docker.com/engine/security/protect-access/)

## 1. Prepare access to the remote daemon

- Confirm photo-server's Docker network can reach the destination over
  your management network. Check the route and access rules from the
  running container when verifying the connection. Keep the remote Docker
  socket local to its host.
- On the destination, provision a dedicated deployment account with
  access to the Docker daemon that already owns the workload. Docker
  access to a rootful daemon gives the account root-equivalent control.
  If the host uses rootless Docker, use the daemon owner and its socket.
  On Synology, check that the account can run the Docker CLI in a
  noninteractive session and use the Container Manager daemon.
- Get the destination's SSH host public key from its console or another
  trusted source. For each destination, put the verified key in the
  controller's `known_hosts` using the hostname in `HostName` below.

## 2. Create a context on photo-server

From a root shell on photo-server, create a dedicated Docker context store
and SSH directory. This example uses one SSH key for Racknerd. Install
the public key in the deployment account's `authorized_keys` on
Racknerd. Keep the private key on photo-server. The key is passphrase-free
because this example uses Docker's unattended SSH transport.

```bash
install -d -m 0700 -o root -g root /etc/doco-cd/docker /etc/doco-cd/ssh
ssh-keygen -t ed25519 -f /etc/doco-cd/ssh/id_ed25519_racknerd -N ''
docker --config /etc/doco-cd/docker context create racknerd \
    --docker 'host=ssh://doco-deploy@racknerd-docker'
docker --config /etc/doco-cd/docker context inspect racknerd \
    --format '{{.Endpoints.docker.Host}}'
```

Create `/etc/doco-cd/ssh/config` with mode `0600`. Set `HostName` to
the destination's actual address on the management network. The `Host`
alias must match the hostname in the Docker context endpoint.

```sshconfig
Host racknerd-docker
    HostName racknerd.example.internal
    User doco-deploy
    IdentityFile /root/.ssh/id_ed25519_racknerd
    IdentitiesOnly yes
    BatchMode yes
    ConnectTimeout 10
    StrictHostKeyChecking yes
    UserKnownHostsFile /root/.ssh/known_hosts
```

For a non-default daemon socket, include its absolute path after the SSH
host in the context endpoint. For example, with a rootless daemon at
`/run/user/1001/docker.sock`, use
`ssh://doco-deploy@racknerd-docker/run/user/1001/docker.sock`. Verify
the actual account, UID, and socket path on the destination first.

## 3. Mount the context store and verify connectivity

In [compose.yml](compose.yml), add these two entries under the existing
`services.doco-cd.volumes` list. Keep the local socket and data volume.
The directories are created on photo-server and mounted read-only.

```yaml
- type: bind
  source: /etc/doco-cd/docker/contexts
  target: /root/.docker/contexts
  read_only: true
  bind:
    create_host_path: false
- type: bind
  source: /etc/doco-cd/ssh
  target: /root/.ssh
  read_only: true
  bind:
    create_host_path: false
```

Merge the mount changes by themselves. Wait for the local Doco-CD
self-update and check the logs. Before configuring a poll for Racknerd,
run the following from the photo-server console to test the remote
Docker API through the running container.

```bash
printf 'GET /_ping HTTP/1.1\r\nHost: docker\r\nConnection: close\r\n\r\n' |
    docker exec -i doco-cd ssh -T racknerd-docker docker system dial-stdio
```

Expect HTTP `200 OK` with an `OK` response body. If the context
specifies a rootless socket, use that socket in the remote command as
well, for example `docker --host unix:///run/user/1001/docker.sock system dial-stdio`.

Repeat with a separate alias, key, verified host key, and context for
Synology. Add accounts, routes, and credentials before enabling polling.

## 4. Add a remote Git target and adopt a pilot

1. Pick one low-impact project. Capture its live Compose project name,
   mounts, volumes, external networks, and required environment keys.
   The remote daemon resolves bind mounts on its own filesystem.
   Provision absolute bind sources and sync any required tracked files
   to that host separately from Doco-CD's checkout.
   Doco-CD reads Compose inputs such as `env_file` on photo-server, so
   migrate any remote host-local `.env` values to explicit Infisical
   mappings before adoption. Check
   [remote file and mount limitations](https://github.com/kimdre/doco-cd/blob/v0.146.0/wiki/docs/Advanced/Docker-Contexts.md#remote-host-limitations)
   for Compose configs and secrets.
2. Register the stack and destination host in
   [`doco_cd_stacks`](../../../tf/infisical/doco-cd.tofu). Each stack
   gets a `deploy-<stack>` project and one environment per host. Store
   the destination's values in its environment and map them with
   `external_secrets`. One controller uses the same Infisical identity
   for every context, and its Viewer grant covers all environments in
   each registered project.
3. Pause the selected Arcane sync and ensure its OpenTofu workflow cannot
   re-enable it before activating the Doco-CD entry. Use the live Compose
   project name and set `context` explicitly on every remote entry.

For example, after verifying the live project name and migrating the
Beszel agent's environment inputs, a Racknerd pilot in
`.doco-cd.racknerd.yml` would start with these settings.

```yaml
---
name: beszel
context: racknerd
reference: main
working_dir: docker/racknerd/beszel
compose_files:
  - compose.yml
auto_discovery: false
destroy: false
reconciliation: false
remove_orphans: false
prune_images: false
retry:
  limit: 2
  delay: 5m
```

Add the remote poll entry under `POLL_CONFIG` alongside the existing
`photo-server` entry. Keep the Git target and Docker context aligned.

```yaml
- url: https://github.com/jnstockley/infrastructure.git
  reference: main
  target: racknerd
  interval: 5m
```

For Synology, use the `synology` target and decide how the existing Arcane
or manual deployment ownership will be handed over before merging.

## 5. Verify and operate the remote target

- After the change reaches `main`, check the Doco-CD logs for the new
  target and context. Confirm the expected container, mounts, and
  health on the destination, then verify a successful deployment result
  reaches Talk. In notifications, `host: photo-server` identifies the
  controller. The poll target and Docker context identify the destination.
- Keep each workload's health checks on the appropriate Uptime Kuma
  Docker connection. The controller's health check only covers the
  controller. Verify local console access to each host so workloads can
  be inspected if photo-server or the management route is down.
- Expect polling and deployments on every context to pause if
  photo-server is down. Existing workloads keep running on their hosts.
  To suspend one remote host, remove its poll entry through a reviewed
  configuration change. For an immediate pause, stop the central
  controller, which pauses every context.
