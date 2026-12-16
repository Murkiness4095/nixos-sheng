# Sheng-specific defaults for the upstream Denial module.
#
# `programs.denial.enable` stays the switch: this module adds no option of its
# own. This is a session, not a greeter: Denial ships a session entry and its
# own lock screen, and its NixOS module deliberately leaves the display manager
# to the host.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Denial 0.7 reads orientation from steinerd's system-bus sensor API. sheng
  # has no steinerd, but iio-sensor-proxy already exposes the same sensors, so
  # this bridge translates one interface to the other.
  steinerdBridge =
    pkgs.writers.writePython3Bin "steinerd-bridge"
      {
        libraries = [ pkgs.python3Packages.dbus-next ];
        # dbus-next reads annotations as D-Bus signatures ("s", "b", ...), which
        # pyflakes reports as undefined names.
        flakeIgnore = [ "F821" ];
      }
      ''
        """Expose net.hadess.SensorProxy as org.steinerd.Sensors1 for Denial."""

        import asyncio
        import logging

        from dbus_next import BusType
        from dbus_next.aio import MessageBus
        from dbus_next.service import (
            PropertyAccess,
            ServiceInterface,
            dbus_property,
            method,
        )

        log = logging.getLogger("steinerd-bridge")

        SENSOR_SERVICE = "net.hadess.SensorProxy"
        SENSOR_PATH = "/net/hadess/SensorProxy"
        SENSOR_INTERFACE = "net.hadess.SensorProxy"

        PROPERTIES_XML = """
        <node>
          <interface name="org.freedesktop.DBus.Properties">
            <signal name="PropertiesChanged">
              <arg type="s"/>
              <arg type="a{sv}"/>
              <arg type="as"/>
            </signal>
          </interface>
        </node>
        """

        CLAIMS = {
            "orientation": ("call_claim_accelerometer", "call_release_accelerometer"),
            "light": ("call_claim_light", "call_release_light"),
            "proximity": ("call_claim_proximity", "call_release_proximity"),
        }


        class Sensors(ServiceInterface):
            def __init__(self):
                super().__init__("org.steinerd.Sensors1")
                self.has_orientation = False
                self.orientation = "normal"
                self.has_light = False
                self.light = 0.0
                self.has_proximity = False
                self.near = False
                self.claims = set()
                self.proxy = None

            async def bind(self, proxy):
                self.proxy = proxy
                self.has_orientation = await proxy.get_has_accelerometer()
                self.orientation = await proxy.get_accelerometer_orientation()
                self.has_light = await proxy.get_has_ambient_light()
                self.light = await proxy.get_light_level()
                self.has_proximity = await proxy.get_has_proximity()
                self.near = await proxy.get_proximity_near()
                log.info(
                    "SensorProxy: orientation=%s(%s) light=%s(%s) proximity=%s(%s)",
                    self.has_orientation,
                    self.orientation,
                    self.has_light,
                    self.light,
                    self.has_proximity,
                    self.near,
                )

            def properties_changed(self, interface_name, changed, invalidated):
                if interface_name != SENSOR_INTERFACE:
                    return
                updates = {}
                if "HasAccelerometer" in changed:
                    self.has_orientation = changed["HasAccelerometer"].value
                    updates["HasOrientation"] = self.has_orientation
                if "AccelerometerOrientation" in changed:
                    self.orientation = changed["AccelerometerOrientation"].value
                    updates["Orientation"] = self.orientation
                if "HasAmbientLight" in changed:
                    self.has_light = changed["HasAmbientLight"].value
                    updates["HasLight"] = self.has_light
                if "LightLevel" in changed:
                    self.light = float(changed["LightLevel"].value)
                    updates["Light"] = self.light
                if "HasProximity" in changed:
                    self.has_proximity = changed["HasProximity"].value
                    updates["HasProximity"] = self.has_proximity
                if "ProximityNear" in changed:
                    self.near = changed["ProximityNear"].value
                    updates["Near"] = self.near
                if updates:
                    log.info("sensor update: %s", updates)
                    self.emit_properties_changed(updates)

            @method()
            async def Claim(self, name: "s"):
                if name in self.claims or name not in CLAIMS:
                    return
                claim, _ = CLAIMS[name]
                try:
                    await getattr(self.proxy, claim)()
                    self.claims.add(name)
                    log.info("claimed %s", name)
                except Exception as error:
                    log.warning("could not claim %s: %s", name, error)

            @method()
            async def Release(self, name: "s"):
                if name not in self.claims:
                    return
                _, release = CLAIMS[name]
                self.claims.discard(name)
                try:
                    await getattr(self.proxy, release)()
                    log.info("released %s", name)
                except Exception as error:
                    log.warning("could not release %s: %s", name, error)

            @dbus_property(access=PropertyAccess.READ)
            def HasOrientation(self) -> "b":
                return self.has_orientation

            @dbus_property(access=PropertyAccess.READ)
            def Orientation(self) -> "s":
                return self.orientation

            @dbus_property(access=PropertyAccess.READ)
            def HasLight(self) -> "b":
                return self.has_light

            @dbus_property(access=PropertyAccess.READ)
            def Light(self) -> "d":
                return self.light

            @dbus_property(access=PropertyAccess.READ)
            def HasProximity(self) -> "b":
                return self.has_proximity

            @dbus_property(access=PropertyAccess.READ)
            def Near(self) -> "b":
                return self.near


        async def sensor_proxy(bus):
            introspection = await bus.introspect(SENSOR_SERVICE, SENSOR_PATH)
            obj = bus.get_proxy_object(SENSOR_SERVICE, SENSOR_PATH, introspection)
            properties = bus.get_proxy_object(
                SENSOR_SERVICE, SENSOR_PATH, PROPERTIES_XML
            ).get_interface("org.freedesktop.DBus.Properties")
            return obj.get_interface(SENSOR_INTERFACE), properties


        async def main():
            bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
            sensors = Sensors()
            bus.export("/org/steinerd", sensors)
            reply = await bus.request_name("org.steinerd")
            log.info("owning org.steinerd: %s", reply)
            while True:
                try:
                    proxy, properties = await sensor_proxy(bus)
                    properties.on_properties_changed(sensors.properties_changed)
                    await sensors.bind(proxy)
                    break
                except Exception as error:
                    log.warning("waiting for SensorProxy: %s", error)
                    await asyncio.sleep(2)
            await bus.wait_for_disconnect()


        if __name__ == "__main__":
            logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
            asyncio.run(main())
      '';

  steinerdDbusPolicy = pkgs.writeTextDir "share/dbus-1/system.d/org.steinerd.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <policy user="root">
        <allow own="org.steinerd"/>
      </policy>
      <policy context="default">
        <allow send_destination="org.steinerd"/>
      </policy>
    </busconfig>
  '';
in
{
  config = lib.mkMerge [
    (lib.mkIf config.programs.denial.enable {
      # denial-session sources /etc/denial/session.conf when it exists. Upstream's
      # packaged copy is comments only, so this is the whole machine configuration.
      environment.etc."denial/session.conf".text = lib.mkAfter ''
        DENIAL_SHELL_PROFILE=mobile
      '';

      services.libinput.enable = lib.mkDefault true;

      # The tablet panel is not a DDC monitor; do not grant I2C access for it.
      programs.denial.ddc.enable = lib.mkDefault false;

      services.dbus.packages = [ steinerdDbusPolicy ];

      systemd.services.steinerd-bridge = {
        description = "Bridge iio-sensor-proxy to Denial's steinerd sensor API";
        wantedBy = [ "multi-user.target" ];
        wants = [ "iio-sensor-proxy.service" ];
        after = [
          "dbus.service"
          "iio-sensor-proxy.service"
        ];
        serviceConfig = {
          ExecStart = lib.getExe steinerdBridge;
          Restart = "on-failure";
          RestartSec = 2;
        };
      };
    })

    # Image auto-login. Denial has no display manager of its own, so greetd
    # starts the session and tuigreet is the fallback after it exits. A host
    # with its own greeter leaves autoLogin off and keeps that greeter.
    (lib.mkIf (config.programs.denial.enable && config.services.displayManager.autoLogin.enable) {
      services.greetd = {
        enable = lib.mkDefault true;
        settings = {
          default_session = {
            command = "${pkgs.tuigreet}/bin/tuigreet --time --remember";
            user = "greeter";
          };
          initial_session = {
            command = "${config.programs.denial.package}/bin/denial-session --start-locked";
            user = config.services.displayManager.autoLogin.user;
          };
        };
      };
    })
  ];
}
