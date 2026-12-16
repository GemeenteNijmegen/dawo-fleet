# The Sextant console on an AWS Graviton (aarch64) EC2 instance, as the CDK
# stack in infra/cdk creates it. Arm on purpose: Sextant's in-process gate
# builds each device a change touches, and every device in this fleet is an
# aarch64 Mac, so an arm server builds them natively.
#
# Site-specific values (host name, Cognito ids, the fleet repository, the
# AWS secret names) come in through `dawo.sextantAws.*`, set from site.json by
# the small flake the instance's user data writes to /etc/nixos.
{ config, lib, pkgs, modulesPath, ... }:
let
  cfg = config.dawo.sextantAws;
  secretsDir = "/var/lib/sextant-secrets";
in
{
  imports = [ (modulesPath + "/virtualisation/amazon-image.nix") ];

  options.dawo.sextantAws = {
    hostName = lib.mkOption {
      type = lib.types.str;
      description = "Public DNS name of the console (TLS certificate via Let's Encrypt).";
    };
    region = lib.mkOption { type = lib.types.str; };
    oidcIssuer = lib.mkOption { type = lib.types.str; };
    oidcClientId = lib.mkOption { type = lib.types.str; };
    ownerGroup = lib.mkOption {
      type = lib.types.str;
      default = "sextant-owners";
    };
    fleetRepoUrl = lib.mkOption {
      type = lib.types.str;
      description = "HTTPS URL of the fleet (overlay) repository on GitHub.";
    };
    secrets = {
      oidcClientSecret = lib.mkOption {
        type = lib.types.str;
        description = "Secrets Manager name holding the Cognito app client secret.";
      };
      githubToken = lib.mkOption {
        type = lib.types.str;
        description = "Secrets Manager name holding a GitHub token that may push to the fleet repository.";
      };
      consoleKeys = lib.mkOption {
        type = lib.types.str;
        description = "Secrets Manager name the console keys are backed up to (and restored from).";
      };
    };
  };

  config = {
    networking.hostName = "sextant";
    system.stateVersion = "26.05";

    # The instance is configured once from user data; after that the
    # configuration lives in /etc/nixos and is changed with nixos-rebuild.
    virtualisation.amazon-init.enable = false;

    # Shell access through AWS Systems Manager; no SSH port is open.
    services.amazon-ssm-agent.enable = true;

    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      # The gate builds whole desktops (and the Asahi kernel); keep the disk in check.
      auto-optimise-store = true;
    };
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    swapDevices = [ { device = "/var/swapfile"; size = 8192; } ];

    # Console keys and credentials. Generated once on the instance, backed up
    # to Secrets Manager, restored from there if the instance is replaced.
    # Nothing secret enters the Nix store.
    systemd.services.sextant-secrets = {
      description = "Fetch or create Sextant's keys and credentials";
      wantedBy = [ "multi-user.target" ];
      before = [ "sextant.service" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      path = [ pkgs.awscli2 pkgs.jq pkgs.coreutils ];
      environment.AWS_REGION = cfg.region;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
        StateDirectory = "sextant-secrets";
        StateDirectoryMode = "0700";
        Restart = "on-failure";
        RestartSec = 30;
      };
      script = ''
        set -eu
        get() { aws secretsmanager get-secret-value --secret-id "$1" --query SecretString --output text; }
        key() { head -c 32 /dev/urandom | base64 -w0; }

        # Console keys: restore the backup if there is one, else make and back up.
        keys="$(get ${lib.escapeShellArg cfg.secrets.consoleKeys} 2>/dev/null || true)"
        if ! printf '%s' "$keys" | jq -e '.SEXTANT_SECRET_KEY' >/dev/null 2>&1; then
          keys="$(jq -n --arg s "$(key)" --arg k "$(key)" --arg c "$(key)" \
            '{SEXTANT_SECRET_KEY:$s, SEXTANT_SESSION_KEY:$k, SEXTANT_CHECKIN_TOKEN:$c}')"
          aws secretsmanager put-secret-value \
            --secret-id ${lib.escapeShellArg cfg.secrets.consoleKeys} --secret-string "$keys" >/dev/null
        fi

        client="$(get ${lib.escapeShellArg cfg.secrets.oidcClientSecret})"

        # The GitHub token is put in by hand after the first deploy. Until it
        # is there, fail and retry every 30 seconds; the console waits.
        token="$(get ${lib.escapeShellArg cfg.secrets.githubToken})"
        case "$token" in ""|REPLACE*) echo "GitHub token not set yet in ${cfg.secrets.githubToken}"; exit 1;; esac

        {
          printf '%s' "$keys" | jq -r 'to_entries[] | "\(.key)=\(.value)"'
          echo "SEXTANT_OIDC_CLIENT_SECRET=$client"
        } > ${secretsDir}/sextant.env
        echo "machine github.com login x-access-token password $token" > ${secretsDir}/netrc
      '';
    };

    services.sextant = {
      enable = true;
      gitRemote.url = cfg.fleetRepoUrl;
      gitRemote.netrcFile = "${secretsDir}/netrc";
      environmentFile = "${secretsDir}/sextant.env";
      write = true;
      gate = "eval";
      publicUrl = "https://${cfg.hostName}";
      oidc = {
        issuer = cfg.oidcIssuer;
        clientId = cfg.oidcClientId;
        groupsClaim = "cognito:groups";
        scopes = [ "openid" "email" "profile" ];
      };
      ownerGroups = [ cfg.ownerGroup ];
    };
    systemd.services.sextant = {
      requires = [ "sextant-secrets.service" ];
      after = [ "sextant-secrets.service" ];
    };

    # TLS in front of the console, certificate from Let's Encrypt.
    services.caddy = {
      enable = true;
      virtualHosts.${cfg.hostName}.extraConfig = ''
        reverse_proxy 127.0.0.1:8080
      '';
    };
    networking.firewall.allowedTCPPorts = [ 80 443 ];
  };
}
