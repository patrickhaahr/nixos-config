{ self, inputs, ... }:
{
  perSystem =
    {
      system,
      pkgs,
      lib,
      ...
    }:
    {
      packages = lib.optionalAttrs (system == "x86_64-linux") {
        yt-studio-vm-test = pkgs.testers.runNixOSTest {
          name = "yt-studio-upload-recovery";
          nodes.machine = { lib, ... }: {
            imports = [ self.modules.nixos.homelab-yt-studio ];
            options.homelab = {
              domain = lib.mkOption { default = "studio.test"; };
              privateClientsOnly = lib.mkOption {
                default = self.nixosConfigurations.zaza.config.homelab.privateClientsOnly;
              };
            };
            config = {
              services.nginx.enable = true;
              services.nginx.recommendedProxySettings = true;
              users.users.ph.isNormalUser = true;
              virtualisation.oci-containers.containers = lib.mkForce { };
              networking.hosts."127.0.0.1" = [
                "oauth2.googleapis.com"
                "youtube.googleapis.com"
                "www.googleapis.com"
              ];
              systemd.services.yt-studio-mcp = {
                wantedBy = lib.mkForce [ ];
                environment.SSL_CERT_FILE = lib.mkForce "/run/studio-test/cert.pem";
                serviceConfig = {
                  IPAddressDeny = "any";
                  IPAddressAllow = "localhost";
                };
              };
              systemd.services.fake-youtube = {
                wantedBy = [ "multi-user.target" ];
                serviceConfig = {
                  RuntimeDirectory = "studio-test";
                  WorkingDirectory = "/run/studio-test";
                };
                environment.PYTHONPATH = "${inputs.yt-studio-mcp}/tests";
                script = ''
                  ${pkgs.openssl}/bin/openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
                    -nodes -days 1 -keyout server.key -out cert.pem -subj /CN=localhost \
                    -addext 'subjectAltName=DNS:*.googleapis.com'
                  exec ${pkgs.python3}/bin/python ${./vm-google.py}
                '';
              };
              environment.systemPackages = [
                pkgs.curl
                pkgs.jq
              ];
            };
          };
          testScript = ''
            import json, shlex
            machine.start()
            machine.wait_for_unit("nginx.service")
            machine.wait_for_open_port(443, timeout=30)
            root = "/home/ph/.config/yt-studio-mcp"
            machine.succeed(f"install -d -m0700 -o ph {root}")
            machine.succeed(f"install -o ph -m0600 /run/studio-test/*.json {root}/")
            machine.succeed(f"umask 077; echo test-only >{root}-executor.key")
            machine.succeed("install -o ph -g yt-studio-mcp -m0640 /run/studio-test/clip.mp4 /srv/yt-studio/")
            request = "curl -sS -H 'Host: yt-studio.studio.test' -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' http://127.0.0.1/mcp"
            client = request + " -f -H 'Authorization: Bearer test-only' -d "

            def tool(name: str, **args: object) -> str:
                return client + shlex.quote(json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":name,"arguments":args}}))

            def ready() -> None:
                machine.succeed("systemctl start yt-studio-mcp")
                machine.wait_until_succeeds("test -S /run/yt-studio-proxy/mcp.sock", timeout=20)
                machine.wait_until_succeeds(tool("list_channels")+" | jq -e '.result.structuredContent.channels | length == 2'", timeout=30)

            ready()
            machine.succeed(request + " -d '{}' -o /dev/null -w '%{http_code}' | grep -q '^401$'")
            machine.fail("runuser -u nginx -- cat /run/yt-studio-mcp/everytype.json")
            machine.fail("runuser -u nginx -- cat /srv/yt-studio/clip.mp4")
            machine.fail("runuser -u nobody -- test -w /run/yt-studio-proxy/mcp.sock")
            start = tool("change_channel", channel="everytype", action="upload_video", params={"file":"clip.mp4", "title":"Example", "uploadKey":"clip"})
            resume = tool("change_channel", channel="everytype", action="resume_upload", params={"uploadKey":"clip"})
            state = " | jq -er .result.structuredContent.data.state"
            pending = machine.succeed(start + state).strip()
            assert pending == "pending", pending
            machine.succeed("systemctl stop yt-studio-mcp; test ! -e /run/yt-studio-mcp && test -s /var/lib/yt-studio-mcp/*-clip.json")
            ready()
            other = tool("change_channel", channel="muninfootball", action="resume_upload", params={"uploadKey":"clip"})
            machine.succeed(other + " | jq -er '.result.content[0].text | fromjson | .code' | grep -x unknown_upload")
            assert machine.succeed(resume + state).strip() == "complete"
            machine.succeed("systemctl stop yt-studio-mcp; rm /srv/yt-studio/clip.mp4")
            ready()
            assert machine.succeed(resume + state).strip() == "complete"
          '';
        };
      };
    };
}
