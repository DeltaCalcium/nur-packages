{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.skystats;
  inherit (lib)
    mkEnableOption
    mkPackageOption
    mkIf
    mkOption
    nullOr
    types
    ;
  # Skystats is not in nixpkgs, so only use pkgs.skystats if an overlay provides it.
  skystatsPkgs = {
    skystats = pkgs.skystats or (pkgs.callPackage ../../../pkgs/by-name/sk/skystats/package.nix { });
  };
  coordinate = types.nullOr (types.either types.number types.str);
in
{
  options.services.skystats = {
    enable = mkEnableOption "Skystats, an ADS-B aircraft statistics application";

    package = mkPackageOption skystatsPkgs "skystats" { };

    port = mkOption {
      type = types.port;
      default = 8080;
      description = ''
        Port of the Skystats API. Skystats always listens on all interfaces.
      '';
    };

    settings = mkOption {
      type = types.submodule {
        freeformType = types.attrsOf (
          types.nullOr (
            types.oneOf [
              types.str
              types.number
            ]
          )
        );
        options = {
          READSB_AIRCRAFT_JSON = mkOption {
            type = types.str;
            example = "http://192.168.1.100:8080/data/aircraft.json";
            description = "URL of the readsb `aircraft.json` file.";
          };
          DOMESTIC_COUNTRY_ISO = mkOption {
            type = nullOr types.str;
            default = null;
            example = "GB";
            description = "ISO 2-letter code of the country the receiver is in.";
          };
          LAT = mkOption {
            type = coordinate;
            default = null;
            example = 51.4779;
            description = "Latitude of the receiver. If null, set it in {option}`services.skystats.environmentFile`.";
          };
          LON = mkOption {
            type = coordinate;
            default = null;
            example = -0.0015;
            description = "Longitude of the receiver. If null, set it in {option}`services.skystats.environmentFile`.";
          };
          RADIUS = mkOption {
            type = types.number;
            default = 500;
            description = "Distance in km from the receiver within which aircraft are recorded.";
          };
          LOG_LEVEL = mkOption {
            type = types.enum [
              "TRACE"
              "DEBUG"
              "INFO"
              "WARN"
              "ERROR"
            ];
            default = "INFO";
            description = "Logging level.";
          };
        };
      };
      default = { };
      description = ''
        Environment variables passed to Skystats. See the
        [upstream documentation](https://github.com/tomcarman/skystats#environment-variables).
        These end up in the world-readable Nix store; use
        {option}`services.skystats.environmentFile` for secrets.
      '';
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/run/secrets/skystats.env";
      description = ''
        File with additional environment variables, such as `DB_PASSWORD`.
        Skystats puts the password in a connection URL unescaped, so special
        characters in it must be percent-encoded.
      '';
    };

    database = {
      createLocally = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Whether to create a local PostgreSQL database and connect to it over
          its Unix socket, without a password.
        '';
      };
      host = mkOption {
        type = types.str;
        default = "localhost";
        description = "PostgreSQL host. Unused with {option}`services.skystats.database.createLocally`.";
      };
      port = mkOption {
        type = types.port;
        default = if cfg.database.createLocally then config.services.postgresql.settings.port else 5432;
        defaultText = lib.literalMD "the local PostgreSQL port if `createLocally` is set, otherwise `5432`";
        description = "PostgreSQL port.";
      };
      name = mkOption {
        type = types.str;
        default = "skystats";
        description = "PostgreSQL database name.";
      };
      user = mkOption {
        type = types.str;
        default = "skystats";
        description = "PostgreSQL user.";
      };
    };

    nginx = {
      enable = mkEnableOption "an nginx virtual host serving the Skystats web interface";
      hostName = mkOption {
        type = types.str;
        default = "localhost";
        example = "skystats.example.org";
        description = ''
          Name of the virtual host. Configure it further, for example for TLS,
          through {option}`services.nginx.virtualHosts`.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion =
          cfg.database.createLocally -> cfg.database.user == "skystats" && cfg.database.name == "skystats";
        message = "services.skystats.database.createLocally requires database.user and database.name to be \"skystats\".";
      }
      {
        assertion = (cfg.settings.LAT != null && cfg.settings.LON != null) || cfg.environmentFile != null;
        message = "services.skystats: set settings.LAT and settings.LON, or provide them in environmentFile.";
      }
    ];

    services.postgresql = mkIf cfg.database.createLocally {
      enable = true;
      ensureDatabases = [ cfg.database.name ];
      ensureUsers = [
        {
          name = cfg.database.user;
          ensureDBOwnership = true;
        }
      ];
    };

    systemd.services.skystats = {
      description = "Skystats ADS-B aircraft statistics";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
      ]
      ++ lib.optional cfg.database.createLocally "postgresql.target";
      requires = lib.optional cfg.database.createLocally "postgresql.target";

      environment = {
        # The only value supported upstream; "Above Me" fails if it is unset.
        ABOVE_RADIUS = "20";
      }
      // lib.mapAttrs (_: toString) (lib.filterAttrs (_: v: v != null) cfg.settings)
      // {
        # Without this, Skystats forks and writes its logs next to its binary.
        DOCKER_ENV = "true";
        API_PORT = toString cfg.port;
        # With an empty host, the PostgreSQL clients fall back to PGHOST. The
        # socket path can't be used directly as Skystats puts DB_HOST in a URL.
        DB_HOST = if cfg.database.createLocally then "" else cfg.database.host;
        DB_PORT = toString cfg.database.port;
        DB_NAME = cfg.database.name;
        DB_USER = cfg.database.user;
      }
      // lib.optionalAttrs cfg.database.createLocally {
        PGHOST = "/run/postgresql";
      };

      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        EnvironmentFile = lib.optional (cfg.environmentFile != null) cfg.environmentFile;
        DynamicUser = true;
        Restart = "on-failure";
        RestartSec = 10;

        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
      };
    };

    services.nginx = mkIf cfg.nginx.enable {
      enable = true;
      virtualHosts.${cfg.nginx.hostName} = {
        root = cfg.package.web;
        locations."/api/".proxyPass = "http://127.0.0.1:${toString cfg.port}";
      };
    };
  };
}
