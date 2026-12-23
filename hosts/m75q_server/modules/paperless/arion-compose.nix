{ secretPath, oidcEnvPath }:
{
  project.name = "paperless";

  # Gotenberg and Tika parse untrusted documents, which can make them send
  # requests to other hosts. An internal network has no route to the LAN or the
  # internet, though the server itself can still be reached at the gateway.
  networks.document-processing.internal = true;

  services.broker = {
    service = {
      image = "redis:8.8.6-alpine";
      hostname = "paperless-redis";

      sysctls = {
        "net.core.somaxconn" = "511";
      };

      volumes = [
        "/var/lib/paperless/redis:/data"
      ];

      restart = "unless-stopped";
    };

    out.service.deploy.resources.limits.memory = "256mb";
  };

  services.webserver = {
    service = {
      image = "ghcr.io/paperless-ngx/paperless-ngx:3.6.3";

      ports = [ "127.0.0.1:8777:8000" ];

      networks = [ "default" "document-processing" ];

      depends_on = [
        "broker"
        "gotenberg"
        "tika"
      ];

      # secretPath defines PAPERLESS_ADMIN_PASSWORD and PAPERLESS_SECRET_KEY;
      # oidcEnvPath defines PAPERLESS_SOCIALACCOUNT_PROVIDERS
      env_file = [ secretPath oidcEnvPath ];

      environment = {
        USERMAP_UID = "1000";
        USERMAP_GID = "100";

        PAPERLESS_ADMIN_USER = "anthony";
        PAPERLESS_ADMIN_MAIL = "admin@anthonyd.co.nz";

        PAPERLESS_REDIS = "redis://paperless-redis:6379";
        PAPERLESS_TIKA_ENABLED = "1";
        PAPERLESS_TIKA_GOTENBERG_ENDPOINT = "http://gotenberg:3000";
        PAPERLESS_TIKA_ENDPOINT = "http://tika:9998";

        PAPERLESS_TIME_ZONE = "Pacific/Auckland";
        PAPERLESS_URL = "https://paperless.anthonyd.co.nz";
        PAPERLESS_ALLOWED_HOSTS = "paperless.anthonyd.co.nz";
        PAPERLESS_CSRF_TRUSTED_ORIGINS = "https://paperless.anthonyd.co.nz";
        # Caddy runs on the host; the container sees the Docker bridge gateway
        PAPERLESS_TRUSTED_PROXIES = "172.16.0.0/12";

        # Sign in through Authelia (OIDC). Existing accounts are linked from
        # My Profile; no new accounts are created from Authelia logins
        PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
        PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS = "false";
        PAPERLESS_REDIRECT_LOGIN_TO_SSO = "true";

        PAPERLESS_FILENAME_FORMAT = "{{created_year}}/{{correspondent}}/{{created}} {{title}}";
        PAPERLESS_ENABLE_UPDATE_CHECK = "true";
        PAPERLESS_OCR_LANGUAGES = "eng";
        PAPERLESS_OCR_LANGUAGE = "eng";
        PAPERLESS_OCR_USER_ARGS = ''{"invalidate_digital_signatures": true}'';
        PAPERLESS_OPTIMIZE_THUMBNAILS = "false";
        PAPERLESS_TASK_WORKERS = "2";
        PAPERLESS_THREADS_PER_WORKER = "2";
        PAPERLESS_EMAIL_TASK_CRON = "disable";

        # Keep v2 behaviour; v3 changed both defaults
        PAPERLESS_CONSUMER_DELETE_DUPLICATES = "true";
        PAPERLESS_ARCHIVE_FILE_GENERATION = "always";
      };

      volumes = [
        "/var/lib/paperless/data:/usr/src/paperless/data"
        "/var/lib/paperless/media:/usr/src/paperless/media"
        "/var/lib/paperless/export:/usr/src/paperless/export"
        "/var/lib/paperless/consume:/usr/src/paperless/consume"
      ];

      healthcheck = {
        test = [ "CMD" "curl" "-fs" "-S" "--max-time" "2" "http://localhost:8000" ];
        interval = "30s";
        timeout = "10s";
        retries = 5;
      };

      labels = {
        "homepage.group" = "Productivity";
        "homepage.name" = "Paperless-ngx";
        "homepage.href" = "https://paperless.anthonyd.co.nz";
        "homepage.description" = "Document management";
        "homepage.icon" = "sh-paperless-ngx";
      };

      restart = "unless-stopped";
    };

    out.service.deploy.resources.limits = {
      cpus = "2.0";
      memory = "2gb";
    };
  };

  services.gotenberg = {
    service = {
      image = "gotenberg/gotenberg:8.40.0";

      networks = [ "document-processing" ];

      command = [
        "gotenberg"
        "--chromium-disable-javascript=true"
        "--chromium-allow-list=^file:///tmp/.*"
      ];

      restart = "unless-stopped";
    };

    out.service.deploy.resources.limits.memory = "1gb";
  };

  # The JVM sizes its default heap from the container's memory limit
  services.tika = {
    service = {
      image = "apache/tika:3.3.3.1";

      networks = [ "document-processing" ];

      restart = "unless-stopped";
    };

    out.service.deploy.resources.limits.memory = "1gb";
  };
}
