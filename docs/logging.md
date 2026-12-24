# Logging

Logs from every service are searchable in Grafana at
`https://grafana.anthonyd.co.nz`, and Grafana sends alerts about them to ntfy.

```
journald → Vector → VictoriaLogs ← Grafana → ntfy (topic `server-alerts`)
```

- **journald** already has everything: Docker uses the `journald` log driver, so
  container output is there next to the host services' logs.
- **Vector** reads the journal, drops the `arion-*` units (they repeat their
  containers' output) and works out each line's service and level.
- **VictoriaLogs** keeps 30 days, or 10 GiB if that is reached first. It has no
  login, so it listens on `127.0.0.1:9428` only.
- **Grafana** signs users in through Authelia. The `admins` group gets the Admin
  role and everyone else is a Viewer, who can read all logs.

Not included: Caddy's access logs (`/var/log/caddy`). Budgeteur and Lustre Todos
also write a log file, but it repeats their console output, which is collected.

## Configuration

Everything is in `hosts/m75q_server/modules/logging/`:

| File           | Contents                                                             |
| -------------- | -------------------------------------------------------------------- |
| `default.nix`  | VictoriaLogs and Vector                                              |
| `parse.vrl`    | How a line's service, level and message are found                    |
| `grafana.nix`  | Grafana, alert rules, Caddy vhost and Authelia client                |
| `secrets.yaml` | Grafana's secrets, and its ntfy token (also read by the ntfy module) |

The data source, alert rules and contact point are provisioned, so change them
in `grafana.nix` and not in Grafana. Grafana's database is not backed up:
dashboards made in the UI would be lost with the server.

## First deploy

1. Subscribe to the `server-alerts` topic in the ntfy app, as `reader`.
2. Sign in to Grafana with Authelia and check that your role is Admin.
3. In **Alerting → Contact points**, use **Test** on `ntfy`.

For the first minute after its first start, Grafana has not loaded the
provisioned notification policy yet, so alerts are not sent.

If Authelia is down, sign in as `admin` with the password from `sudo cat
/run/secrets/grafana-admin-password` on the server. Grafana only reads that
password when it first creates its database.

## Searching

In **Explore**, with
[LogsQL](https://docs.victoriametrics.com/victorialogs/logsql/):

```
service:"jellyfin-jellyfin-1" level:error
service:"authelia-main" "Unsuccessful"
level:in(error,critical) | stats by (service) count() errors
```

`service` is the container name, or the systemd unit without `.service`. `level`
is `debug`, `info`, `warning`, `error`, `critical` or `unknown`. Lines of a
stack trace are separate entries, usually with the level `unknown`.

## Alerts

| Alert          | Fires when                                                       |
| -------------- | ---------------------------------------------------------------- |
| Many errors    | A service logs more than 10 errors in 5 minutes                  |
| Critical error | A service logs a critical or fatal error                         |
| Service failed | A systemd unit fails (except the backup, which sends its own)    |
| Out of memory  | The kernel kills a process to free memory                        |
| Failed logins  | 5 or more failed Authelia logins in 10 minutes                   |
| No logs        | No logs arrive for 15 minutes, or VictoriaLogs cannot be queried |

An alert that keeps firing is repeated every 12 hours. None of this can report
that the server itself, Grafana or ntfy is down.

To delete a rule, remove it from the list in `grafana.nix` and also list its
`uid`, or Grafana keeps the old copy. The entry can go after the next deploy:

```nix
services.grafana.provision.alerting.rules.settings.deleteRules = [
  { uid = "logs-example"; }
];
```

## Troubleshooting

```bash
systemctl status victorialogs vector grafana
# Entries stored in the last 5 minutes
curl -s http://127.0.0.1:9428/select/logsql/query -d 'query=_time:5m | stats count()'
```
