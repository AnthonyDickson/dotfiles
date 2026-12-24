# Dotfiles

NixOS, Nix, and Home Manager configurations for my desktop, server, and MacBook.

## Hosts

| Host          | Type    | Purpose                      |
| ------------- | ------- | ---------------------------- |
| `m75q`        | Desktop | Daily driver with Cosmic DE  |
| `m75q_server` | Server  | Containerised apps via Arion |
| `macbook`     | Laptop  | Standalone Home Manager      |

## Quick Start

**Desktop**: See [Desktop Setup](docs/desktop.md) for installation and
migration.

**Server**: See [Server Setup](docs/server.md) for installation and
post-install.

**MacBook**: See [MacBook Setup](docs/macbook.md) for installation and macOS
settings.

Run `dprint fmt **/*.md` to format all markdown files

## Guides

- [Desktop Setup](docs/desktop.md) — NixOS desktop installation, post-install
  steps, and migration from another install
- [MacBook Setup](docs/macbook.md) — Standalone Home Manager on macOS and
  one-time macOS settings
- [Server Architecture](docs/architecture.md) — High-level server design,
  external dependencies, and networking
- [Server Setup](docs/server.md) — NixOS server installation, Tailscale, and
  deploy keys
- [Backups](docs/backups.md) — Daily backups to Synology NAS, restore
  procedures, adding new services
- [Secret Management](docs/secrets.md) — Managing encrypted secrets with
  sops-nix and age
- [Docker Operations](docs/docker.md) — Adding projects, updating images, and
  operational commands for Arion
- [Authelia](docs/authelia.md) — MFA enrollment, user management, SMTP setup,
  and troubleshooting
- [Homepage](docs/homepage.md) — Dashboard configuration, OIDC login, and secret
  rotation
- [Forgejo](docs/forgejo.md) — Git hosting, Authelia SSO setup, SSH and HTTPS
  access, and backups
- [Logging](docs/logging.md) — Searching logs in Grafana and log alerts
- [Kavita](docs/kavita.md) — E-book server, adding books, and library scans

## Structure

```
├── flake.nix              # Flake entrypoint
├── .sops.yaml             # sops encryption rules
├── modules/
│   ├── home/              # Home Manager modules
│   └── system/            # NixOS system modules
└── hosts/
    ├── m75q/              # Desktop configuration
    └── m75q_server/       # Server configuration
        ├── projects/      # Arion compose configs per app
        └── *_secrets.env  # Encrypted secrets (safe to commit)
```
