{ victorialogsAddress }:
{ config, pkgs, ... }:

let
  domain = "grafana.anthonyd.co.nz";
  # Homepage has 3000
  port = 3001;
  client_id = "grafana";
  authelia = "https://auth.anthonyd.co.nz";
  ntfyTopic = "server-alerts";

  secret = key: {
    sopsFile = ./secrets.yaml;
    format = "yaml";
    inherit key;
    owner = "grafana";
  };
  # Grafana reads these when it starts, which keeps them out of the Nix store
  fromFile = name: "$__file{${config.sops.secrets.${name}.path}}";

  # Kavita logs its routine migrations as fatal ("This is not an error")
  errors = ''level:in(error,critical) !"Kavita.Server.ManualMigrations.MigrationService"'';

  # Fires while `query`, a LogsQL stats query over the last `minutes`, returns
  # a number above (or below) the threshold. A query that groups with `by`
  # raises one alert per group.
  mkRule =
    { uid
    , title
    , query
    , summary
    , minutes ? 5
    , evaluator ? "gt"
    , threshold ? 0
    , for ? "0s"
    , noDataState ? "OK"
    , execErrState ? "KeepLast"
    }:
    {
      inherit uid title noDataState execErrState for;
      condition = "threshold";
      annotations = { inherit summary; };
      data = [
        {
          refId = "logs";
          datasourceUid = "victorialogs";
          relativeTimeRange = { from = minutes * 60; to = 0; };
          model = {
            refId = "logs";
            expr = query;
            queryType = "stats";
          };
        }
        {
          refId = "threshold";
          datasourceUid = "__expr__";
          model = {
            refId = "threshold";
            type = "threshold";
            expression = "logs";
            conditions = [
              { evaluator = { type = evaluator; params = [ threshold ]; }; }
            ];
          };
        }
      ];
    };
in
{
  # --- Secrets ---

  sops.secrets.grafana-secret-key = secret "GRAFANA_SECRET_KEY";
  sops.secrets.grafana-admin-password = secret "GRAFANA_ADMIN_PASSWORD";
  sops.secrets.grafana-oidc-client-secret = secret "GRAFANA_OIDC_CLIENT_SECRET";
  # The ntfy module declares the same token for the ntfy server
  sops.secrets.grafana-ntfy-token = secret "GRAFANA_NTFY_TOKEN";

  # --- Grafana ---

  services.grafana = {
    enable = true;
    declarativePlugins = [ pkgs.grafanaPlugins.victoriametrics-logs-datasource ];

    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = port;
        inherit domain;
        root_url = "https://${domain}/";
      };

      security = {
        secret_key = fromFile "grafana-secret-key";
        # For the local `admin` account, a way in if Authelia is down
        admin_password = fromFile "grafana-admin-password";
        cookie_secure = true;
      };

      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };

      "auth.generic_oauth" = {
        enabled = true;
        name = "Authelia";
        inherit client_id;
        client_secret = fromFile "grafana-oidc-client-secret";
        scopes = "openid profile email groups";
        empty_scopes = false;
        auth_url = "${authelia}/api/oidc/authorization";
        token_url = "${authelia}/api/oidc/token";
        api_url = "${authelia}/api/oidc/userinfo";
        login_attribute_path = "preferred_username";
        groups_attribute_path = "groups";
        name_attribute_path = "name";
        use_pkce = true;
        auth_style = "InHeader";
        role_attribute_path = "contains(groups[*], 'admins') && 'Admin' || 'Viewer'";
      };
    };

    provision.enable = true;

    provision.datasources.settings.datasources = [
      {
        name = "VictoriaLogs";
        uid = "victorialogs";
        type = "victoriametrics-logs-datasource";
        access = "proxy";
        url = "http://${victorialogsAddress}";
        isDefault = true;
      }
    ];

    provision.alerting.contactPoints.settings.contactPoints = [
      {
        name = "ntfy";
        receivers = [
          {
            uid = "ntfy";
            type = "webhook";
            settings = {
              # ntfy formats the message itself with its built-in template
              url = "http://localhost:2586/${ntfyTopic}?template=grafana";
              httpMethod = "POST";
              authorization_scheme = "Bearer";
              authorization_credentials = fromFile "grafana-ntfy-token";
            };
          }
        ];
      }
    ];

    provision.alerting.policies.settings.policies = [
      {
        receiver = "ntfy";
        group_by = [ "alertname" ];
        group_wait = "30s";
        group_interval = "5m";
        repeat_interval = "12h";
      }
    ];

    provision.alerting.rules.settings.groups = [
      {
        name = "logs";
        folder = "Logs";
        interval = "1m";
        rules = map mkRule [
          {
            uid = "logs-error-burst";
            title = "Many errors";
            query = "${errors} | stats by (service) count() errors";
            # Long enough to keep firing for a service that retries, and logs an
            # error, every 30 seconds
            minutes = 15;
            threshold = 10;
            for = "2m";
            summary = "{{ $labels.service }} logged more than 10 errors in 15 minutes";
          }
          {
            uid = "logs-critical";
            title = "Critical error";
            query = "${errors} level:critical | stats by (service) count() errors";
            summary = "{{ $labels.service }} logged a critical error";
          }
          {
            uid = "logs-unit-failed";
            title = "Service failed";
            # A failed backup already sends its own notification
            query = ''service:systemd "Failed with result" !unit:"server-backup.service" | stats by (unit) count() failures'';
            summary = "{{ $labels.unit }} failed";
          }
          {
            uid = "logs-out-of-memory";
            title = "Out of memory";
            query = ''service:kernel "Killed process" | stats count() kills'';
            summary = "The kernel killed a process to free memory";
          }
          {
            uid = "logs-failed-logins";
            title = "Failed logins";
            query = ''service:"authelia-main" "Unsuccessful" "authentication attempt" | stats count() attempts'';
            minutes = 10;
            threshold = 4;
            summary = "5 or more failed Authelia logins in 10 minutes";
          }
          # The rules above do not change when logs stop arriving or cannot be
          # queried. Only this one reports it, so an outage is one alert.
          {
            uid = "logs-missing";
            title = "No logs";
            query = "* | stats count() entries";
            minutes = 15;
            evaluator = "lt";
            threshold = 1;
            for = "2m";
            noDataState = "Alerting";
            execErrState = "Alerting";
            summary = "No logs in 15 minutes, or VictoriaLogs is down: log alerts are not working";
          }
        ];
      }
    ];
  };

  systemd.services.grafana = {
    after = [ "victorialogs.service" "ntfy-sh.service" ];
    wants = [ "victorialogs.service" "ntfy-sh.service" ];
    serviceConfig.MemoryMax = "1G";
  };

  # --- Caddy reverse proxy ---

  # No forward auth: Grafana signs users in through Authelia (OIDC) itself
  services.caddy.virtualHosts."${domain}" = {
    extraConfig = ''
      reverse_proxy localhost:${toString port}
    '';
  };

  # --- Authelia access control and OIDC client ---

  services.authelia.instances.main.settings = {
    # Explicit rule so the domain bypasses the default deny policy
    access_control.rules = [
      {
        domain = domain;
        policy = "two_factor";
      }
    ];

    identity_providers.oidc = {
      # Grafana reads these claims from the ID token and not only from the
      # userinfo endpoint, where Authelia puts them by default
      claims_policies.grafana.id_token = [
        "email"
        "name"
        "groups"
        "preferred_username"
      ];

      clients = [
        {
          client_id = client_id;
          client_name = "Grafana";
          # PBKDF2 digest of GRAFANA_OIDC_CLIENT_SECRET in secrets.yaml
          client_secret = "$pbkdf2-sha512$310000$kp5JWwlJvwQHwTOcX1Os8g$TbWOjlPKItwItjRkxxMVvOR9KoAaWLrTDVV9Uaz8/vIxsHzE6sz7Yyep09Ah5.P9YFY..v.UpgM.gxK8ZW94EA";
          public = false;
          claims_policy = "grafana";
          redirect_uris = [
            "https://${domain}/login/generic_oauth"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
          grant_types = [ "authorization_code" ];
          response_types = [ "code" ];
          authorization_policy = "two_factor";
          consent_mode = "implicit";
          require_pkce = true;
          pkce_challenge_method = "S256";
          access_token_signed_response_alg = "none";
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_basic";
        }
      ];
    };
  };
}
