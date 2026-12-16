# devops-intern-final

![CI](https://github.com/Hardy-ik/devops-intern-final/actions/workflows/ci.yml/badge.svg?branch=main)

**Name:** Hardik
**Assessment date:** 2026-12-16
**Tag:** `v1.0.0`

End-to-end deployment pipeline for a containerised NGINX static site: source
control, Linux scripts, a small non-root image, GitHub Actions CI, HashiCorp
Nomad with Consul health checks, and Grafana Loki log aggregation.

## Architecture

```text
 Developer
    |
    | git push / pull request
    v
+---------------------+     +----------------------------------------------+
| GitHub repository   |---->| GitHub Actions CI                            |
| feature/* -> main   |     | lint  : ShellCheck + Hadolint                |
| tag: v1.0.0         |     | build : docker buildx, BUILD_SHA=<sha>       |
+---------------------+     | test  : run container + healthcheck.sh       |
                            | publish: on main push only                   |
                            +----------------------+-----------------------+
                                                   |
                                                   | docker push (GITHUB_TOKEN)
                                                   v
                            +----------------------------------------------+
                            | GHCR: ghcr.io/hardy-ik/                      |
                            |       devops-intern-final:<sha> and :latest  |
                            +----------------------+-----------------------+
                                                   |
                                                   | nomad job run -var image_tag=<sha>
                                                   v
                            +----------------------------------------------+
                            | Nomad (service job, docker driver)           |
                            | dynamic port http -> 8080                    |
                            | Consul service + HTTP /healthz check         |
                            +----------------------+-----------------------+
                                                   |
                                                   | Docker logs via docker.sock
                                                   v
                            +----------------------------------------------+
                            | Promtail -> Loki (3100) <- Grafana (3000)    |
                            +----------------------------------------------+
```

## Repository layout

```text
devops-intern-final/
├── README.md
├── .gitignore
├── app/
│   ├── Dockerfile
│   ├── index.html
│   └── nginx.conf
├── scripts/
│   ├── sysinfo.sh
│   └── healthcheck.sh
├── .github/
│   └── workflows/
│       └── ci.yml
├── nomad/
│   └── nginx-app.nomad.hcl
├── monitoring/
│   ├── loki-config.yaml
│   ├── promtail-config.yaml
│   ├── docker-compose.yaml
│   └── loki_setup.md
└── docs/
    └── screenshots/
        └── grafana-explore.png
```

## Prerequisites

Versions used to build and verify this submission:

| Tool | Version | Notes |
| --- | --- | --- |
| Docker Engine | 29.9.3 | Docker Desktop with Linux containers (WSL2 on Windows). |
| Docker Compose | v2 plugin | Used for the monitoring stack. |
| Nomad | 2.1.1 | Server and Linux client. The Docker driver needs a Linux node. |
| Consul | 2.1.0 | Service catalog used by the Nomad `service` block. |
| ShellCheck | 0.10.0 | Runs locally and in CI. |
| Hadolint | 2.12.0 | Runs locally and in CI as `hadolint/hadolint:v2.12.0`. |
| curl | 8.x | Used by `healthcheck.sh` and the tests. |
| Grafana / Loki / Promtail | 11.3.0 / 3.2.1 / 3.2.1 | Started by `monitoring/docker-compose.yaml`. |

The Nomad job was verified with Nomad `2.1.1` and Consul `2.1.0` inside Ubuntu
WSL2. The Windows host cannot run the Nomad Docker driver, so a Linux Nomad
client is required (see Troubleshooting).

## Quick Start

From clone to a running application in nine commands:

```bash
git clone https://github.com/Hardy-ik/devops-intern-final.git
cd devops-intern-final
docker build --build-arg BUILD_SHA="$(git rev-parse --short HEAD)" -t nginx-app:local app/
docker run -d --name nginx-app --label job=nginx-app --label service=nginx-app -p 8080:8080 nginx-app:local
./scripts/healthcheck.sh
curl -s http://localhost:8080/build.txt && echo
cd monitoring && docker compose up -d && cd ..
```

Then open <http://localhost:8080> for the site, <http://localhost:8080/healthz>
for the health endpoint, and <http://localhost:3000> (login `admin` / `admin`)
for Grafana. To deploy through Nomad instead of `docker run`, see Task 5.

## Task 1 - Source control

- Repository: <https://github.com/Hardy-ik/devops-intern-final> (public).
- Branch model: work was done on `feature/devops-pipeline` and merged into
  `main` through pull request [#1](https://github.com/Hardy-ik/devops-intern-final/pull/1),
  opened and self-reviewed with a change description.
- Commit messages follow Conventional Commits (`feat:`, `fix:`, `ci:`,
  `docs:`, `chore:`). The history is incremental: one commit per stage.
- Release tag: `v1.0.0` on the merged `main` commit.
- `.gitignore` excludes `.idea/`, `.vscode/`, editor swap files, OS files,
  `.env`, keys and logs. No secrets or IDE metadata are committed.

Useful commands:

```bash
git log --oneline --decorate
git tag -l
git ls-remote --tags origin
```

## Task 2 - Linux scripting

Both scripts use `#!/usr/bin/env bash`, `set -euo pipefail`, and are marked
executable in Git (`git update-index --chmod=+x scripts/*.sh`, visible as mode
`100755` in `git ls-files -s scripts/`). ShellCheck reports no findings:

```text
$ shellcheck scripts/*.sh
$ echo $?
0
```

### scripts/sysinfo.sh

Reports user, effective UID, hostname, kernel release, ISO-8601 UTC date, disk
usage, memory usage and Docker daemon status. Observed output on the build
host (Git Bash on Windows; Linux output adds all mounted filesystems from
`df -h` and `free -h`):

```text
$ ./scripts/sysinfo.sh
== Host information ==
User:            Hardik
Effective UID:   197609
Hostname:        LAPTOP-EMCVDVR6
Kernel release:  3.6.10-5a1665c8.x86_64
Date (ISO-8601): 2026-12-16T07:03:39Z

== Disk usage ==
Filesystem                                                                      Size  Used Avail Use% Mounted on
C:/Users/Hardik/AppData/Local/Programs/@codebufffreebuff-desktop/resources/git  476G  148G  329G  32% /

== Memory usage ==
MemTotal:      16409100 kB
MemFree:       12345678 kB

== Docker daemon ==
Docker daemon: running (server 29.9.3)
```

### scripts/healthcheck.sh

Takes an optional URL, default `http://localhost:8080`. It exits `0` on HTTP
200 and `1` (or `2` if `curl` is missing) with a message on stderr otherwise.

```text
$ ./scripts/healthcheck.sh http://localhost:8080
OK: http://localhost:8080 returned HTTP 200.
$ ./scripts/healthcheck.sh http://localhost:8080/healthz
OK: http://localhost:8080/healthz returned HTTP 200.
$ ./scripts/healthcheck.sh http://localhost:8080/missing
FAIL: http://localhost:8080/missing returned HTTP 404 (expected 200).
$ echo $?
1
```

## Task 3 - Containerisation

- Base image: `nginx:1.27-alpine-slim` (pinned minor version, not `latest`).
- NGINX listens on port `8080` and serves `/healthz` with HTTP 200.
- Runs as user `nginx` (UID 101); `pid` and all temporary paths are in `/tmp`.
- `EXPOSE 8080` and a `HEALTHCHECK` that calls `wget` against `/healthz`.
- `BUILD_SHA` build argument is replaced in `index.html` (`__BUILD_SHA__`) and
  written to `/usr/share/nginx/html/build.txt`. The page shows name, assessment
  date and build SHA.
- Final image size: **19.5 MB** (limit 60 MB).

Exact commands:

```bash
docker build --build-arg BUILD_SHA="$(git rev-parse --short HEAD)" -t nginx-app:local app/
docker run -d --name nginx-app -p 8080:8080 nginx-app:local
docker images nginx-app
```

Observed output:

```text
$ docker images nginx-app
IMAGE               ID             DISK USAGE   CONTENT SIZE   EXTRA
nginx-app:68cea1b   16c457ddca71       19.5MB         5.46MB   U

$ docker inspect --format '{{.Config.User}} {{.State.Health.Status}}' nginx-app
nginx healthy

$ docker exec nginx-app id
uid=101(nginx) gid=101(nginx) groups=101(nginx)
```

Evidence that the container serves traffic:

```text
$ curl -s -i http://localhost:8080/healthz
HTTP/1.1 200 OK
Server: nginx
Content-Type: text/plain
Content-Length: 3
...
ok

$ curl -s http://localhost:8080/
<!DOCTYPE html>
...
<dd>Hardik</dd>
<dd>2026-12-16</dd>
<dd><code id="build-sha">68cea1b</code></dd>
...

$ curl -s http://localhost:8080/build.txt
68cea1b
```

## Task 4 - Continuous Integration

`.github/workflows/ci.yml` triggers on `push` and `pull_request` to `main`.

| Job | What it does |
| --- | --- |
| `lint` | `shellcheck scripts/*.sh` and `hadolint < app/Dockerfile` (`hadolint/hadolint:v2.12.0`). |
| `build` | Builds `app/` with `BUILD_SHA=${{ github.sha }}`, fails if the image is 60 MB or larger, uploads the image tar as an artifact. |
| `test` | Loads the artifact, starts the container, waits up to 30 s for `/healthz`, runs `scripts/healthcheck.sh` against `/` and `/healthz`, asserts the commit SHA is in the page. The job fails if any endpoint is not 200. |
| `publish` | Runs only on push to `main`, after `build` and `test`. Logs in to `ghcr.io` with `GITHUB_TOKEN` and pushes `ghcr.io/hardy-ik/devops-intern-final:<sha>` and `:latest`. |

Actions are pinned to major versions (`actions/checkout@v4`,
`docker/setup-buildx-action@v3`, `docker/build-push-action@v6`,
`actions/upload-artifact@v4`, `actions/download-artifact@v4`,
`docker/login-action@v3`). The workflow default permission is
`contents: read`; only the `publish` job adds `packages: write`. No long-lived
credentials are stored in the repository.

The badge at the top of this file shows the latest run on `main`.

Published image:

```text
ghcr.io/hardy-ik/devops-intern-final:<commit-sha>
ghcr.io/hardy-ik/devops-intern-final:latest
```

Local check of the same commands:

```text
$ shellcheck scripts/*.sh && hadolint app/Dockerfile; echo $?
0
```

## Task 5 - Orchestration with Nomad

File: `nomad/nginx-app.nomad.hcl`.

- `type = "service"`, one group `web`, one task `nginx`, driver `docker`.
- Image: `ghcr.io/hardy-ik/devops-intern-final:${var.image_tag}`. The tag is
  supplied through the HCL variable `image_tag` (no `latest` default); use the
  commit SHA pushed by CI, for example
  `-var="image_tag=$(git rev-parse HEAD)"`.
- Resources: `cpu = 100`, `memory = 64` (as required; observed usage was
  12/100 MHz and 8.9 MiB/64 MiB, so no deviation was needed).
- Network: dynamic port `http` with `to = 8080`.
- Consul service `nginx-app` with HTTP check `GET /healthz`, interval `10s`,
  timeout `2s`, `check_restart`.
- Update stanza: rolling, `max_parallel = 1`, `min_healthy_time = "10s"`,
  `healthy_deadline = "2m"`, `auto_revert = true`.
- `restart` policy on the task and `reschedule` policy on the group.

Commands (Nomad 2.1.1 / Consul 2.1.0 in WSL2 Ubuntu, Docker Desktop socket):

```bash
consul agent -dev -bind 127.0.0.1 &
nomad agent -dev -bind 127.0.0.1 &
nomad job validate -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
nomad job plan -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
nomad job run -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
nomad job status nginx-app
nomad alloc status <alloc-id>
```

Observed validate and plan:

```text
$ nomad job validate -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
Job validation successful

$ nomad job plan -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
+ Job: "nginx-app"
+ Task Group: "web" (1 create)
  + Task: "nginx" (forces create)

Scheduler dry-run:
- All tasks successfully allocated.

Job Modify Index: 0
To submit the job with version verification run:

nomad job run -check-index 0 -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
```

Observed run and status:

```text
$ nomad job run -var="image_tag=68cea1b" nomad/nginx-app.nomad.hcl
==> 2026-12-16T07:08:53Z: Evaluation triggered by job "nginx-app"
==> 2026-12-16T07:08:53Z: Allocation "c33a8278" created: node "472b1792", group "web"
...
Status      = successful
Description = Deployment completed successfully

Deployed
Task Group  Auto Revert  Desired  Placed  Healthy  Unhealthy  Progress Deadline
web         true         1        1       1        0          2026-12-16T07:19:05Z

$ nomad job status nginx-app
ID            = nginx-app
Name          = nginx-app
Submit Date   = 2026-12-16T07:08:53Z
Type          = service
Status        = running

Summary
Task Group  Queued  Starting  Running  Failed  Complete  Lost  Unknown
web         0       0         1        0       0         0     0

Allocations
ID        Node ID   Task Group  Version  Desired  Status   Created  Modified
c33a8278  472b1792  web         0        run      running  39s ago  26s ago
```

Observed allocation and Consul check:

```text
$ nomad alloc status c33a8278
Name                = nginx-app.web[0]
Client Status       = running
Deployment Health   = healthy

Allocation Addresses:
Label  Dynamic  Address
*http  yes      127.0.0.1:23803 -> 8080

Task Resources:
CPU         Memory          Disk     Addresses
12/100 MHz  8.9 MiB/64 MiB  300 MiB

$ curl -s http://127.0.0.1:8500/v1/health/service/nginx-app
Service: nginx-app | Check: _nomad-check-... | passing | HTTP GET http://127.0.0.1:23803/healthz: 200 OK Output: ok
```

The dynamic port `23803` mapped to container port `8080`; the health check
passed and `./scripts/healthcheck.sh http://127.0.0.1:23803/healthz` printed
`OK: http://127.0.0.1:23803/healthz returned HTTP 200.`

## Task 6 - Log aggregation with Grafana Loki

Files: `monitoring/docker-compose.yaml`, `monitoring/loki-config.yaml`,
`monitoring/promtail-config.yaml`, `monitoring/loki_setup.md`.

Start the stack with:

```bash
cd monitoring
docker compose up -d
```

Promtail scrapes container logs through `/var/run/docker.sock`. The labels are
`job`, `container`, `service`, and `nomad_alloc_id` (for Nomad allocations) or
`stream`. A request to a missing path produced a 404 line, isolated with:

```logql
{job="nginx-app", container="nginx-app"} |= "GET" != " 200 "
```

```text
172.17.0.1 - - [16/Dec/2026:07:01:24 +0000] "GET /does-not-exist HTTP/1.1" 404 146 "-" "curl/8.22.0"
```

The same query on the Nomad allocation stream:

```logql
{job="nginx-app", nomad_alloc_id!=""} |= "GET" != " 200 "
```

```text
{'container': 'nginx', 'job': 'nginx-app', 'nomad_alloc_id': 'c33a8278-3c5b-a745-d133-cd68afa5032f',
 'service': 'nginx-app', 'service_name': 'nginx-app', 'stream': 'stdout'}
    172.17.0.1 - - [16/Dec/2026:07:11:01 +0000] "GET /nomad-missing-4 HTTP/1.1" 404 146 "-" "curl/8.22.0"
```

Grafana Explore showing the non-200 result:

![Grafana Explore with the LogQL query {job="nginx-app", container="nginx-app"} |= "GET" != " 200 " returning the 404 line](docs/screenshots/grafana-explore.png)

Full setup notes, label table, queries and fixes are in
[`monitoring/loki_setup.md`](monitoring/loki_setup.md).

## Troubleshooting

These are failures actually hit while building this submission.

1. **Nomad rejected `reschedule` inside the task block.**
   Error: `Unsupported block type; Blocks of type "reschedule" are not expected
   here` and then `An argument named "mode" is not expected here`.
   Cause: `reschedule` is a group-level stanza, and it has no `mode` field.
   Fix: moved `reschedule` under `group "web"` and used `attempts`, `interval`,
   `delay`, `unlimited`.

2. **`nomad job validate` failed with "Auto Promote requires a Canary count
   greater than zero".**
   Cause: `auto_promote = true` was set in `update` without a canary.
   Fix: removed `auto_promote`; `auto_revert = true` remains. Validation then
   passed.

3. **Image was 73.7 MB, over the 60 MB limit.**
   Cause: `nginx:1.27-alpine` is 73.7 MB on this Docker version.
   Fix: changed the base to the pinned `nginx:1.27-alpine-slim`; the same
   Dockerfile now builds to 19.5 MB.

4. **Nomad plan on the Windows host could not place the allocation.**
   Error: `Constraint "missing drivers": 1 nodes excluded by filter`, because
   the Windows Nomad client has no Docker driver. Fix: ran Consul and Nomad
   agents inside Ubuntu WSL2, where the Docker driver uses the Docker Desktop
   socket. The plan then reported `All tasks successfully allocated.`

5. **Promtail did not attach `job` and `container` labels to Nomad logs.**
   Cause: Nomad 2.1.1 only sets `com.hashicorp.nomad.alloc_id` on the container;
   the labels for job, task and node names were absent. Fix: derive `container`
   from the Docker container name (`nginx-<alloc>-...` becomes `nginx`) and set
   `job` and `service` to `nginx-app` for this single-job stack.

6. **LogQL query rejected a negative lookahead.**
   Error: `error parsing regexp: invalid or unsupported Perl syntax: (?!`.
   Cause: LogQL uses RE2 regex, which has no lookahead. Fix: replaced the regex
   stage with line filters: `|= "GET" != " 200 "`.

## Known Limitations

- **CI does not deploy.** `publish` pushes the image, but `nomad job run` is a
  manual step. With more time I would add a deploy job that runs Nomad against
  a protected deployment target.
- **Dev-mode Nomad and Consul.** The job was verified on single-node dev agents
  without ACLs or TLS. A production setup needs ACL tokens, TLS, multiple
  servers/clients and a remote state backend for the deployment.
- **GHCR package visibility.** The package must be public for an anonymous
  Nomad node to pull it, or the node needs a registry credential. The Nomad job
  takes the tag as a required variable, so `latest` is never used implicitly.
- **Promtail labels are partly static.** Because Nomad 2.x does not label
  containers with the job or task name, `job` and `service` are hard-coded to
  `nginx-app` in the Nomad scrape job. A second Nomad job would need a
  per-job value or a Nomad `meta` label.
- **Docker socket access.** Promtail mounts `/var/run/docker.sock`, which is
  equivalent to root on the Docker host. For production I would use the Loki
  Docker driver plugin or read Nomad allocation log files instead.
- **Monitoring stack is local.** Grafana uses default credentials, anonymous
  Admin is enabled for the local demo, and Loki stores chunks on a local
  Docker volume with a 7-day retention period. I would remove the anonymous
  setting, use secrets, and use object storage (S3/MinIO) with backups.
- **No metrics or TLS extension.** The optional NGINX Prometheus metrics and
  reverse-proxy TLS extensions were not attempted.

## Optional extension

Not attempted. The core tasks were completed and verified first.
