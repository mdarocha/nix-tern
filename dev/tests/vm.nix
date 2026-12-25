{
  lib,
  module,
  pkgs,
}:
let
  user = "alice";
  uid = 1000;
  fontSize = 17;
in
pkgs.testers.runNixOSTest {
  name = "tern";

  nodes.machine = {
    imports = [ module ];

    programs.tern = {
      enable = true;
      settings.font_size = fontSize;
    };

    # Mesa's software rasterizer draws the window.
    hardware.graphics.enable = true;

    environment.systemPackages = [
      pkgs.grim
      pkgs.xdg-utils
    ];

    users.users.${user} = {
      isNormalUser = true;
      inherit uid;
      # Starts the user's service manager without a login.
      linger = true;
    };

    systemd.user.services.compositor = {
      wantedBy = [ "default.target" ];
      environment = {
        WLR_BACKENDS = "headless";
        WLR_LIBINPUT_NO_DEVICES = "1";
        WLR_RENDERER = "pixman";
      };
      serviceConfig.ExecStart = "${lib.getExe pkgs.cage} -- ${lib.getExe' pkgs.coreutils "sleep"} infinity";
    };

    virtualisation = {
      cores = 2;
      memorySize = 2048;
    };
  };

  testScript =
    { nodes, ... }:
    ''
      import json
      import shlex

      RUNTIME_DIR = "/run/user/${toString uid}"
      CONTROL = f"{RUNTIME_DIR}/tern-test.sock"
      USER_SETTINGS = "/home/${user}/.config/tern/settings.json"
      DAEMON_SCOPE = "app-so.stencil.tern.daemon-"
      PANE_SCOPE = "app-so.stencil.tern.pane-"


      def as_user(command):
          env = f"export XDG_RUNTIME_DIR={RUNTIME_DIR} WAYLAND_DISPLAY=wayland-0; "
          return f"su - ${user} -c {shlex.quote(env + command)}"


      def ctl(command):
          return as_user(f"tern ctl --control {CONTROL} {command}")


      def reply(command):
          return json.loads(machine.succeed(ctl(command)))


      # In a unit like those that desktops start apps in.
      def launch(name, command):
          return as_user(
              f"systemd-run --user --unit=app-so.stencil.tern@{name}.service"
              f" --property=ExitType=cgroup --setenv=WAYLAND_DISPLAY {command}"
          )


      def user_scopes(prefix):
          units = machine.succeed(
              as_user(f"systemctl --user list-units --state=active --output=json '{prefix}*.scope'")
          )
          return [unit["unit"] for unit in json.loads(units)]


      def new_session(name):
          return machine.succeed(as_user(f"tern new session {name}")).strip()


      def shell_pid(pane):
          return json.loads(machine.succeed(as_user(f"tern process {pane} --json")))["child"]["pid"]


      def pane_scope(pid):
          machine.wait_until_succeeds(f"grep '/{PANE_SCOPE}[^/]*\\.scope$' /proc/{pid}/cgroup", timeout=60)
          return machine.succeed(f"cat /proc/{pid}/cgroup").strip().rsplit("/", 1)[1]


      machine.wait_for_unit("multi-user.target")
      machine.wait_for_file(f"{RUNTIME_DIR}/wayland-0")

      with subtest("the package is installed"):
          version = machine.succeed(as_user("tern --version"))
          assert "${nodes.machine.programs.tern.package.version}" in version, version

          handler = machine.succeed(as_user("xdg-mime query default x-scheme-handler/tern")).strip()
          assert handler == "so.stencil.tern.url.desktop", handler

          for entry in ["so.stencil.tern.desktop", handler]:
              machine.succeed(f"grep '^Exec=tern\\b' /run/current-system/sw/share/applications/{entry}")

      with subtest("crash reports are sent only when the setting is on"):
          crashes = "/home/${user}/.local/state/tern/logs/crashes"
          machine.succeed(as_user(f"mkdir -p {crashes} && tern crash-report send"))
          # The sender takes its lock before it looks for reports.
          machine.fail(f"test -e {crashes}/send.lock")
          machine.succeed(as_user(f"mkdir -p ~/.config/tern && echo '{{\"crash_reports\": true}}' > {USER_SETTINGS}"))
          machine.succeed(as_user("tern crash-report send"))
          machine.succeed(f"test -e {crashes}/send.lock")
          machine.succeed(f"rm {USER_SETTINGS}")

      with subtest("the managed settings are in /etc"):
          managed = json.loads(machine.succeed("cat /etc/tern/settings.json"))
          assert managed["font_size"] == ${toString fontSize}, managed
          assert managed["auto_update"] is False, managed

      # A window starts the daemon too, but gives up on it after 2 seconds, too few on a machine without KVM.
      with subtest("the daemon moves to its own scope"):
          machine.succeed(launch("daemon", "tern daemon"))
          machine.wait_until_succeeds(as_user("tern ls --json"))
          # The daemon exits after a few seconds without a pane.
          panes = [new_session(name) for name in ["kept", "killed"]]
          (daemon_scope,) = user_scopes(DAEMON_SCOPE)

      with subtest("each pane has its own scope"):
          kept, killed = [shell_pid(pane) for pane in panes]
          assert pane_scope(kept) != pane_scope(killed)

      with subtest("killing a pane's scope leaves the rest running"):
          machine.succeed(as_user(f"systemctl --user kill --signal=KILL {pane_scope(killed)}"))
          machine.wait_until_fails(f"test -e /proc/{killed}")
          machine.succeed(f"test -e /proc/{kept}")
          assert user_scopes(DAEMON_SCOPE) == [daemon_scope]
          machine.succeed(as_user("tern kill session killed"))

      with subtest("a window opens"):
          machine.succeed(launch("window", f"tern --control {CONTROL}"))
          machine.wait_until_succeeds(ctl("state"))
          machine.wait_until_succeeds(ctl("state") + " | grep '\"prompt\":true'")

          machine.succeed(as_user("grim /tmp/window.png"))
          machine.copy_from_machine("/tmp/window.png")

      # Unlike `tern new`, a window starts login shells, whose PATH has no programs on NixOS.
      with subtest("a shell opened in the window has its own scope"):
          # The shell opens at once, but the command waits for the window to settle, which it doesn't do here.
          machine.execute(ctl("split right"))
          shell = shell_pid(reply("state")["focused"]["id"])
          arguments = machine.succeed(f"cat /proc/{shell}/cmdline").split("\0")
          assert "-l" in arguments, arguments
          pane_scope(shell)

      with subtest("Tern asks nothing at first launch"):
          account = reply("state")["account"]
          assert account["phase"] != "welcome", account
          dialogs = reply("system")["dialogs"]
          assert dialogs == [], dialogs

      with subtest("managed settings stay out of the user's file"):
          assert reply("state")["font"] == ${toString fontSize}
          machine.succeed(ctl("font 20"))
          machine.wait_until_succeeds(ctl("state") + " | grep '\"font\":${toString fontSize},'")

          machine.succeed(ctl("padding 12"))
          machine.wait_until_succeeds(f"grep padding_x {USER_SETTINGS}")
          saved = json.loads(machine.succeed(f"cat {USER_SETTINGS}"))
          assert saved == {"padding_x": 12, "padding_y": 12}, saved
    '';
}
