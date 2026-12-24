# Winvela verwenden

[Alle Sprachen](../../README.md#user-guides)

## Mit einem PC verbinden

1. Drücke **⌘N**. Gib den Computernamen oder die IP-Adresse, den Port (meist 3389) und den Windows-Benutzernamen ein. Verwende bei Bedarf `DOMAIN\user`.
2. Gib dein Windows-Passwort ein. Soll Winvela es auf diesem Mac speichern, aktiviere „**Anmeldedaten im Schlüsselbund sichern**“. Sichere das Profil mit **⌘S**.
3. Wähle „**Verbinden**“. Eventuell fragt macOS nach dem Zugriff auf das lokale Netzwerk. Erscheint „**Zertifikat prüfen**“, gleiche den SHA-256-Fingerabdruck über einen vertrauenswürdigen Kanal mit dem PC-Besitzer oder der Administration ab. Brich ab, wenn du ihn nicht bestätigen kannst.
4. „**Einmal verbinden**“ lässt den gespeicherten Fingerabdruck unverändert. „**Merken und verbinden**“ speichert den geprüften Fingerabdruck für alle Profile mit demselben Host und Port. Prüfe bei einer Änderung den neuen Fingerabdruck vor dem Bestätigen. Zum Löschen klicke mit der rechten Maustaste auf den PC und wähle „**Zertifikat vergessen**“.

Mit „**Importieren**“ übernimmst du Verbindungen aus Windows App oder aus `.rdp`-Dateien. Du kannst Dateien auch auf das Formular ziehen. Prüfe vor dem Sichern Adressen und Konten. Winvela übernimmt keine Passwörter und überspringt Profile für RemoteApp und RD Gateway. Ist der Export aus Windows App nicht verfügbar, verwende `.rdp`-Dateien.

## Mehrere Desktops verwalten

Klicke auf die schwebende Taste, um die Symbolleiste einzublenden. Du kannst die Taste verschieben. Das Seitenleistensymbol öffnet die Liste der Sitzungen und Verbindungen. Wähle „**Verbergen**“ oder hefte die Leiste an, um über dem Desktop Platz dafür zu reservieren.

Mit „**In eigenem Fenster öffnen**“ merkt sich Winvela Größe und Position des Fensters für diesen PC. Du kannst laufende Sitzungen ohne Neuverbindung zwischen Fenstern verschieben. Schließt du ein separates Fenster, bleibt die Verbindung in der Sitzungsliste. „**Trennen**“ trennt sie. Beim Beenden von Winvela werden alle Verbindungen getrennt.

| Tastenkürzel | Funktion |
| --- | --- |
| ⌘1 | Zurück zu „**Verbindungen**“ |
| ⌘F | Ctrl+F an die aktive Windows-Sitzung senden oder in der Verbindungsliste nach PCs suchen |
| ⌘, | Sprache oder gemeinsame Zwischenablage für alle Fenster ändern |
| ⌘⇧B | Symbolleiste der Sitzung anheften oder lösen |
| ⌃⌘F | Vollbildmodus ein- oder ausschalten |

Über **Win** und **Ctrl Alt Del** in der Leiste sendest du die entsprechenden Tastenkombinationen an Windows. „**Text**“ verwendet die Mac-Tastaturbelegung. Wähle „**Tasten**“ für Programme, die physische Tastenanschläge und die Windows-Belegung erwarten.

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

## Winvela aktualisieren

Solange Winvela läuft, sucht es einmal täglich auf GitHub nach stabilen Versionen. Deaktiviere unter „**Einstellungen**“ (⌘,) die Option „**Automatische Updateprüfung**“, um die Hintergrundprüfung auszuschalten. Manuell geht es jederzeit über **Winvela** → **Nach Updates suchen…**

Automatische Hinweise erscheinen in „**Verbindungen**“, sobald keine Sitzungen mehr offen und alle Profiländerungen gespeichert oder verworfen sind. Die Versionshinweise kannst du, sofern vorhanden, direkt im Updatefenster in der Originalsprache lesen und durchscrollen.

„**Später**“ verschiebt das Update. Mit „**Beim Beenden installieren**“ lädst du die neue Version herunter und lässt sie prüfen. Warte auf die Bereitschaftsmeldung. Zum Abbrechen öffne den Updateeintrag im Menü Winvela und wähle „**Update abbrechen**“.

Beende deine Sitzungen und schließe Winvela regulär. Beim nächsten Start ist die neue Version aktiv. Prüfe bei Problemen, ob Winvela im Ordner „Programme“ liegt und du Schreibzugriff hast. Eigene Builds benötigen ein Update mit derselben Signaturidentität.

## Lokale Daten

Profile, Kontonamen, Einstellungen und Zertifikatfingerabdrücke liegen in `~/Library/Application Support/Winvela/`. Für Fensterpositionen verwendet Winvela die Einstellungsdomäne `local.winvela.rdp`. Der integrierte Dienst Winvela Access speichert Passwörter im macOS-Schlüsselbund. Eine Schlüsselbundabfrage betrifft lokale Anmeldedaten. Die Zertifikatprüfung betrifft die Identität des entfernten PCs.
