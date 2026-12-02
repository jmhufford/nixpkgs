{ pkgs, ... }:

let
  fuseTest = pkgs.writeText "xo-fuse-test.js" ''
    const Fuse = require('${pkgs.xen-orchestra.appDir}/node_modules/fuse-native')
    const fs = require('fs')
    const mountpoint = process.argv[2]
    const fuse = new Fuse(mountpoint, {
      readdir: (path, cb) => cb(0, ['test-entry']),
      getattr: (path, cb) => cb(0, {
        mtime: new Date(), atime: new Date(), ctime: new Date(),
        size: 0, mode: path === '/' ? 0o40755 : 0o100644,
        uid: process.getuid(), gid: process.getgid(),
      }),
    })
    fuse.mount(err => {
      if (err) throw err
      fs.readdir(mountpoint, (err, entries) => {
        if (err || !entries.includes('test-entry')) throw err || new Error('missing entry')
        fuse.unmount(err => { if (err) throw err })
      })
    })
  '';
in

{
  name = "xen-orchestra";

  meta.maintainers = with pkgs.lib.maintainers; [ jrrom ];

  nodes.machine = {
    services.xen-orchestra.enable = true;
    users.users.fuse-test = {
      isNormalUser = true;
    };
    security.wrappers.fusermount = {
      source = "${pkgs.lib.getBin pkgs.xen-orchestra.fuse2}/bin/fusermount";
      owner = "root";
      group = "root";
      setuid = true;
    };
  };

  testScript = ''
    machine.wait_for_unit("xo-server.service")
    machine.wait_for_open_port(8080)
    machine.wait_until_succeeds("curl --fail http://localhost:8080/")
    machine.wait_until_succeeds("curl --fail http://localhost:8080/v5/")
    machine.wait_until_succeeds("curl --fail http://localhost:8080/v6/")
    machine.succeed("${pkgs.xen-orchestra.appDir}/@xen-orchestra/vmware-explorer/vectura/vectura --version")
    machine.succeed("mkdir /tmp/fuse-test && chown fuse-test /tmp/fuse-test")
    machine.succeed("runuser -u fuse-test -- env PATH=/run/wrappers/bin:${pkgs.lib.getBin pkgs.xen-orchestra.fuse2}/bin:$PATH ${pkgs.nodejs}/bin/node ${fuseTest} /tmp/fuse-test")
  '';
}
