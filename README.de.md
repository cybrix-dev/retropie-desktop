# RetroPie auf dem Raspberry Pi OS Desktop: in den Desktop booten, einen RetroPie-Starter hinzufügen, HDMI-Ton reparieren

[English version](README.md)

Diese Anleitung beschreibt zwei Änderungen an einem Raspberry Pi mit dem Raspberry Pi OS Desktop, auf dem zusätzlich RetroPie installiert ist:

1. In den Desktop booten und ein Desktop-Symbol hinzufügen, das den Desktop schließt, EmulationStation im Vollbild startet und beim Beenden von EmulationStation zum Desktop zurückkehrt.
2. Ton reparieren, der in RetroPie nicht funktioniert. Dazu gehört auch das RetroPie-Audiomenü, das „PulseAudio is present, but not running“ meldet.

Verwendete Platzhalter:

| Platzhalter | Bedeutung |
|---|---|
| `<user>` | Der Login-Benutzer des Pi (der automatisch angemeldet wird und RetroPie ausführt) |
| `<pi-host>` | Hostname oder IP-Adresse des Pi |

Die Dateien, die auf dem Pi installiert werden, sowie das Prüfskript `hdmi-port.sh` liegen in [files/](files/).

## Getestete Umgebung

- Raspberry Pi 4 Model B
- Raspberry Pi OS (Debian 13 „trixie“), 64 Bit, Desktop mit labwc-Sitzung (Wayland) und automatischer Anmeldung über LightDM
- RetroPie, installiert aus einem `RetroPie-Setup`-Checkout mit `sudo ./retropie_setup.sh`
- Audio-Stack: PipeWire 1.4 mit `pipewire-pulse` und WirePlumber
- Monitor mit eingebauten Lautsprechern, per HDMI angeschlossen

Führe alle Befehle auf dem Pi als `<user>` aus, entweder in einem Terminal oder per SSH (`ssh <user>@<pi-host>`). Wenn du `wpctl`, `pactl` oder `paplay` per SSH ausführst, setze zuerst das Laufzeitverzeichnis, damit sie die PipeWire-Instanz des Benutzers finden:

```bash
export XDG_RUNTIME_DIR=/run/user/$(id -u)
```

---

## Teil 1: In den Desktop booten, mit einem Starter für RetroPie

### Funktionsweise

```mermaid
flowchart TD
    Boot["Systemstart"] --> LightDM["Automatische Anmeldung über LightDM: labwc-Desktop auf VT7"]
    LightDM --> Icon["Doppelklick auf das RetroPie-Symbol"]
    Icon -->|"sudo systemd-run"| Helper["/usr/local/bin/retropie-switch (root)"]
    Helper --> Flag["/run/retropie-requested anlegen"]
    Helper --> StopDM["lightdm stoppen"]
    Helper --> Getty["getty@tty1 neu starten, zu tty1 wechseln"]
    Getty --> Profile["Automatische Anmeldung auf tty1 führt ~/.profile aus, das die Markierung findet"]
    Profile --> ES["emulationstation, Vollbild"]
    ES -->|"Quit EmulationStation"| StartDM["sudo systemctl start lightdm"]
    StartDM --> LightDM
```

- Der Starter verwendet `systemd-run`, damit das Hilfsskript außerhalb der Desktop-Sitzung läuft. Andernfalls würde das Stoppen von LightDM das Hilfsskript beenden, bevor es fertig ist.
- `/run` wird bei jedem Systemstart geleert. Dadurch startet die normale automatische Anmeldung auf tty1 beim Booten, die hinter dem Desktop stattfindet, EmulationStation nicht von selbst.
- EmulationStation verweigert den Start als root. Deshalb startet es aus der tty1-Anmeldung des Benutzers, genau so, als würdest du es von der Konsole aus starten.
- Die Menüpunkte Restart und Shutdown in EmulationStation funktionieren weiterhin, weil RetroPies `emulationstation.sh` sie behandelt.

### Voraussetzungen

- LightDM ist so eingerichtet, dass `<user>` automatisch am Desktop angemeldet wird. `/etc/lightdm/lightdm.conf` enthält `autologin-user=<user>` und `autologin-session=rpd-labwc`. Zum Einrichten `sudo raspi-config` ausführen, dann System Options / Boot / Auto Login, dann Desktop Autologin.
- getty meldet `<user>` automatisch auf tty1 an. `/etc/systemd/system/getty@tty1.service.d/autologin.conf` enthält `ExecStart=-/sbin/agetty --autologin <user> --noclear %I $TERM`. Sowohl der Raspberry Pi Imager als auch `raspi-config` legen diese Datei an, wenn du die automatische Anmeldung auswählst.
- `<user>` kann `sudo` ohne Passwort ausführen. Das ist unter Raspberry Pi OS die Standardeinstellung für den ersten Benutzer. Prüfen mit `sudo -n true && echo ok`.
- LightDM betreibt den Desktop auf VT7, getrennt von tty1. Prüfen mit `sudo fgconsole`, während der Desktop angezeigt wird; die Ausgabe sollte `7` sein.

### Schritte

#### 1. Das Hilfsskript installieren

Quelle: [files/retropie-switch](files/retropie-switch)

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

#### 2. EmulationStation aus der tty1-Anmeldung starten

Quelle: [files/profile-snippet.sh](files/profile-snippet.sh)

Füge diesen Block am Ende von `~/.profile` hinzu. Bash liest `~/.profile` bei der Anmeldung nur, wenn `~/.bash_profile` nicht existiert. Falls du eine `~/.bash_profile` hast, füge den Block stattdessen dort ein.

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

#### 3. Den Starter zum Desktop und zum Menü hinzufügen

Quelle: [files/RetroPie.desktop](files/RetroPie.desktop)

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

Die Kopie in `~/.local/share/applications` fügt RetroPie dem Bereich „Spiele“ im Hauptmenü hinzu.

#### 4. Optional: die Abfrage „Ausführen / Öffnen“ überspringen

Standardmäßig fragt der Desktop nach, was beim Doppelklick auf einen Starter passieren soll. So werden Starter direkt ausgeführt:

```bash
sed -i 's/^quick_exec=0/quick_exec=1/' ~/.config/libfm/libfm.conf
```

Das gilt für alle Starter und Skripte auf dem Desktop, nicht nur für RetroPie.

#### 5. In den Desktop booten

```bash
sudo systemctl set-default graphical.target
sudo reboot
```

### Prüfen

1. Nach dem Neustart erscheint der Desktop, und du bist automatisch angemeldet.
2. Doppelklicke auf **RetroPie**. Der Desktop wird geschlossen und EmulationStation startet. Per SSH lässt sich das bestätigen:
   ```bash
   systemctl is-active lightdm               # inactive
   sudo fgconsole                            # 1
   pgrep -af emulationstation                # emulationstation-Prozesse laufen
   ls /run/retropie-requested                # "No such file" (die Markierung wurde verbraucht)
   ```
3. Starte ein Spiel und prüfe, ob Ton zu hören ist. Falls nicht, mach mit Teil 2 weiter.
4. Wähle in EmulationStation Start, dann Quit, dann Quit EmulationStation. Der Desktop kehrt zurück (`systemctl is-active lightdm` gibt `active` aus, `sudo fgconsole` gibt `7` aus).

---

## Teil 2: Ton reparieren

Wenn der Monitor an HDMI0 hängt und der Ton in Spielen funktioniert, kannst du diesen Teil überspringen. Nur das RetroPie-Audiomenü braucht dann noch `pulseaudio-utils` (`sudo apt install -y pulseaudio-utils`).

### Symptome

- Kein Ton in EmulationStation oder in Spielen.
- `aplay -l` listet drei Wiedergabegeräte auf: `vc4hdmi0`, `vc4hdmi1` und `Headphones`.
- In `retropie_setup.sh` zeigt Configuration / tools, dann audiosettings die Meldung „PulseAudio is present, but not running“, obwohl PipeWire läuft.

### Ursachen

1. **`pactl` fehlt.** Das RetroPie-Audiomodul (`scriptmodules/supplementary/audiosettings.sh`) erkennt PipeWire korrekt und führt dann `pactl info` aus, um zu prüfen, ob der Server läuft. `pactl` stammt aus dem Paket `pulseaudio-utils`, das im Desktop-Image nicht installiert ist. Die Prüfung schlägt fehl, und das Menü bricht mit der irreführenden Meldung ab.
2. **ALSA wird nicht über PipeWire geleitet.** Ohne das Paket `pipewire-alsa` ist das ALSA-Gerät `default` die Karte 0, also der HDMI0-Anschluss. RetroArch verwendet ALSA, sofern `audio_driver` nicht in `retroarch.cfg` gesetzt ist. Hängt der Monitor am anderen Anschluss (HDMI1), schlägt das Öffnen von `default` mit `audio open error: Unknown error 524` fehl, und Spiele haben keinen Ton.
3. **WirePlumber merkt sich die alte Ausgabe.** Nachdem du das HDMI-Kabel umgesteckt hast, kann die gespeicherte Standardausgabe von PipeWire noch auf einen Anschluss zeigen, der nicht mehr verbunden ist. Dann weicht PipeWire auf die Kopfhörerbuchse aus.

### Schritte

#### 1. Den HDMI0-Anschluss verwenden

Schließe den Monitor an **HDMI0** an, die Micro-HDMI-Buchse direkt neben dem USB-C-Stromanschluss. Raspberry Pi empfiehlt diesen Anschluss, wenn nur ein Display verwendet wird. Er ist außerdem Karte 0, die ALSA standardmäßig verwendet.

Um zu prüfen, welcher Anschluss verbunden ist, führe [files/hdmi-port.sh](files/hdmi-port.sh) aus. Das Skript braucht keine Root-Rechte. Es liest den Verbindungsstatus aus `/sys/class/drm`, den Monitornamen aus den HDMI-Audio-ELD-Daten in `/proc/asound` und die Standardausgabe von PipeWire über `wpctl`:

```bash
sh files/hdmi-port.sh
```

Beispielausgabe, wenn der Monitor an HDMI0 hängt und der Ton dorthin geht:

```
HDMI0 (card1-HDMI-A-1): connected, monitor: <monitor model>, ALSA card: vc4hdmi0
HDMI1 (card1-HDMI-A-2): disconnected
PipeWire default output: HDMI0 (hdmi:0)
```

Der DRM-Anschluss `HDMI-A-1` ist der Anschluss HDMI0, `HDMI-A-2` ist HDMI1. Nach Schritt 4 sollte die PipeWire-Zeile denselben Anschluss zeigen wie das verbundene Display.

#### 2. Die fehlenden Pakete installieren

```bash
sudo apt update
sudo apt install -y pipewire-alsa pulseaudio-utils
```

- `pipewire-alsa` legt `/etc/alsa/conf.d/99-pipewire-default.conf` an, sodass das ALSA-Gerät `default` (das RetroArch und EmulationStation verwenden) über PipeWire läuft.
- `pulseaudio-utils` stellt `pactl` bereit, das das RetroPie-Audiomenü benötigt.

#### 3. Neu starten

```bash
sudo reboot
```

Durch den Neustart richtet WirePlumber eine Ausgabe für den HDMI-Anschluss ein, der tatsächlich verbunden ist.

#### 4. Die HDMI-Ausgabe als Standard festlegen

```bash
wpctl status            # unter Audio > Sinks die ID von "Built-in Audio Digital Stereo (HDMI)" notieren
wpctl inspect <id> | grep -E "node.name|api.alsa.path"
# erwartet: node.name = "alsa_output.platform-fef00700.hdmi.hdmi-stereo", api.alsa.path = "hdmi:0"
wpctl set-default <id>
wpctl set-volume <id> 1.0
wpctl set-mute <id> 0
```

WirePlumber speichert diese Auswahl, sie bleibt also über Neustarts hinweg erhalten.

#### 5. Prüfen

```bash
sh files/hdmi-port.sh                                      # PipeWire-Ausgabe = verbundener HDMI-Anschluss

pactl info | grep -E "Server Name|Default Sink"
# Server Name: PulseAudio (on PipeWire ...)
# Default Sink: alsa_output.platform-fef00700.hdmi.hdmi-stereo

paplay /usr/share/sounds/alsa/Front_Center.wav            # über PipeWire
aplay -D default /usr/share/sounds/alsa/Front_Center.wav  # über ALSA, so wie RetroArch es verwendet
```

Du solltest beide Male „Front Center“ hören. Das RetroPie-Audiomenü zeigt jetzt „Set audio output (PipeWire)“ und listet die Ausgaben auf. Dort entspricht „HDMI-0“ dem Anschluss HDMI0.

Falls Spiele danach immer noch stumm sind, setze `audio_driver = "pulse"` in `/opt/retropie/configs/all/retroarch.cfg`. In der getesteten Umgebung war das nicht nötig.

---

## Änderungen rückgängig machen

```bash
# Teil 1
sudo rm /usr/local/bin/retropie-switch
rm ~/Desktop/RetroPie.desktop ~/.local/share/applications/RetroPie.desktop
# danach den Block "RetroPie desktop launcher" am Ende von ~/.profile entfernen
sed -i 's/^quick_exec=1/quick_exec=0/' ~/.config/libfm/libfm.conf
sudo systemctl set-default multi-user.target   # nur, wenn wieder in die Konsole gebootet werden soll

# Teil 2 (optional; entfernt auch die Weiterleitung von ALSA an PipeWire)
sudo apt remove pipewire-alsa pulseaudio-utils
```
