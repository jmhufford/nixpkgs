# Xen Orchestra {#module-services-xen-orchestra}

[Xen Orchestra](https://xen-orchestra.com/) is a web interface and server for
managing XCP-ng and XenServer infrastructure.

## Quick start {#module-services-xen-orchestra-quick-start}

The following configuration starts Xen Orchestra on
`http://127.0.0.1:8080` with a local Redis instance:

```nix
{
  services.xen-orchestra.enable = true;
}
```

To listen on all interfaces and open the firewall port:

```nix
{
  services.xen-orchestra = {
    enable = true;
    openFirewall = true;
    settings.http.listen = [
      {
        hostname = "0.0.0.0";
        port = 8080;
      }
    ];
  };
}
```

On first startup, Xen Orchestra creates the administrator account
`admin@admin.net` with password `admin`. Change this password immediately,
especially before exposing the service to a network.

The service runs as root because backup and restore operations can require
mounting filesystems and accessing NBD and LVM devices. Configuration under
{option}`services.xen-orchestra.settings` is written to a TOML file in the Nix
store; do not put secrets in this option. See the
[upstream configuration documentation](https://docs.xen-orchestra.com/configuration)
for available settings.

The packaged FUSE 2 library uses `fusermount` for unprivileged mounts. If you
run Xen Orchestra's FUSE tools as a non-root user, configure a setuid wrapper:

```nix
{
  security.wrappers.fusermount = {
    source = "${lib.getBin pkgs.xen-orchestra.fuse2}/bin/fusermount";
    owner = "root";
    group = "root";
    setuid = true;
  };
}
```
