{ config, ... }:

let
  domain = "paperless.anthonyd.co.nz";
  port = 8777;
  client_id = "paperless";
in
{
  # State directories created at boot with correct ownership
  # (matches USERMAP_UID / USERMAP_GID in the container)
  systemd.tmpfiles.rules = [
    "d /var/lib/paperless/data 0750 1000 100 -"
    "d /var/lib/paperless/media 0750 1000 100 -"
    "d /var/lib/paperless/export 0750 1000 100 -"
    "d /var/lib/paperless/consume 0750 1000 100 -"
    # The image's redis user. Every deploy applies this again, so another owner
    # here locks a running Redis out of its data, and it then refuses writes.
    "d /var/lib/paperless/redis 0750 999 1000 -"
  ];

  # Expected to define PAPERLESS_ADMIN_PASSWORD and PAPERLESS_SECRET_KEY
  sops.secrets.paperless-env = {
    sopsFile = ./secrets.env;
  };

  # Just the OIDC client secret, so it can be spliced into the provider JSON
  # YAML rather than secrets.env: sops-nix ignores `key` for dotenv files and
  # would substitute the whole file into the template
  sops.secrets.paperless-oidc-client-secret = {
    sopsFile = ./secrets.yaml;
    format = "yaml";
    key = "PAPERLESS_OIDC_CLIENT_SECRET";
  };

  # allauth takes the client secret inside its provider JSON, so the whole
  # variable is rendered at activation time to keep the secret out of the store
  sops.templates."paperless-oidc.env".content =
    "PAPERLESS_SOCIALACCOUNT_PROVIDERS=" + builtins.toJSON {
      openid_connect = {
        SCOPE = [ "openid" "profile" "email" ];
        OAUTH_PKCE_ENABLED = true;
        APPS = [
          {
            provider_id = "authelia";
            name = "Authelia";
            client_id = client_id;
            secret = config.sops.placeholder.paperless-oidc-client-secret;
            settings = {
              server_url = "https://auth.anthonyd.co.nz";
              token_auth_method = "client_secret_basic";
            };
          }
        ];
      };
    };

  # Arion (docker-compose) project
  virtualisation.arion.projects.paperless.settings.imports = [
    (import ./arion-compose.nix {
      secretPath = config.sops.secrets.paperless-env.path;
      oidcEnvPath = config.sops.templates."paperless-oidc.env".path;
    })
  ];

  # Caddy reverse proxy — protected by Authelia. Paperless also signs users in
  # through Authelia's OIDC, but forward auth stays to guard /admin/ and the
  # local password login, which DISABLE_REGULAR_LOGIN does not turn off
  services.caddy.virtualHosts."${domain}" = {
    extraConfig = ''
      import authelia
      reverse_proxy localhost:${toString port}
    '';
  };

  # Authelia access control: API paths bypass auth so token-based clients
  # (e.g. the QuickScan mobile app) can reach Paperless directly, everything
  # else uses 2FA
  services.authelia.instances.main.settings = {
    access_control.rules = [
      {
        domain = domain;
        policy = "bypass";
        resources = [ "^/api.*$" ];
      }
      {
        domain = domain;
        policy = "two_factor";
      }
    ];

    identity_providers.oidc.clients = [
      {
        client_id = client_id;
        client_name = "Paperless-ngx";
        # PBKDF2 digest of PAPERLESS_OIDC_CLIENT_SECRET in secrets.yaml, from
        # `authelia crypto hash generate pbkdf2`
        client_secret = "$pbkdf2-sha512$310000$vRqlLTelB0iOwcRPHxjJbw$EiRr5xdcIavgTgTT5kkTpQgq.FX3tEG5q69I/2gw27z9LpR61R0YsOPA55shr0TaQS67U/Z3AWABgV7/sWW3iw";
        public = false;
        require_pkce = true;
        pkce_challenge_method = "S256";
        # The `authelia` segment is the provider_id in the provider JSON above
        redirect_uris = [
          "https://${domain}/accounts/oidc/authelia/login/callback/"
        ];
        scopes = [
          "openid"
          "profile"
          "email"
        ];
        grant_types = [ "authorization_code" ];
        response_types = [ "code" ];
        authorization_policy = "two_factor";
        consent_mode = "implicit";
        access_token_signed_response_alg = "none";
        userinfo_signed_response_alg = "none";
        token_endpoint_auth_method = "client_secret_basic";
      }
    ];
  };

  # Backup — documents (media) and the SQLite database (data)
  services.backup.paths = map (path: path // {
    owner = "1000";
    group = "100";
    units = [ "arion-paperless.service" ];
  }) [
    {
      name = "paperless/media";
      source = "/var/lib/paperless/media";
      method = "copy-dir";
    }
    {
      name = "paperless/data";
      source = "/var/lib/paperless/data/db.sqlite3";
      method = "sqlite-dump";
    }
  ];
}
