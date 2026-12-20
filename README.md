# RetroPie on Raspberry Pi OS Desktop: boot to desktop, add a RetroPie launcher, fix HDMI audio

[Deutsche Version](README.de.md)

This guide covers two changes to a Raspberry Pi running the Raspberry Pi OS desktop with RetroPie installed on top:

1. Boot into the desktop, and add a desktop icon that closes the desktop, starts EmulationStation full screen, and returns to the desktop when you quit EmulationStation.
2. Fix audio that doesn't work in RetroPie, including the RetroPie audio menu that reports "PulseAudio is present, but not running".

Placeholders used below:

| Placeholder | Meaning |
|---|---|
| `<user>` | The Pi's login user (the one that auto-logs in and runs RetroPie) |
| `<pi-host>` | The Pi's hostname or IP address |

The files that get installed on the Pi, plus the `hdmi-port.sh` check script, are in [files/](files/).

## Tested setup

- Raspberry Pi 4 Model B
- Raspberry Pi OS (Debian 13 "trixie"), 64-bit, desktop with the labwc (Wayland) session and LightDM auto-login
- RetroPie installed from a `RetroPie-Setup` checkout using `sudo ./retropie_setup.sh`
- Audio stack: PipeWire 1.4 with `pipewire-pulse` and WirePlumber
- Monitor with built-in speakers, connected by HDMI

Run all commands on the Pi as `<user>`, either in a terminal or over SSH (`ssh <user>@<pi-host>`). If you run `wpctl`, `pactl` or `paplay` over SSH, first set the runtime directory so they can find the user's PipeWire instance:

```bash
export XDG_RUNTIME_DIR=/run/user/$(id -u)
```

---

## Part 1: Boot to the desktop, with a launcher for RetroPie

### How it works

```mermaid
flowchart TD
    Boot --> LightDM["LightDM auto-login: labwc desktop on VT7"]
    LightDM --> Icon["Double-click the RetroPie icon"]
    Icon -->|"sudo systemd-run"| Helper["/usr/local/bin/retropie-switch (root)"]
    Helper --> Flag["create /run/retropie-requested"]
    Helper --> StopDM["stop lightdm"]
    Helper --> Getty["restart getty@tty1, switch to tty1"]
    Getty --> Profile["auto-login on tty1 runs ~/.profile, which finds the flag"]
    Profile --> ES["emulationstation, full screen"]
    ES -->|"Quit EmulationStation"| StartDM["sudo systemctl start lightdm"]
    StartDM --> LightDM
```

- The launcher uses `systemd-run` so the helper runs outside the desktop session. Otherwise, stopping LightDM would kill the helper before it finishes.
- `/run` is emptied at every boot. That way the normal tty1 auto-login at boot, which happens behind the desktop, doesn't start EmulationStation on its own.
- EmulationStation refuses to run as root, so it starts from the user's tty1 login, the same way you'd run it from the console.
- EmulationStation's Restart and Shutdown menu items keep working, because RetroPie's `emulationstation.sh` handles them.

### Prerequisites

- LightDM is set up to log `<user>` in automatically to the desktop. `/etc/lightdm/lightdm.conf` contains `autologin-user=<user>` and `autologin-session=rpd-labwc`. To set it up, run `sudo raspi-config`, then System Options / Boot / Auto Login, then Desktop Autologin.
- getty logs `<user>` in automatically on tty1. `/etc/systemd/system/getty@tty1.service.d/autologin.conf` contains `ExecStart=-/sbin/agetty --autologin <user> --noclear %I $TERM`. Raspberry Pi Imager and `raspi-config` both create this when you choose auto-login.
- `<user>` can run `sudo` without a password. This is the default for the first user on Raspberry Pi OS. Check with `sudo -n true && echo ok`.
- LightDM runs the desktop on VT7, separate from tty1. Check with `sudo fgconsole` while the desktop is showing; it should print `7`.

### Steps

#### 1. Install the helper script

Source: [files/retropie-switch](files/retropie-switch)

```bash
sudo tee /usr/local/bin/retropie-switch >/dev/null <<'EOF'
#!/bin/sh
touch /run/retropie-requested
systemctl stop lightdm
systemctl restart getty@tty1
chvt 1
EOF
sudo chmod 755 /usr/local/bin/retropie-switch
```

#### 2. Start EmulationStation from the tty1 login

Source: [files/profile-snippet.sh](files/profile-snippet.sh)

Add this block to the end of `~/.profile`. Bash reads `~/.profile` at login only if `~/.bash_profile` doesn't exist. If you have a `~/.bash_profile`, add the block there instead.

```bash
cat >> ~/.profile <<'EOF'

# started from the RetroPie desktop launcher (see /usr/local/bin/retropie-switch)
if [ "$(tty)" = /dev/tty1 ] && [ -e /run/retropie-requested ]; then
    sudo rm -f /run/retropie-requested
    emulationstation
    sudo systemctl start lightdm
fi
EOF
```

#### 3. Add the launcher to the desktop and the menu

Source: [files/RetroPie.desktop](files/RetroPie.desktop)

```bash
mkdir -p ~/.local/share/applications
cat > ~/.local/share/applications/RetroPie.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=RetroPie
Comment=Close the desktop and start EmulationStation
Exec=sudo systemd-run --no-block /usr/local/bin/retropie-switch
Icon=applications-games
Terminal=false
Categories=Game;
EOF
cp ~/.local/share/applications/RetroPie.desktop ~/Desktop/
chmod 755 ~/Desktop/RetroPie.desktop ~/.local/share/applications/RetroPie.desktop
```

The copy in `~/.local/share/applications` adds RetroPie to the Games section of the main menu.

#### 4. Optional: skip the "Execute / Open" prompt

By default, the desktop asks what to do when you double-click a launcher. To run launchers straight away:

```bash
sed -i 's/^quick_exec=0/quick_exec=1/' ~/.config/libfm/libfm.conf
```

This applies to every launcher and script on the desktop, not only RetroPie.

#### 5. Boot into the desktop

```bash
sudo systemctl set-default graphical.target
sudo reboot
```

### Check

1. After the reboot, the desktop comes up and you're logged in automatically.
2. Double-click **RetroPie**. The desktop closes and EmulationStation starts. You can confirm this over SSH:
   ```bash
   systemctl is-active lightdm               # inactive
   sudo fgconsole                            # 1
   pgrep -af emulationstation                # emulationstation processes running
   ls /run/retropie-requested                # "No such file" (the flag was used up)
   ```
3. Start a game and check that you hear sound. If you don't, continue with Part 2.
4. In EmulationStation, choose Start, then Quit, then Quit EmulationStation. The desktop comes back (`systemctl is-active lightdm` prints `active`, `sudo fgconsole` prints `7`).

---

## Part 2: Fix audio

If the monitor is on HDMI0 and games have sound, you can skip this part. Only the RetroPie audio menu still needs `pulseaudio-utils` (`sudo apt install -y pulseaudio-utils`).

### Symptoms

- No sound in EmulationStation or games.
- `aplay -l` lists three playback devices: `vc4hdmi0`, `vc4hdmi1`, and `Headphones`.
- In `retropie_setup.sh`, Configuration / tools, then audiosettings shows "PulseAudio is present, but not running", even though PipeWire is running.

### Causes

1. **`pactl` is missing.** The RetroPie audio module (`scriptmodules/supplementary/audiosettings.sh`) detects PipeWire correctly, then runs `pactl info` to check that the server is running. `pactl` comes from the `pulseaudio-utils` package, which the desktop image doesn't install. The check fails, and the menu stops with the misleading message.
2. **ALSA isn't routed through PipeWire.** Without the `pipewire-alsa` package, ALSA's `default` device is card 0, which is the HDMI0 port. RetroArch uses ALSA unless `audio_driver` is set in `retroarch.cfg`. If the monitor is on the other port (HDMI1), opening `default` fails with `audio open error: Unknown error 524` and games have no sound.
3. **WirePlumber remembers the old output.** After you move the HDMI cable, PipeWire's saved default output can still point at a port that isn't connected anymore, so it falls back to the headphone jack.

### Steps

#### 1. Use the HDMI0 port

Plug the monitor into **HDMI0**, the micro-HDMI socket next to the USB-C power input. Raspberry Pi recommends this port when you only use one display. It's also card 0, which is what ALSA uses by default.

To check which port is connected, run [files/hdmi-port.sh](files/hdmi-port.sh). It needs no root rights. It reads the connector state from `/sys/class/drm`, the monitor name from the HDMI audio ELD in `/proc/asound`, and PipeWire's default output from `wpctl`:

```bash
sh files/hdmi-port.sh
```

Example output, with the monitor on HDMI0 and audio going to it:

```
HDMI0 (card1-HDMI-A-1): connected, monitor: <monitor model>, ALSA card: vc4hdmi0
HDMI1 (card1-HDMI-A-2): disconnected
PipeWire default output: HDMI0 (hdmi:0)
```

The DRM connector `HDMI-A-1` is the HDMI0 port and `HDMI-A-2` is the HDMI1 port. After step 4, the PipeWire line should show the same port as the connected display.

#### 2. Install the missing packages

```bash
sudo apt update
sudo apt install -y pipewire-alsa pulseaudio-utils
```

- `pipewire-alsa` adds `/etc/alsa/conf.d/99-pipewire-default.conf`, so ALSA's `default` device (used by RetroArch and EmulationStation) goes through PipeWire.
- `pulseaudio-utils` provides `pactl`, which the RetroPie audio menu needs.

#### 3. Reboot

```bash
sudo reboot
```

The reboot makes WirePlumber set up an output for the HDMI port that's actually connected.

#### 4. Set the HDMI output as the default

```bash
wpctl status            # under Audio > Sinks, note the ID of "Built-in Audio Digital Stereo (HDMI)"
wpctl inspect <id> | grep -E "node.name|api.alsa.path"
# expected: node.name = "alsa_output.platform-fef00700.hdmi.hdmi-stereo", api.alsa.path = "hdmi:0"
wpctl set-default <id>
wpctl set-volume <id> 1.0
wpctl set-mute <id> 0
```

WirePlumber saves this choice, so it survives reboots.

#### 5. Check

```bash
sh files/hdmi-port.sh                                      # PipeWire output = connected HDMI port

pactl info | grep -E "Server Name|Default Sink"
# Server Name: PulseAudio (on PipeWire ...)
# Default Sink: alsa_output.platform-fef00700.hdmi.hdmi-stereo

paplay /usr/share/sounds/alsa/Front_Center.wav            # via PipeWire
aplay -D default /usr/share/sounds/alsa/Front_Center.wav  # via ALSA, as RetroArch uses it
```

You should hear "Front Center" both times. The RetroPie audio menu now says "Set audio output (PipeWire)" and lists the outputs. There, "HDMI-0" is the HDMI0 port.

If games are still silent after this, set `audio_driver = "pulse"` in `/opt/retropie/configs/all/retroarch.cfg`. This wasn't needed on the tested setup.

---

## Undoing the changes

```bash
# Part 1
sudo rm /usr/local/bin/retropie-switch
rm ~/Desktop/RetroPie.desktop ~/.local/share/applications/RetroPie.desktop
# then remove the "RetroPie desktop launcher" block from the end of ~/.profile
sed -i 's/^quick_exec=1/quick_exec=0/' ~/.config/libfm/libfm.conf
sudo systemctl set-default multi-user.target   # only if you want to boot to the console again

# Part 2 (optional; this also removes the ALSA-to-PipeWire routing)
sudo apt remove pipewire-alsa pulseaudio-utils
```
