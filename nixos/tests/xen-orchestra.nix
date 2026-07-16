{ pkgs, ... }:

{
  name = "xen-orchestra";

  meta.maintainers = with pkgs.lib.maintainers; [ jrrom ];

  nodes.machine.services.xen-orchestra.enable = true;

  testScript = ''
    machine.wait_for_unit("xo-server.service")
    machine.wait_for_open_port(8080)
    machine.wait_until_succeeds("curl --fail http://localhost:8080/")
    machine.wait_until_succeeds("curl --fail http://localhost:8080/v5/")
    machine.wait_until_succeeds("curl --fail http://localhost:8080/v6/")
  '';
}
