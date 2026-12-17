# Loki, Promtail and Grafana setup

This file records how the log stack in `monitoring/` was started, which labels
Promtail attaches, which LogQL queries were run, what they returned, and the
problems hit while building it.

## 1. Files in this directory

| File | Purpose |
| --- | --- |
| `docker-compose.yaml` | Starts Loki `3.2.1`, Promtail `3.2.1` and Grafana `11.3.0` with pinned tags. Mounts the Grafana datasource provisioning file. |
| `loki-config.yaml` | Loki single-binary config: filesystem storage, TSDB schema v13, 7-day retention. |
| `promtail-config.yaml` | Promtail config: Docker service discovery through the Docker socket. |
| `grafana/provisioning/datasources/loki.yaml` | Grafana datasource provisioning for Loki (`http://loki:3100`, default data source). |

## 2. Start the stack

```bash
cd monitoring
docker compose up -d
docker compose ps
```

Observed output:

```text
NAME       IMAGE                    COMMAND                  SERVICE    CREATED          STATUS
grafana    grafana/grafana:11.3.0   "/run.sh"                grafana    16 seconds ago   Up 16 seconds
loki       grafana/loki:3.2.1       "/usr/bin/loki -conf…"   loki       16 seconds ago   Up 16 seconds
promtail   grafana/promtail:3.2.1   "/usr/bin/promtail -c…"  promtail   16 seconds ago   Up 16 seconds
```

Check Loki is ready:

```bash
curl -s http://localhost:3100/ready
```

Observed output: `ready` (after the ingester 15-second start-up wait).

Open Grafana at <http://localhost:3000>. The login is `admin` / `admin`.
The compose file also enables anonymous Admin access for this local demo only,
so the Explore URL can be opened without a login screen. Remove those two
`GF_AUTH_ANONYMOUS_*` variables for any shared environment.

The Loki data source is provisioned automatically. Grafana loads
`grafana/provisioning/datasources/loki.yaml` (mounted at
`/etc/grafana/provisioning/datasources/loki.yaml`) at start-up, so the Explore
page works without adding the data source by hand. Check it with:

```bash
curl -s -u admin:admin http://localhost:3000/api/datasources
```

Observed output from a fresh Grafana volume (no manual data source added):

```json
[{"id":1,"uid":"P8E80F9AEF21F6940","orgId":1,"name":"Loki","type":"loki","typeName":"Loki","typeLogoUrl":"public/app/plugins/datasource/loki/img/loki_icon.svg","access":"proxy","url":"http://loki:3100","user":"","database":"","basicAuth":false,"isDefault":true,"jsonData":{},"readOnly":false}]
```

## 3. How logs get into Loki

Promtail mounts `/var/run/docker.sock` read-only and uses `docker_sd_configs`
to find containers. It has two scrape jobs:

### `nomad-docker`

Keeps containers that have the Nomad label
`com.hashicorp.nomad.alloc_id`. This is how Nomad allocation logs enter Loki.

### `docker-labelled`

Keeps containers that were started with `--label service=<name>`. Used for a
local `docker run` container. Start the application like this:

```bash
docker run -d --name nginx-app \
  --label job=nginx-app --label service=nginx-app \
  -p 8080:8080 nginx-app:<tag>
```

## 4. Label set

| Label | Source | Example |
| --- | --- | --- |
| `job` | Docker label `job` for local containers; hard-coded to `nginx-app` in the Nomad scrape job (see Known Limitations in the README) | `nginx-app` |
| `container` | Container name (`nginx-<alloc>-...` is shortened to the task name for Nomad) | `nginx` or `nginx-app` |
| `service` | Compose label or the Nomad job's service name | `nginx-app` |
| `nomad_alloc_id` | Docker label `com.hashicorp.nomad.alloc_id` | `9bc9f306-dd61-80e9-da7b-09edfa2a0dfc` |
| `stream` | Docker log stream | `stdout` |

Observed series for the Nomad allocation:

```json
{"stream":"stdout","container":"nginx","job":"nginx-app",
 "nomad_alloc_id":"9bc9f306-dd61-80e9-da7b-09edfa2a0dfc",
 "service":"nginx-app","service_name":"nginx-app"}
```

## 5. LogQL queries and results

### Query 1 - all application logs

```logql
{job="nginx-app", container="nginx-app"}
```

Returned the container start-up lines and the access log for `GET /` and
`GET /healthz`.

### Query 2 - non-200 access logs (local container)

```logql
{job="nginx-app", container="nginx-app"} |= "GET" != " 200 "
```

Result (after a request to a missing path, `curl -s -o /dev/null http://localhost:8080/does-not-exist`):

```text
172.17.0.1 - - [16/Dec/2026:07:01:24 +0000] "GET /does-not-exist HTTP/1.1" 404 146 "-" "curl/8.22.0"
```

### Query 3 - non-200 access logs from the Nomad allocation

```logql
{job="nginx-app", nomad_alloc_id!=""} |= "GET" != " 200 "
```

Result (after `curl -s -o /dev/null http://127.0.0.1:28171/nomad-missing-5`):

```text
172.17.0.1 - - [17/Dec/2026:07:01:52 +0000] "GET /nomad-missing-5 HTTP/1.1" 404 146 "-" "curl/8.18.0"
```

The Grafana Explore screenshot for Query 2 is stored at
`docs/screenshots/grafana-explore.png` and is shown in the main README.

## 6. Problems hit and fixes

1. **LogQL regex error.** The first query used a negative lookahead:
   `{...} |~ "GET .* (?!200)[0-9]{3} "`. Loki returned
   `error parsing regexp: invalid or unsupported Perl syntax: (?!`.
   LogQL uses RE2, which does not support lookahead. Fix: use the line filter
   `|= "GET" != " 200 "` instead.

2. **Missing `job`, `container` and `service` labels on Nomad logs.** The first
   Promtail config read `com.hashicorp.nomad.job.name`, `...task.name` and
   `...node.name` labels. On Nomad 2.1.1 the Docker container only has
   `com.hashicorp.nomad.alloc_id`, so those labels were empty. Fix: take
   `container` from the Docker container name (removing the alloc suffix) and
   set `job` and `service` to `nginx-app`, since this stack deploys one Nomad
   job. `nomad_alloc_id` still comes from the Nomad label.

3. **Grafana Explore access denied.** Anonymous users with role `Viewer` got
   `Access denied ... permissions="action:datasources:explore"` and `/explore`
   redirected to the home page. Fix for this local demo: set
   `GF_AUTH_ANONYMOUS_ORG_ROLE` to `Admin` in `monitoring/docker-compose.yaml`.
   With a normal login (`admin` / `admin`) the default role is not needed.

4. **Old Explore URL format.** A URL with `?orgId=1&left={...}` redirected to
   `/`. Grafana 11.3 accepts the pane format
   `?orgId=1&schemaVersion=1&panes={"a":{...}}`. That is the format used for
   the screenshot.

5. **Promtail duplicated target logs.** Each container was logged twice
   (`added Docker target` appeared two times) because the two scrape configs
   both see the same Docker socket. Only one job keeps a given container
   (Nomad label job or service label job), so entries are not duplicated in
   Loki; the duplicate log lines are Promtail discovery messages.

## 7. Stop the stack

```bash
cd monitoring
docker compose down          # keep the Loki and Grafana volumes
docker compose down -v       # also remove stored logs and dashboards
```
