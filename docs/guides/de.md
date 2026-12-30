# Winvela verwenden

**Winvela 0.28.4** | macOS 14+ | Apple silicon

[Alle Sprachen](../../README.md#user-guides) | [RDP](#mit-einem-pc-verbinden) | [VPN](#vpn) | [VNC](#vnc) | [SSH / SFTP](#ssh-und-sftp) | [Remoteunterstützung](#remoteunterstützung) | [MCP + Codex](#winvela-mcp)

## Mit einem PC verbinden

1. Drücke **⌘N**. Gib den Computernamen oder die IP-Adresse, den Port (meist 3389) und den Windows-Benutzernamen ein. Verwende bei Bedarf `DOMAIN\user`.
2. Gib dein Windows-Passwort ein. Soll Winvela es auf diesem Mac speichern, aktiviere „**Anmeldedaten im Schlüsselbund sichern**“. Sichere das Profil mit **⌘S**.
3. Wähle „**Verbinden**“. Eventuell fragt macOS nach dem Zugriff auf das lokale Netzwerk. Erscheint „**Zertifikat prüfen**“, gleiche den SHA-256-Fingerabdruck über einen vertrauenswürdigen Kanal mit dem PC-Besitzer oder der Administration ab. Brich ab, wenn du ihn nicht bestätigen kannst.
4. „**Einmal verbinden**“ lässt den gespeicherten Fingerabdruck unverändert. „**Merken und verbinden**“ speichert den geprüften Fingerabdruck für alle Profile mit demselben Host und Port. Prüfe bei einer Änderung den neuen Fingerabdruck vor dem Bestätigen. Zum Löschen klicke mit der rechten Maustaste auf den PC und wähle „**Zertifikat vergessen**“.

Mit „**Importieren**“ übernimmst du Verbindungen aus Windows App oder aus `.rdp`-Dateien. Du kannst Dateien auch auf das Formular ziehen. Prüfe vor dem Sichern Adressen und Konten. Winvela übernimmt keine Passwörter und überspringt Profile für RemoteApp und RD Gateway. Ist der Export aus Windows App nicht verfügbar, verwende `.rdp`-Dateien.

## VPN

**Einstellungen** (⌘,) → **VPN-Profile** → **VPN…** → **Importieren…**

Importiere eine vertrauenswürdige `.conf`-Datei für WireGuard oder AmneziaWG oder eine `.ovpn`-Datei für OpenVPN. Winvela speichert sie im Schlüsselbund und nutzt sie nur für ausgewählte Verbindungen.

OpenVPN benötigt ein Profil mit eingebetteten Zertifikaten und Schlüsseln. Bei `auth-user-pass` gib beim Import deine VPN-Zugangsdaten ein.

Benenne das Profil, speichere es und teste die Verbindung. Wähle das VPN beim PC aus und drücke **⌘S**. Der Tunnel wird mit der letzten Sitzung geschlossen.

Verwende die interne IP-Adresse oder einen Namen, den das VPN per DNS auflöst. `AllowedIPs` gilt nur für WireGuard und AmneziaWG. Bei einem VPN-Ausfall verbindet sich Winvela nicht direkt.

## Remoteunterstützung

**Ablage → Windows-Einladung prüfen…**

`.msrcIncident` (v2) — Gib das Passwort der Einladung ein. Winvela prüft die Datei auf diesem Mac, ohne eine Verbindung zum PC herzustellen oder das Passwort zu speichern.

**Ansicht anfordern** (SHA-2) — Experimentell. Wähle eine Adresse in einem vertrauenswürdigen Netzwerk oder VPN. Der Bildschirm erscheint nach der Freigabe unter Windows. Klicke auf **Steuerung anfordern** und warte auf die separate Freigabe unter Windows. Mit **Esc** kehrst du zur Ansicht zurück.

Lehnt die Person am PC die Steuerung ab oder entzieht sie dir, kannst du weiter zusehen. Bleibt die Antwort 60 Sekunden aus, verbinde dich für eine neue Anfrage erneut. Schließe das Fenster zum Beenden. Zwischenablage, Dateiübertragung, Ton und Mikrofon stehen hier nicht zur Verfügung.

## VNC

**⌘N** → **Protokoll** → **VNC**

Wähle **VNC** und gib Serveradresse, Port (meist 5900) und VNC-Passwort ein. Gib 1 bis 8 druckbare ASCII-Zeichen ein.

Der Server legt die Auflösung fest. Audio, gemeinsame Zwischenablage und Windows-Anzeigeeinstellungen sind nur mit RDP verfügbar.

Direkte VNC-Verbindungen sind unverschlüsselt. Verwende ein vertrauenswürdiges Netzwerk oder VPN und ein eigenes VNC-Passwort.

Verbinde dich zuerst per SSH mit demselben Computer. Prüfe und speichere seinen Hostschlüssel. Wähle unter **SSH-Tunnel** ein SSH-Profil mit gespeichertem Passwort oder einem privaten Schlüssel ohne Passphrase. Erlaube am VNC-Server nur lokale Verbindungen. Winvela verbindet sich über SSH mit dem VNC-Port auf `127.0.0.1`. Bei einem Fehler gibt es keinen automatischen Wechsel zu einer Direktverbindung.

## SSH und SFTP

Drücke **⌘N** und wähle **SSH** für das integrierte Terminal oder **SFTP** für den Dateizugriff. Lege für jedes Protokoll ein eigenes Profil an. Gib die Serveradresse, den Port (meist 22) und den Benutzernamen ein. Wähle unter „**Authentifizierung**“ die Anmeldemethode.

- „**Passwort**“ ist voreingestellt. Gib das Serverpasswort ein. Mit „**Anmeldedaten im Schlüsselbund sichern**“ speichert Winvela die Passwörter für SSH und SFTP getrennt.
- Wähle für die Anmeldung per Schlüssel „**Privater Schlüssel**“. Klicke auf „**Schlüssel auswählen…**“ und öffne die private Schlüsseldatei. Sie liegt oft im ausgeblendeten Ordner `~/.ssh`. Die Datei mit der Endung `.pub` enthält den öffentlichen Schlüssel. Ist der private Schlüssel verschlüsselt, gib bei jeder Verbindung die Passphrase ein. Das Profil speichert nur den Pfad zur Schlüsseldatei. Winvela speichert die Passphrase nicht.

Wähle „**Verbinden**“. Gleiche den SHA-256-Fingerabdruck des Serverschlüssels über einen vertrauenswürdigen Kanal mit dem Administrator ab. Mit „**Merken und verbinden**“ gilt der Schlüssel für SSH und SFTP an derselben Adresse und demselben Port als vertrauenswürdig. Wenn sich der Schlüssel ändert, prüfe den neuen Fingerabdruck, bevor du ihn bestätigst. Brich die Verbindung im Zweifel ab.

Im **SSH**-Terminal wartet Winvela in jeder Zeile auf die Rückmeldung des Servers zum ersten Zeichen und zeigt dann weitere Zeichen sofort als Vorschau an. Programme auf dem Server können die Eingabe ohne Vorwarnung ausblenden. Schalte die Vorschau vor der Eingabe vertraulicher Daten über das Tastatursymbol in der Symbolleiste aus. Die Einstellung gilt für die aktuelle Sitzung.

Öffne in **SFTP** einen Ordner per Doppelklick. Mit **⌘↑** gelangst du eine Ebene nach oben. Klicke auf „**Hochladen**“, um Dateien und Ordner auf dem Mac auszuwählen und in den geöffneten Serverordner zu übertragen. Markiere zum Herunterladen die Objekte auf dem Server, klicke auf „**Herunterladen**“ und wähle einen Zielordner auf dem Mac. Halte **⌘** für einzelne Objekte oder **Shift** für einen Bereich gedrückt.

In beiden Richtungen werden alle Unterordner übertragen, auch leere. Schließe symbolische Links und Spezialdateien aus. Wähle einen Zielordner ohne gleichnamige Objekte. Winvela überschreibt keine vorhandenen Daten. Du kannst die Geschwindigkeit und Restzeit verfolgen oder die Übertragung abbrechen.

## Mehrere Desktops verwalten

Klicke auf die schwebende Taste, um die Symbolleiste einzublenden. Du kannst die Taste verschieben. Das Seitenleistensymbol öffnet die Liste der Sitzungen und Verbindungen. Wähle „**Verbergen**“ oder hefte die Leiste an, um über dem Desktop Platz dafür zu reservieren.

Mit „**In eigenem Fenster öffnen**“ merkt sich Winvela Größe und Position des Fensters für diesen PC. Du kannst laufende Sitzungen ohne Neuverbindung zwischen Fenstern verschieben. Schließt du ein separates Fenster, bleibt die Verbindung in der Sitzungsliste. „**Trennen**“ trennt sie. Beim Beenden von Winvela werden alle Verbindungen getrennt.

| Tastenkürzel | Funktion |
| --- | --- |
| ⌘N | Neuer Computer |
| ⌘⇧N | Neuer Ordner |
| ⌘O | .rdp-Dateien importieren |
| ⌘S | Sichern |
| ⌘1 | Zurück zu „**Verbindungen**“ |
| ⌘F | Im SSH-Terminal oder in den gespeicherten Verbindungen suchen. Bei RDP und VNC Ctrl+F senden |
| ⌘, | Einstellungen für Sprache, Zwischenablage, Updates und MCP öffnen |
| ⌘⇧B | Die Leiste bei RDP und VNC anheften oder ausblenden, bei SSH und SFTP ein- oder ausblenden |
| ⌘↑ | SFTP — Übergeordneter Ordner |
| ⌘↓ / ↩ | In der SFTP-Liste den ausgewählten Ordner öffnen oder den Download starten |
| ⌘R | SFTP-Liste aktualisieren |
| ⌃⌘F | Vollbildmodus ein- oder ausschalten |

Über **Win** und **Ctrl Alt Del** in der Leiste sendest du die entsprechenden Tastenkombinationen an Windows. Klicke in der Leiste auf das Tastatursymbol. Wähle „**Mac-Belegung**“, um Zeichen wie auf dem Mac einzugeben, oder „**PC-Belegung**“, damit Windows die Tastenanschläge mit seiner eigenen Belegung verarbeitet. Ein Häkchen zeigt die aktuelle Auswahl.

## Anzeige und Netzwerk anpassen

„**An Fenster anpassen**“ fordert die verfügbare Fenstergröße in Pixeln einschließlich Retina-Skalierung an. Während du die Fenstergröße änderst, skaliert Winvela das Bild. Anschließend fordert es die neue Auflösung an, sofern der Server Display Control unterstützt. Bei fester Auflösung oder fehlender Unterstützung bleibt das Seitenverhältnis erhalten. Dabei können Ränder entstehen.

„**Windows-Skalierung**“ ändert die Größe von Text und Bedienelementen unabhängig von der Auflösung. 150 % entsprechen 144 DPI. Sichere das Profil und verbinde dich erneut.

„**Automatisch (TCP + UDP)**“ fordert zusätzlich zu TCP auch UDP an. Die Symbolleiste zeigt die ausgehandelten Protokolle. Serverrichtlinien oder Netzwerkbedingungen können die Verbindung auf TCP beschränken. Wähle zum Vergleich „**Nur TCP**“, verbinde dich erneut und wiederhole dieselbe Aufgabe bei gleicher Auflösung. RTT misst die Netzlaufzeit hin und zurück. Zur gesamten Verzögerung zwischen Tastendruck und Bildanzeige tragen weitere Faktoren bei.

## Text, Bilder und Dateien kopieren

„**Gemeinsame Zwischenablage**“ ist standardmäßig aktiviert. Mit **⌘,** kannst du die Funktion ausschalten oder den Kanalstatus der aktiven Sitzung prüfen. Der entfernte PC kann Text zulassen und Dateien sperren.

- **Vom Mac zu Windows** — Kopiere den Inhalt auf dem Mac, wähle das Ziel in Windows und drücke **⌘V** oder **Ctrl+V**. Kopiere Dateien im Finder und füge sie in einen Ordner im Explorer ein.
- **Von Windows zum Mac** — Kopiere den Inhalt in der aktiven Sitzung und füge ihn auf dem Mac mit **⌘V** ein. Wähle für Dateien und Ordner im Explorer „Kopieren“ oder drücke **Ctrl+C**. Warte vor dem Einfügen im Finder auf „**Dateien bereit**“. Bis dahin kann noch der vorherige Inhalt in der Zwischenablage liegen. Startet die Übertragung über das Kontextmenü nicht, versuche es mit **Ctrl+C**.

Die Anzeige zeigt Geschwindigkeit und geschätzte Restzeit. Ein Sitzungswechsel, das Öffnen der Einstellungen, das Abschalten der gemeinsamen Zwischenablage oder erneutes Kopieren kann den Download abbrechen. Plane Platz für temporäre Dateien und die Kopie am Ziel ein. Ab 4 GiB pro Datei muss der Server große Dateien unterstützen. Relative Pfade dürfen höchstens 259 UTF-16-Codeeinheiten umfassen. Symbolische Links, Spezialdateien und doppelte Pfade werden nicht unterstützt.

## Ton und Mikrofon einschalten

Anfangs sind alle drei Audioschalter aus. Aktiviere im PC-Profil die Wiedergabe oder das Mikrofon und verbinde dich erneut. Für das Mikrofon ist auch die Freigabe in macOS erforderlich.

Aktiviere vor dem Verbindungsaufbau „**Ton und Mikrofon in der Sitzung steuern**“, um beides während der Sitzung umschalten zu können. Dabei werden beide Kanäle beim Anmelden ausgehandelt. Windows kann auch bei stummgeschaltetem Ton Audiodaten senden. Um diesen Datenverkehr zu vermeiden, lass die Sitzungssteuerung und Wiedergabe ausgeschaltet.

## Winvela MCP

Der lokale MCP-Server in Winvela ist anfangs ausgeschaltet. Auf dem entfernten PC ist keine Zusatzsoftware nötig. Lass Winvela auf demselben Mac wie Codex geöffnet.

**Einstellungen** (⌘,) → **KI-Agenten** → **MCP…**

Schalte zuerst MCP ein. Wähle dann nur die gespeicherten Profile aus, die du freigeben möchtest. Beginne mit einem Test-PC.

> Der Agent kann Befehle mit den Rechten des entfernten Benutzers ausführen. Bildschirmfotos, Terminalausgaben und Dateinamen können den KI-Anbieter erreichen. Schließe vertrauliche Dokumente. Gib Passwörter nur in Winvela ein.

### Codex einrichten

Verwende in Codex die Werkzeuge von `winvela`. Lass Codex Winvela direkt mit `--mcp` starten. Bei einem Start über ein Python- oder Shellskript kann Winvela Codex unter Umständen nicht verifizieren. Dann ist **Immer erlauben** deaktiviert.

Wähle eine der beiden Methoden. Klicke in Winvela auf **Codex** → **Kopieren**. Füge den Block in `~/.codex/config.toml` ein oder aktualisiere den vorhandenen Abschnitt, ohne ihn zu duplizieren. Das Beispiel setzt eine Installation unter „Programme“ voraus.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Mit der Codex CLI kannst du stattdessen den ersten Befehl im Terminal ausführen. Der zweite prüft beide Varianten. Passe bei Bedarf den Pfad an.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**Nach der Einrichtung und nach jedem Winvela-Update** öffnest du Winvela, beendest die App, in der Codex läuft, vollständig (⌘Q) und öffnest sie erneut. Wenn du die Codex CLI verwendest, beende sie im Terminal und starte sie neu. Prüfe mit `/mcp`, ob `winvela` aufgeführt ist.

Für andere MCP-Clients kopierst du die **JSON**-Konfiguration aus Winvela. [Codex MCP ↗](https://developers.openai.com/codex/mcp/)

### Erster Test und Freigaben

> Zeige meine freigegebenen Winvela-Profile und aktiven Sitzungen. Stelle keine Verbindung her und fordere keine Steuerung an.

Bestätige nur eigene Anfragen. Klicke innerhalb von 55 Sekunden in Winvela auf **Erlauben**. Der Clientname ist ungeprüft. Mehrere Chats können sich einen Prozess und den Listenzugriff teilen.

Eine Verbindung kann die Arbeit am PC unterbrechen. Prüfe die Serveridentität in Winvela. Die Steuerung gibst du separat für eine sichtbare Sitzung frei. Danach fragt Winvela nicht bei jeder Aktion nach.

**Immer erlauben** speichert die Entscheidung für den verifizierten Client auch nach einem Neustart. Die Liste gilt für die aktuelle Auswahl. Verbindung und Steuerung werden pro Profil getrennt gespeichert. Alle Chats dieses Clients können die Berechtigung nutzen. Ein manueller Stopp löscht die passende Steuerungserlaubnis. Mit **Berechtigungen zurücksetzen** in den MCP-Einstellungen löschst du alle Entscheidungen.

Öffne für den zweiten Test ein leeres Dokument in einer RDP-Testsitzung und lass das Fenster sichtbar. Nenne die Sitzung im Auftrag, wenn mehrere geöffnet sind.

> Fordere die Steuerung meiner RDP-Testsitzung an. Beschreibe das aktive Fenster und gib die Steuerung sofort zurück. Tippe und klicke nichts.

Warte, bis Dateiübertragungen über die RDP-Zwischenablage abgeschlossen sind. Während der Steuerung pausiert die Synchronisierung. Wähle für die Remoteunterstützung die geöffnete Sitzung aus und hole die separate Zustimmung der Person am Windows-PC ein.

Klicke in der macOS-Menüleiste auf **MCP** oder wähle **Winvela → MCP-Steuerung beenden**. Die Sitzung bleibt geöffnet. Bereits gesendete Befehle bleiben wirksam. Die Freigabe endet nach 5 Minuten Inaktivität oder spätestens nach 15 Minuten. Schalte MCP aus, um auch den Listenzugriff zu widerrufen.

### 14 MCP-Werkzeuge

Rufe zuerst eines der beiden Listenwerkzeuge auf. Nutze `profileId` zum Verbinden und `sessionId` für Sitzungsaktionen. Die letzten acht Werkzeuge benötigen die Freigabe zur Steuerung.

| Werkzeug | Protokoll | Funktion |
| --- | --- | --- |
| `winvela_list_connections` | RDP, VNC, SSH, SFTP | Freigegebene Profile und Protokolle anzeigen |
| `winvela_list_sessions` | Alle | Sitzungen mit Status auflisten |
| `winvela_session_stats` | Alle | Verfügbare Transport-, Latenz- und Bildschirmdaten abrufen |
| `winvela_request_connection` | RDP, VNC, SSH, SFTP | Verbindung über ein gespeichertes Profil anfragen |
| `winvela_request_control` | Alle | Vorübergehende Steuerung anfragen |
| `winvela_release_control` | Alle | Steuerung ohne Trennen zurückgeben |
| `winvela_screenshot` | RDP, VNC, Remoteunterstützung | Nur den entfernten Desktop aufnehmen, längste Seite bis 1600 Pixel |
| `winvela_mouse` | RDP, VNC, Remoteunterstützung | Mit `frameId` und Koordinaten des letzten Bildes den Zeiger bewegen, klicken, ziehen oder scrollen |
| `winvela_type_text` | RDP, VNC, Remoteunterstützung, SSH | Text auf dem Desktop oder im SSH-Terminal eingeben |
| `winvela_key` | RDP, VNC, Remoteunterstützung, SSH | Taste oder Tastenkombination senden, auch Enter |
| `winvela_terminal` | SSH | Sichtbare SSH-Zeilen lesen |
| `winvela_sftp_list` | SFTP | Bis zu 100 entfernte Einträge pro Seite auflisten |
| `winvela_sftp_open` | SFTP | Entfernten Ordner öffnen |
| `winvela_sftp_transfer` | SFTP | Upload oder Download anfragen. Lokale Dateien oder Zielordner wählst du am Mac |

### Probleme lösen

Wenn Werkzeuge fehlen oder `Transport closed` erscheint, prüfe den Pfad zu Winvela mit `codex mcp get winvela` und starte Codex neu. Fehlt ein PC, prüfe das gespeicherte Profil und die Auswahl. Blende das Sitzungsfenster ein und schließe lokale Dialoge. Wiederhole abgelaufene Anfragen.

Mit `codex mcp remove winvela` entfernst du den Eintrag aus Codex.

[Technische Referenz (EN)](../mcp.md)

## Winvela aktualisieren

Solange Winvela läuft, sucht es einmal täglich auf GitHub nach stabilen Versionen. Deaktiviere unter „**Einstellungen**“ (⌘,) die Option „**Automatische Updateprüfung**“, um die Hintergrundprüfung auszuschalten. Manuell geht es jederzeit über **Winvela** → **Nach Updates suchen…**

Automatische Hinweise erscheinen in „**Verbindungen**“, sobald keine Sitzungen mehr offen und alle Profiländerungen gespeichert oder verworfen sind. Die Versionshinweise kannst du, sofern vorhanden, direkt im Updatefenster in der Originalsprache lesen und durchscrollen.

„**Später**“ verschiebt das Update. Mit „**Beim Beenden installieren**“ lädst du die neue Version herunter und lässt sie prüfen. Warte auf die Bereitschaftsmeldung. Zum Abbrechen öffne den Updateeintrag im Menü Winvela und wähle „**Update abbrechen**“.

Beende deine Sitzungen und schließe Winvela regulär. Beim nächsten Start ist die neue Version aktiv. Prüfe bei Problemen, ob Winvela im Ordner „Programme“ liegt und du Schreibzugriff hast. Eigene Builds benötigen ein Update mit derselben Signaturidentität.

## Lokale Daten

Profile, Kontonamen, Einstellungen und Fingerabdrücke von RDP-Zertifikaten und SSH-Serverschlüsseln liegen in `~/Library/Application Support/Winvela/`. Für Fensterpositionen verwendet Winvela die Einstellungsdomäne `local.winvela.rdp`. Der integrierte Dienst Winvela Access speichert Passwörter im macOS-Schlüsselbund. Eine Schlüsselbundabfrage betrifft lokale Anmeldedaten. Die Zertifikatprüfung betrifft die Identität des entfernten PCs.
