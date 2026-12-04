## Panels und Navigation

| Taste | Aktion |
| --- | --- |
| ↑ ↓ PgUp PgDn Home End | den Cursor bewegen |
| ← / → | im Modus „Kurz“ – eine Spalte nach links / rechts; in den anderen Modi – zum ersten / letzten Element (wie Home / End) |
| Enter | Ordner / Archiv betreten, Datei öffnen (laut [Zuordnung](associations.md)); Konsolenprogramm in der eingebauten Konsole ausführen (siehe unten) |
| Backspace | eine Ebene nach oben, wie Enter auf `..` (bei leerer Befehlszeile; sonst löscht es dort ein Zeichen) |
| Ctrl+PgUp / Ctrl+PgDn | eine Ebene nach oben / den Ordner unter dem Cursor betreten, wie in FAR; bei einer Datei öffnet Ctrl+PgDn sie als Archiv (siehe [Archive](archives.md)) |
| Shift+Enter | eine Datei oder einen Befehl in einem separaten Betriebssystemfenster ausführen |
| Alt+Shift+Enter | die Befehlszeile im Hintergrund ausführen: die Konsole zeigt sie kurz, dann kommen die Panels zurück; bei leerer Zeile startet es das Konsolenprogramm unter dem Cursor auf dieselbe Weise |
| Ctrl+Alt+Enter | die Befehlszeile in einem neuen Terminal-Tab ausführen (die Shell der Hintergrundkonsole); bei leerer Zeile startet es das Konsolenprogramm unter dem Cursor im Terminal-Tab des Panel-Tabs |
| Alt+Shift+F3 | das Element unter dem Cursor im anderen Panel zeigen |
| Tab | das aktive Panel wechseln |
| Ctrl+\\ | zur Laufwerkswurzel (in einem Archiv – das Archiv verlassen) |
| Alt+← / Alt+→ | zurück / vor im Ordnerverlauf |
| Ctrl+U | die Panels tauschen |
| Ctrl+] | passives Panel := Ordner des aktiven |
| Ctrl+[ | aktives Panel := Ordner des passiven |
| Ctrl+Alt+P | Paarweise Ordner an / aus: Wechsel in einen Unterordner (Enter, Ctrl+PgDn) oder nach oben (`..`, Ctrl+PgUp) in einem Panel wird im anderen wiederholt, wenn dort ein Ordner gleichen Namens (oder ein übergeordneter) existiert; beide Panels müssen gewöhnliche lokale Ordner zeigen; die Einstellung gehört zum Tab und wird beim Neustart des Programms zurückgesetzt; solange der Modus an ist, zeigt die Statuszeile „Paarweise“ (ein Klick darauf schaltet den Modus aus) |
| Ctrl+Alt+G | Zeilen gruppieren: nach Typ, nach Datum, aus (jeder Druck schaltet weiter) |
| Ctrl+F1 / Ctrl+F2 | das linke / rechte Panel aus- / einblenden |
| Ctrl+Num5 | beiden Panels wieder die gleiche Breite geben; die Grenze zwischen den Panels lässt sich mit der Maus ziehen, jeder Tab behält seine eigenen Breiten |
| Ctrl+Alt+Left / Ctrl+Alt+Right | die Grenze zwischen den Panels um eine Spalte nach links oder rechts verschieben |
| Ctrl+P | das inaktive Panel aus- / einblenden |
| Ctrl+L | Infopanel (Laufwerk, Speicher) auf der anderen Seite |
| Ctrl+H | versteckte und Systemdateien zeigen / verbergen |
| Ctrl+R | das Panel aktualisieren |
| Ctrl+Q | Schnellansicht der Datei im anderen Panel: Bild, Text, Markdown oder Hex |
| Alt+F10 | Ordnerbaum des Laufwerks über dem aktiven Panel (siehe unten) |
| Alt+Buchstabe | Schnellsuche nach Name im Panel |

**Paarweise Ordner (Ctrl+Alt+P)** – Beispiel: links `D:\Work1`, rechts `D:\Work2`, beide enthalten `src\Core`. Bei eingeschaltetem Modus öffnet Enter auf `src` im linken Panel sofort `D:\Work1\src` und `D:\Work2\src`, Enter auf `Core` geht in beiden eine Ebene tiefer; `..` in einem Panel geht in beiden nach oben. Hat das andere Panel keinen Ordner dieses Namens (etwa `docs` in `v2`), bleibt es stehen. Praktisch, um zwei Kopien eines Baums Ordner für Ordner zu vergleichen.

**Gruppierung (Ctrl+Alt+G)** – die Zeilen werden zuerst nach Gruppen geordnet, die aktuelle Sortierung gilt innerhalb jeder Gruppe; die erste Zeile einer Gruppe zeigt rechts vom Namen ihre Überschrift, jede zweite Gruppe hat einen leicht getönten Hintergrund. Nach Typ: Ordner, Bilder, Audio, Video, Dokumente, Archive, Programme, Code und Daten, Sonstiges. Nach Datum: heute, gestern, letzte 7 Tage, letzte 30 Tage, letztes Jahr, älter, ohne Datum. Beispiel: im Download-Ordner zweimal Ctrl+Alt+G drücken und nach Größe sortieren – die Dateien jedes Tages stehen zusammen, die größten zuerst. Der Modus gilt je Panel und wird mit der Sitzung gespeichert.

**Ordnerbaum (Alt+F10)** öffnet sich über dem aktiven Panel. Er ist immer nur über einem Panel geöffnet.

**Öffnen.** Gezeigt wird die Laufwerkswurzel mit geöffnetem Pfad zum aktuellen Ordner und dem Cursor darauf.

**Tastatur**
- ↑ ↓ PgUp PgDn Home End – bewegen.
- → oder `+` – einen Zweig öffnen (`[+]─`) oder in ihn eintreten.
- ← oder `-` – einen Zweig schließen (`[-]─`) oder zum übergeordneten Ordner gehen.
- Ein Buchstabe – zum nächsten Ordner springen, der damit beginnt.
- Enter – den Ordner im aktiven Panel öffnen und den Baum schließen.
- Esc oder Alt+F10 – den Baum schließen; dasselbe Panel erscheint wieder.

**Das andere Panel.** Es wechselt in den Ordner unter dem Cursor, sobald der Cursor zur Ruhe kommt.

**Fokus**
- Tab oder ein Klick auf das andere Panel verschiebt den Fokus dorthin; der Baum bleibt, wie ein FAR-Baumpanel.
- Tab oder ein Klick auf den Rahmen des Baums bringt den Fokus zurück.

**Maus.** Der Baum funktioniert wie ein Index:
- ein Klick auf einen Ordner zeigt ihn sofort im anderen Panel und verschiebt den Fokus dorthin;
- ein Klick auf `[+]` / `[-]` öffnet oder schließt den Zweig, ohne den Fokus zu verschieben;
- das Mausrad blättert den Baum, ohne den Cursor zu bewegen.

**Folgen und Lesen im Hintergrund**
- Wechselt das andere Panel in einen anderen Ordner, öffnet der Baum den Pfad dorthin und setzt den Cursor darauf; für ein anderes Laufwerk baut er sich neu auf.
- Ordner werden im Hintergrund gelesen; wechselt das Panel unter dem Baum währenddessen in einen anderen Ordner, schließt sich der Baum.

**Schnellansicht (Ctrl+Q)** zeigt die Datei unter dem Cursor im anderen Panel: ein Bild, Text (die Kodierung wird erkannt), dargestelltes Markdown oder einen Hex-Dump einer Binärdatei.
- Große Dateien werden gestreamt.
- Das Mausrad über der Vorschau blättert sie.
- Dateien auf SFTP und große Dateien in Archiven werden nicht bei jeder Cursorbewegung gelesen – das Panel schlägt vor, sie mit F3 zu öffnen.
- Tab oder erneut Ctrl+Q schließt die Schnellansicht.

**Konsolenprogramme** (eine `.exe` des Konsolen-Subsystems, `.bat`, `.cmd`, `.ps1`) laufen mit Enter so, dass ihre Ausgabe auf dem Bildschirm bleibt und nicht in einem separaten Windows-Fenster erscheint:
- in der Hintergrundkonsole (Ctrl+O), wenn ihre Shell cmd, PowerShell oder pwsh ist und nichts darin läuft: wie ein in die Befehlszeile eingegebener Befehl;
- sonst (eine WSL-, Git-Bash- oder SSH-Konsole oder eine, die mit einem anderen Befehl beschäftigt ist) – in einem neuen Terminal-Tab mit cmd, bei einer `.ps1` mit PowerShell; der Tab bleibt nach dem Ende des Programms offen.

Mit **Programme der Panels in einem Terminal-Tab ausführen** (**Befehle → Hintergrundkonsole...**) läuft jedes Konsolenprogramm in einem Terminal-Tab, sodass die anderen Tabs währenddessen benutzbar bleiben.
- Das erste aus einem Panel-Tab gestartete Programm öffnet daneben einen Terminal-Tab.
- Die folgenden werden in der Shell dieses Tabs eingegeben (im Ordner der Datei), solange sie frei ist und in der Eingabezeile nichts steht, sonst öffnet sich ein neuer Tab.
- Die Shell des Tabs hat ein eigenes Umgebungsprofil (**F6** in der Shell-Liste) und einen eigenen Shell-Verlauf.

Fensterprogramme und Dokumente öffnen sich wie bisher mit ihrem Windows-Programm. **Shift+Enter** führt weiterhin jede Datei in einem separaten Fenster aus.

Ein Mausklick setzt den Cursor, ein Doppelklick wirkt wie Enter. Dateien lassen sich mit der Maus zwischen den Panels und zu anderen Programmen (und zurück) ziehen.

---

[Inhalt](index.md)
