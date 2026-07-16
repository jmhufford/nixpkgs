{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.xen-orchestra;
  settingsFormat = pkgs.formats.toml { };
  generatedConfigFile = settingsFormat.generate "xo-server-config.toml" cfg.settings;
in
{
  meta.maintainers = with lib.maintainers; [ jrrom ];

  options.services.xen-orchestra = {
    enable = lib.mkEnableOption "Xen Orchestra";

    package = lib.mkPackageOption pkgs "xen-orchestra" { };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the configured HTTP listen ports in the firewall.";
    };

    settings = lib.mkOption {
      type = lib.types.submodule {
        freeformType = settingsFormat.type;
      };
      default = { };
      example = lib.literalExpression ''
        {
          http.listen = [
            {
              hostname = "127.0.0.1";
              port = 8080;
            }
          ];
          redis.uri = "redis://127.0.0.1:6379/0";
        }
      '';
      description = ''
        XO server configuration written to TOML. See
        <https://docs.xen-orchestra.com/configuration>.
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.path;
      default = generatedConfigFile;
      defaultText = lib.literalExpression ''
        pkgs.formats.toml { }.generate "xo-server-config.toml" config.services.xen-orchestra.settings
      '';
      description = "TOML configuration file used by xo-server.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.etc."xo-server/config.toml".source = cfg.configFile;

    services.redis.servers.xen-orchestra = {
      enable = lib.mkDefault true;
      port = lib.mkDefault 6379;
    };

    services.xen-orchestra.settings = {
      datadir = lib.mkDefault "/var/lib/xo-server/data";
      http = {
        listen = lib.mkDefault [
          {
            hostname = "127.0.0.1";
            port = 8080;
          }
        ];
        mounts = lib.mkDefault {
          "/" = cfg.package.xoWebRoot or "${cfg.package}/libexec/xen-orchestra/packages/xo-web/dist";
          "/v5" = cfg.package.xoWebRoot or "${cfg.package}/libexec/xen-orchestra/packages/xo-web/dist";
          "/v6" = cfg.package.xoWebNextRoot or "${cfg.package}/libexec/xen-orchestra/@xen-orchestra/web/dist";
        };
      };
      redis.uri = lib.mkDefault "redis://127.0.0.1:6379/0";
      remoteOptions.mountsDir = lib.mkDefault "/run/xo-server/mounts";
    };

    systemd.services.xo-server = {
      description = "XO Server";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network-online.target"
        "redis-xen-orchestra.service"
      ];
      wants = [ "network-online.target" ];
      requires = [ "redis-xen-orchestra.service" ];
      environment = {
        DEBUG = lib.mkDefault "xo:main";
        XDG_CONFIG_HOME = "/etc";
      };
      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        Restart = "always";
        StateDirectory = [
          "xo-server"
          "xo-server/data"
        ];
        RuntimeDirectory = "xo-server";
        RuntimeDirectoryMode = "0750";
        WorkingDirectory = "/var/lib/xo-server";
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall (
      builtins.filter (port: port != null) (
        map (listener: listener.port or null) cfg.settings.http.listen
      )
    );

    environment.systemPackages = [ cfg.package ];
  };
}
