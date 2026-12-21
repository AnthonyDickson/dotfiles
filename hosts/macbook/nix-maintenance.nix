# Scheduled Nix store GC and optimisation, matching nix.gc/nix.optimise on
# the NixOS hosts. Home Manager has no nix.optimise, and its nix.gc passes
# `options` to launchd as a single argument, which breaks
# `--delete-older-than 90d`, so both are plain launchd agents.
#
# They run as this user through the Nix daemon: GC deletes old generations of
# this user's profiles only, then collects the whole store.
{ config, ... }:
let
  # The daemon's own Nix, so the client always matches it.
  nixBin = "/nix/var/nix/profiles/default/bin";
  logDir = "${config.home.homeDirectory}/Library/Logs";
in
{
  launchd.agents = {
    nix-gc = {
      enable = true;
      config = {
        ProgramArguments = [
          "${nixBin}/nix-collect-garbage"
          "--delete-older-than"
          "90d"
        ];
        # Mondays at 10:00. launchd runs a job missed while asleep on wake.
        StartCalendarInterval = [
          {
            Weekday = 1;
            Hour = 10;
            Minute = 0;
          }
        ];
        StandardOutPath = "${logDir}/nix-gc.log";
        StandardErrorPath = "${logDir}/nix-gc.log";
        ProcessType = "Background";
      };
    };

    nix-optimise = {
      enable = true;
      config = {
        ProgramArguments = [
          "${nixBin}/nix"
          "store"
          "optimise"
        ];
        # After GC, so it doesn't hard-link paths about to be deleted.
        StartCalendarInterval = [
          {
            Weekday = 1;
            Hour = 11;
            Minute = 0;
          }
        ];
        StandardOutPath = "${logDir}/nix-optimise.log";
        StandardErrorPath = "${logDir}/nix-optimise.log";
        ProcessType = "Background";
      };
    };
  };
}
