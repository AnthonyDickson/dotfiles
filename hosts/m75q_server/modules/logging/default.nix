# Logs: journald -> Vector -> VictoriaLogs <- Grafana -> ntfy
# See docs/logging.md
{ ... }:

let
  victorialogsAddress = "127.0.0.1:9428";
in
{
  imports = [
    (import ./grafana.nix { inherit victorialogsAddress; })
  ];

  # VictoriaLogs has no login, so it must only listen on loopback
  services.victorialogs = {
    enable = true;
    listenAddress = victorialogsAddress;
    extraOptions = [
      "-retentionPeriod=30d"
      # A flood of logs drops the oldest days instead of filling the disk
      "-retention.maxDiskSpaceUsageBytes=10GiB"
    ];
  };
  systemd.services.victorialogs.serviceConfig.MemoryMax = "512M";

  # Docker logs to journald, so the journal has the containers' output as well
  # as the host services', and Vector does not need the Docker socket
  services.vector = {
    enable = true;
    journaldAccess = true;
    settings = {
      sources.journal.type = "journald";

      transforms.deduplicated = {
        type = "filter";
        inputs = [ "journal" ];
        # The Arion units repeat the output of their containers
        condition = ''!starts_with(to_string(._SYSTEMD_UNIT) ?? "", "arion-")'';
      };

      transforms.parsed = {
        type = "remap";
        inputs = [ "deduplicated" ];
        source = builtins.readFile ./parse.vrl;
      };

      sinks.victorialogs = {
        type = "elasticsearch";
        inputs = [ "parsed" ];
        endpoints = [ "http://${victorialogsAddress}/insert/elasticsearch/" ];
        api_version = "v8";
        compression = "gzip";
        # VictoriaLogs only implements Elasticsearch's insert API
        healthcheck.enabled = false;
        # The journal position only advances once entries are stored, so an
        # outage of VictoriaLogs leaves no gap
        acknowledgements.enabled = true;
        query = {
          _msg_field = "message";
          _time_field = "timestamp";
          _stream_fields = "service";
        };
      };
    };
  };
  systemd.services.vector = {
    after = [ "victorialogs.service" ];
    wants = [ "victorialogs.service" ];
    serviceConfig.MemoryMax = "512M";
  };
}
