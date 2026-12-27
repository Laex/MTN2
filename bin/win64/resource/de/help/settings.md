## Einstellungen

Das Menü **Optionen** (F9):
<!--theme-->- **Farbschema...** – das Aussehen wählen; wirkt sofort.

**Anpassen...** öffnet den Editor des gewählten Farbschemas: Bereiche (Farben von Fenstern, Dialogen, Schaltflächen, Cursor, Panels und mehr, Markdown, Textstile, Zeichen, Rahmen) mit ihren Werten.
- **Enter** auf einer Zeile bearbeitet den Wert: eine Farbe wird als `#RRGGBB` eingegeben oder mit **F9** / der Schaltfläche **[...]** gewählt.
- **Erben** gibt den Wert des Basis-Farbschemas zurück; Zeilen mit einem Sternchen werden vom Farbschema selbst gesetzt.
- Eine Farbe ist ein Wert `#RRGGBB`, ein Verweis auf eine andere Rolle des Farbschemas (`@cursor.bg`) oder ein Name aus der Palette.
- Der Bereich **Basen** führt die Farbschemata auf, auf denen dieses aufbaut (mehrere durch `;` getrennt, spätere überschreiben frühere).
- Änderungen wirken sofort.

**Speichern**
- **Speichern** schreibt das Farbschema in eine Datei. Eingebaute Farbschemata sind schreibgeschützt: eine Kopie eines eingebauten Farbschemas wird unter neuem Namen gespeichert (eine Datei im Ordner `themes` des Einstellungsordners), ein eigenes Farbschema wird mit **Speichern** an Ort und Stelle aktualisiert.
- **Speichern unter...** schreibt das Farbschema unter anderem Namen.
- **Neu...** erstellt ein Farbschema von Grund auf („leer“) oder aus einem beliebigen anderen.
- **Löschen** entfernt ein eigenes Farbschema.

Wird das Farbschema der gespeicherten Sitzung nicht gefunden, meldet das Programm das und verwendet das klassische Far-Farbschema.
<!--display-->- **Schrift / Anzeige...** – Schrift, Größe, Zoom, Cursorform und -blinken, Dateisymbole im Panel, **Zeilenabstand** (siehe unten), **Schatten** und das Aussehen **markierter Dateien**; alles wirkt ohne Neustart.

**Schatten und markierte Dateien**
- **Schatten** von Fenstern und Schaltflächen: Klassisch, Weich oder Keine; die Abdunkelung hinter einem Dialog wird dabei aufgehellt oder entfällt.
- **Markierte Dateien:** „Textfarbe“ – nur die Buchstaben ändern die Farbe, wie in Far; „Zeilenhintergrund“ – zusätzlich ein Hintergrundband über die ganze Zeile.
<!--interface-->- **Oberfläche...** – die Oberflächensprache, Hinweise, die Sichtbarkeit der Fensterzeilen, Ziehen, das Menü bei Alt, den automatischen Einzug und einige weitere Kontrollfelder; alles wirkt ohne Neustart.

**Was festgelegt wird**
- **Verhalten → Menükürzel** hebt Buchstaben immer, nur bei aktivem Menü (Standard) oder nie hervor. Nach F9 öffnen die Buchstaben auch ohne Hervorhebung ein Menü oder wählen einen Befehl. Alt+Buchstabe startet die Schnellsuche im Panel.
- **Beschreibungen** enthält zwei Listen für lokale Ordner. Kommas trennen die Einträge. Der erste Treffer zählt. Leere Felder stellen die Standardwerte wieder her.
  - **Ctrl+Alt+Z** und die Statuszeile verwenden `descript.ion, files.bbs`. Nur Dateinamen im Format Descript.ion angeben. Fehlen alle Dateien, wird beim Speichern die erste angelegt.
  - **Ctrl+L** zeigt die erste passende Datei im gegenüberliegenden Ordner aus `file_id.diz, read.me, readme.txt, readme.md, read*.*`. Masken erlauben `*` und `?`. Das Mausrad scrollt. Nach Tab zum Infopanel scrollen auch die Pfeiltasten und Bild auf/ab. F3 öffnet die Datei zum Lesen, F4 zum Bearbeiten.
- Die **Oberflächensprache** (English / Русский / Deutsch / 简体中文) und Popup-Hinweise.
- Die **Titelleiste, Menüleiste, F-Tastenleiste und Statuszeile.** Eine ausgeblendete Zeile geht an die Panels.
- Ein Klick auf die freie Fläche hinter dem letzten Eintrag setzt den Cursor standardmäßig auf diesen Eintrag. Ist diese Option auf der Registerkarte **Panels** ausgeschaltet, aktiviert der Klick das Panel und der Cursor bleibt an seiner Position.
- **Dateien mit der Maus ziehen** (abschaltbar), das **Menü bei einzelnem Alt** (abschaltbar), den Cursor im inaktiven Panel und den **automatischen Einzug im Editor bei Enter** (abschaltbar).

**Ausgeblendete Fensterzeilen**
- Bei ausgeblendeter Menüleiste zeigt F9 sie über der obersten Zeile, solange das Menü offen ist.
- Bei ausgeblendeter Titelleiste wandern die Schaltflächen **[_] [□] [x]** ans rechte Ende der Menüleiste, oder der Tableiste, wenn auch sie ausgeblendet ist.
- Der Fenstertitel steht im freien Bereich der Tableiste; das Fenster wird an den freien Stellen von Menü- und Tableiste gezogen und an seinen Rändern in der Größe geändert.
- Ein Rechtsklick auf eine freie Stelle der Tableiste öffnet das Hauptmenü, wie F9.

**Kontrollfelder für Auswahl und Größen**
- **„Alles auswählen auch Ordner“** sorgt dafür, dass Shift+Grau + / Shift+Grau − und das Auswählen nach Endung auch Ordner erfassen (standardmäßig nur Dateien, wie in Far).
- **„Genaue Größe in Bytes anzeigen“** zeigt die Größen in der Panelfußzeile (Summe des Ordners oder der Auswahl, Größe des Elements unter dem Cursor) und in der Statuszeile als genaue Byteanzahl mit der Zifferngruppierung des Systems (`1.234.567`) statt `1.2 M`; passt die Zahl nicht, bleibt die Kurzform. Die Spalte „Größe“ der Dateiliste ändert sich nicht.

**Dateien öffnen.** Das Kontrollkästchen **„Registrierte Dateitypen in der Shell öffnen“** (standardmäßig aus) lässt Enter eine Datei mit dem dafür registrierten Programm öffnen. F3 und F4 bleiben Ansicht und Bearbeitung. Ordner und Archive öffnen sich weiter als Ordner, und eine eigene Zuordnung der Endung gilt vor diesem Kontrollkästchen.

**Vim-Tasten im Panel.** Das Kontrollkästchen **„Vim-Tasten im Panel“** (standardmäßig aus) macht bei leerer Befehlszeile im Panel nutzbar:
- **j / k** – Cursor abwärts / aufwärts;
- **h** – übergeordneter Ordner; **l** – öffnen;
- **g / G** – erste / letzte Zeile;
- **/** – Schnellsuche; **:** – zur Befehlszeile.
<!--columns-->- **Spalten...** legt die Spaltenbreite der Kurzansicht und die Felder der breiten Ansicht fest.

Unter **Kurzansicht** stehen drei Einstellungen zur Wahl.

- **Manuell** verwendet die eingegebene Breite (10–50 Zeichen, standardmäßig 28).
- **Automatisch** richtet die Breite nach dem längsten Namen aus, mindestens 10 Zeichen. Das Eingabefeld ist deaktiviert. Beim Zurückwechseln erscheint wieder der gespeicherte Wert.
- **Auto mit Minimum** richtet die Breite nach dem längsten Namen aus. Das Feld **Minimum** legt die Untergrenze fest (10–50 Zeichen).

In beiden automatischen Modi berücksichtigt jedes Panel die Datei- und Ordnernamen der gesamten gefilterten Liste, auch außerhalb des sichtbaren Bereichs. Die Breite kann 50 Zeichen überschreiten und bleibt beim Scrollen gleich. Passt nur eine Spalte ins Panel, nutzt sie die gesamte Listenbreite.

Im Modus „Automatisch“ belegt ein Name mit 42 Zeichen samt Symbol und Abstand 45 Zellen. Zwei solche Spalten passen in 91 Zellen, da nur eine Trennlinie dazwischen liegt (45 + 1 + 45).

**Breite Ansicht** zeigt die ausgewählten Spalten einschließlich der verfügbaren Plugin-Spalten. Mit einem Namen und **OK** lässt sich die Auswahl als Spaltensatz im Menü der Spaltenmodi speichern.

<!--console-->- **Konsole...** – die Scrollback-Größe von Konsole und Terminals, Bestätigung beim mehrzeiligen Einfügen, Entfernen von Leerzeichen am Zeilenende beim Kopieren und Einfügen, Rückkehr zu den Panels, wenn ein Befehl aus der Befehlszeile endet (mehr in der Hilfe zur Befehlszeile).
<!--save-settings-->- **Einstellungen speichern** – schreibt die Einstellungen, die Panels und die Tabs sofort in die Einstellungsdatei und nicht erst beim Beenden des Programms; ein Hinweis bestätigt es oder nennt das Problem. In Dialogen geänderte Optionen gelten sofort; dieser Punkt stellt sicher, dass sie auf dem Datenträger liegen, zum Beispiel bevor der Einstellungsordner kopiert wird.
<!--settings-file-->- **Einstellungen exportieren... / Einstellungen importieren...** – die Einstellungen als eine Zip-Datei.

**Was enthalten ist.** Sitzung und Anzeigeoptionen, Tasten, Benutzermenü, Zuordnungen, Hotlist, Liste der SSH-Verbindungen, Arbeitsbereiche, eigene Farbschemata; Verläufe sind nicht enthalten.

**So funktioniert es**
- Das Dateinamenfeld ist ein Eingabefeld mit einer ↓-Auswahlliste der zuvor verwendeten Dateien; standardmäßig ist es `mtn2-settings.zip` im Ordner des aktiven Panels.
- Vor einem Import werden die ersetzten Dateien als `settings-backup.zip` im Einstellungsordner gesichert.
- Die neuen Einstellungen wirken nach einem Neustart von MTN2.
<!--location-->- **Speicherort der Einstellungen...** – legt fest, wo die Einstellungen liegen: im Benutzerordner (Standardmodus) oder neben dem Programm (portabler Modus, Datei `portable.dat`).

**Was der Dialog zeigt.** Beide Orte, wie viele Dateien verschoben werden und was im Weg steht: kein Schreibzugriff auf den Programmordner, ein Programmordner für alle Benutzer, Dateien am Ziel, die ersetzt werden (sie bleiben als `*.before-switch` erhalten).

**Verschieben**
- Sitzung, Verläufe, Tasten, Plugin-Einstellungen und eigene Farbschemata werden gemeinsam verschoben, die alten Kopien gelöscht.
- Die Änderung gilt sofort ohne Neustart. Bei einem Fehler bleibt der alte Ort in Kraft.
- Sprachen und mitgelieferte Themes in `resource\` bleiben immer beim Programm.
<!--color-coding-->- **Farbgruppen...** – Zeilenfarben nach Namensmasken und optional nach Größe, Alter und Attributen (Feld **Bedingung**: Terme wie `size>10M`, `age<7d`, `+H`, `-R`; Buchstaben H versteckt, R schreibgeschützt, S System, A Archiv, C komprimiert, E verschlüsselt, L Link; `age<7d` = vor weniger als 7 Tagen geändert); sie werden im Farbschema gespeichert, eine Änderung bei einem eingebauten Farbschema wird also als neues Farbschema gespeichert (das Programm fragt nach seinem Namen). **F9** auf einem Farbfeld oder ein Klick auf die Schaltfläche **[...]** an seinem rechten Ende (sie zeigt die Farbe des Feldes) öffnet die Farbauswahl (siehe unten).
  Beispiele für Bedingungen (eine Gruppe gilt nur, wenn Maske und Bedingung zutreffen):
  - `size>100M` – Dateien über 100 MB, etwa mit der Maske `*.log` für große Protokolle.
  - `size>0 size<4K` – kleine, nicht leere Dateien.
  - `age<1d` – am letzten Tag geändert; `age<90m` – in den letzten 90 Minuten.
  - `age>30d` – seit einem Monat unberührt (veraltete Dateien abdunkeln); `age>2w` – älter als zwei Wochen.
  - `+H` – nur versteckte Dateien; `+HS` – versteckt und System; `-R` – alles außer schreibgeschützten Dateien.
  - `size>1G age>90d -R` – groß, alt und beschreibbar: alle drei Bedingungen müssen zutreffen (Kandidaten zum Aufräumen).
  - Ein Ordner hat keine Größe, daher trifft eine Gruppe mit Größenterm nie auf Ordner zu; Bedingungen nur mit Attributen oder Alter gelten auch für Ordner. Die Gruppen werden von oben nach unten geprüft, die erste passende gewinnt: die engere Gruppe (`*.log` + `size>100M`) gehört über die allgemeine (`*.log`).
- **Tastenbelegung...** – Tasten ansehen und ändern.
<!--plugins-->- **Plugins → Plugins verwalten...** – installierte Plugins. Standardmäßig sind alle Plugins eingeschaltet.

**Bedienung**
- **Leertaste** auf einer Zeile schaltet das Plugin aus oder ein (`[x]` ist ein, `[ ]` ist aus); die Wahl gilt mit **OK** und bleibt zwischen den Starts erhalten, **Abbrechen** verwirft sie.
- **Berechtigungen...** öffnet einen Dialog: dem Plugin erlauben, eingebaute Handler zu ersetzen (`[replaces .zip: on]`) und was sein Manifest anfordert, zum Beispiel Dateien über das Programm zu lesen (`[needs vfs.read: on]`) oder, bei einem WebAssembly-Plugin, die Dienste anderer Plugins aufzurufen (`services.call`).
- **Ctrl+Up** und **Ctrl+Down** ändern die Reihenfolge der Plugins: bei gleicher Priorität wird das weiter oben stehende zuerst gefragt, und die neue Reihenfolge gilt sofort.
- **Info** zeigt, wofür das Plugin da ist und was es hinzugefügt hat (Befehle, Tasten, Dateitypen, Schemata), und öffnet seine Hilfeseite, wenn es eine hat.
- Die Schaltfläche **Entf** (oder die Taste Entf in der Liste) löscht den Ordner des gewählten Plugins nach einer Bestätigung. Sind seine Dateien in Gebrauch (das Plugin ist geladen), schalten Sie es aus, starten Sie das Programm neu und versuchen Sie es noch einmal.
<!--external-tools-->- **Externer Viewer/Editor...** – die Befehle Alt+F3 / Alt+F4; `%1` ist der Dateipfad (ohne `%1` wird der Pfad am Ende angehängt), z. B. `"C:\Program Files\Notepad++\notepad++.exe" %1`.
- **Umgebungsprofile...** – Variablen, die über die Umgebung neuer Shells gelegt werden; siehe [Umgebungsprofile](environment.md).
<!--markdown-colors-->- **Markdown-Farben...** – Farben der Markdown-Ansicht (F3 auf einer `.md`-Datei): Vordergrund und Hintergrund (`#RRGGBB`) und ein **Textstil** für jedes Element.

**Elemente und Stile**
- Elemente: Überschriften, Fett, Kursiv, Durchgestrichen, Code, Zitat, Listenmarkierungen, Linien, Links, Tabellen.
- Der Stil kommt aus einer Liste: Farbschema, Normal, Fett, Kursiv, Fett kursiv, Unterstrichen, Durchgestrichen und Kombinationen.
- Ein leeres Feld oder **Farbschema** in der Stilliste behält das Eigene des Farbschemas; **Normal** schaltet den Stil aus, den das Element hat (zum Beispiel die Unterstreichung von Links).
- **F9** auf einem Feld oder ein Klick auf seine Schaltfläche **[...]** öffnet die Farbauswahl.
- Die Zeile **Text / Dokument** legt die Textfarbe und den Hintergrund der ganzen Markdown-Ansicht fest (nur für Markdown, andere Dateien behalten die Farben des Farbschemas); Elemente ohne eigenen Hintergrund folgen ihr.
- Das Beispiel neben einer Zeile wird mit ihren Farben und ihrem Stil gezeichnet.

**Obsidian-Import...** liest die Farben aus einem Obsidian-Design (`theme.css`, zum Beispiel `<Tresor>\.obsidian\themes\<Design>\theme.css`).
- Die Palette **Dunkel** oder **Hell** wird im Importdialog gewählt.
- Die importierten Farben und Textstile (Gewicht, Kursivschrift und Unterstreichung, die das Design für Überschriften, Fett, Links, Zitate und Tabellenköpfe festlegt) ersetzen die Felder und Listen (nichts wird gespeichert, bevor OK gedrückt wird).

**Zurücksetzen** leert alle Felder und setzt jeden Stil auf **Farbschema**, sodass die eigenen Farben und Stile des Farbschemas gelten.

**Wo gespeichert wird.** Im aktiven Farbschema: bei einem eingebauten Farbschema fragt das Programm nach dem Namen eines neuen, ein eigenes wird an Ort und Stelle aktualisiert; die Felder enthalten nur, was das Farbschema selbst festlegt (der Rest wird geerbt).
- **Zoom**: Ctrl+Mausrad, **Ctrl+0** – zurücksetzen.

<!--color-picker-->### Farbauswahl

Die Auswahl hat:
- ein Raster aus Farbfeldern (Farbtöne nach rechts, hell nach dunkel nach unten; die unterste Zeile ist grau);
- Schieberegler **H, S, L** (Farbton, Sättigung, Helligkeit) und **R, G, B**;
- ein **Hex**-Feld neben zwei Farbfeldern: die Farbe **vorher**, als die Auswahl geöffnet wurde, und die Farbe **jetzt**.

**Tasten**
- **Up / Down** wechseln zwischen Raster, Schiebereglern und Hex-Feld.
- **Left / Right** bewegen sich im Raster oder ändern einen Regler um 1 (**Shift** – um 10, **PgUp / PgDn** – um 10, **Home / End** – an die Enden).

**Maus.** Ein Mausklick wählt ein Farbfeld oder stellt einen Regler ein; ein Klick auf das Feld **vorher** kehrt zur ursprünglichen Farbe zurück.

Das Raster verwendet die aktuelle Sättigung, der Regler **S** macht es also blasser oder kräftiger. **Übernehmen** übernimmt die Farbe, **Farbschema-Farbe** leert das Feld, sodass wieder die Farbe des Farbschemas gilt.

### Schrift und Zeilenabstand

Das Kontrollfeld **Zeilenabstand (wie im Terminal)** unter **Optionen → Schrift / Anzeige...** macht die Zeilen um 15 % der Schriftgröße höher; der Text bleibt in der Zeile zentriert, Rahmen und Hervorhebungen dehnen sich über die ganze Höhe. Standardmäßig ist es aus: die Zeilen sind so hoch wie die Zeile der Schrift, und es passen mehr davon auf den Bildschirm. Für Cascadia Mono 11 pt sind das 17 Pixel ohne Abstand und 19 mit ihm – genauso wie im Windows Terminal.

Die Schriftgröße wird in typografischen Punkten angegeben, wie im Windows Terminal und in der Windows-Konsole: 6 bis 24 pt, in Halbpunktschritten von 8 bis 12 pt. Bei 100 % Windows-Skalierung ist 1 pt = 4/3 Pixel: 10,5 pt sind 14 Pixel (der frühere Standard), 11 pt sind 14,7 Pixel.

Zwei weitere Optionen im selben Dialog machen den Text schärfer:
- **Schriftgröße an Geräte-Pixel anpassen** rundet die Buchstabengröße auf ganze physische Bildschirmpixel. Bei 125 % oder 150 % Windows-Skalierung und gebrochenen Größen (11 pt) haben die Striche dann gleiches Gewicht. Die Zellengröße kann sich leicht ändern. Standardmäßig aus.
- **Textkontrast** (Aus, Niedrig, Mittel, Hoch) füllt den schwachen Antialiasing-Saum aus: dünner heller Text auf dunklem Hintergrund liest sich fester. Standardmäßig aus.
- **Zellenbreite** und **Zellenhöhe** fügen jeder Zelle 0 bis 4 physische Pixel hinzu. Sie helfen bei einer Schrift, deren Buchstaben sich berühren oder deren Zeilen zu eng sitzen. Die Buchstaben bleiben in der Zelle zentriert, Rahmen füllen sie vollständig aus. Standardmäßig 0.
- **Ersatzschrift** nennt eine zweite Schriftfamilie für Zeichen, die der Hauptschrift fehlen, etwa CJK-Zeichen und Symbole. Gib den Familiennamen ein; ein leeres Feld oder eine nicht installierte Familie überlässt die Wahl Windows. Die Zellengröße ändert die Ersatzschrift nicht: sie kommt von der Hauptschrift.

#### Warum der Text anders aussieht als in Far

Far zeichnet seinen Text nicht selbst: das tut das Konsolenfenster, in dem es läuft – das Windows Terminal oder die klassische Windows-Konsole – mit eigener Schrift und eigenen Regeln. Bei gleicher Schrift, Größe und gleichen Farben zeichnen MTN2 und Far dieselben Buchstaben: Strichstärke und Antialiasing stimmen überein. Die Unterschiede kommen von Einstellungen:
- **Schrift und Größe.** Das Windows Terminal verwendet standardmäßig Cascadia Mono 11 pt. MTN2 nimmt Schrift und Größe aus Schrift / Anzeige (Cascadia Mono, falls installiert, sonst Consolas; 10,5 pt). Schmale, leichte Schriften wie Ubuntu Mono wirken dünner und blasser, besonders auf Blau.
- **Zeilenhöhe.** Das Windows Terminal fügt etwa 15 % der Schriftgröße zur Zeile der Schrift hinzu. In MTN2 ist das das Kontrollfeld Zeilenabstand; ohne es sind die Zeilen enger. Die klassische Windows-Konsole nimmt die Zeilenhöhe aus den Windows-Metriken der Schrift, die weitere 1–3 Pixel höher sein können (Cascadia Mono 11 pt – 20 Pixel).
- **Farben.** Die Farben von MTN2 stammen aus seinem Farbschema; die von Far aus seiner eigenen Hervorhebung und dem Farbschema des Terminals. Im Standard-Farbschema sind einfache Dateien hellgrau; in Far sind sie meist cyan, mit doppeltem Kontrast auf Blau, der Text wirkt also kräftiger.
- **Antialiasing.** MTN2 verwendet Graustufen-Antialiasing. Das Windows Terminal ebenfalls, wenn der `antialiasingMode` des Profils `grayscale` ist (der Standard); bei `cleartype` bekommen Buchstaben farbige Säume. Die klassische Windows-Konsole verwendet ClearType, wenn es in Windows eingeschaltet ist.
- **Windows-Skalierung.** Beide zeichnen Text in physischen Bildschirmpixeln, er ist bei 125 % und 150 % also gleich scharf.

#### Wann sie übereinstimmen

MTN2 stimmt mit Far im Windows Terminal in Zellengröße, Strichstärke und Zeilenhöhe überein, wenn:
- die Schrift dieselbe ist (der Standard des Windows Terminals ist Cascadia Mono);
- die Größe dieselbe ist (der Standard des Windows Terminals ist 11 pt);
- Zeilenabstand (wie im Terminal) eingeschaltet ist;
- das Profil des Windows Terminals `grayscale`-Antialiasing verwendet;
- das Farbschema von MTN2 und Far ähnliche Farben verwenden.

Mit der klassischen Windows-Konsole (Far ohne Windows Terminal) stimmen sie nicht genau überein: ihre Zeilenhöhe und ihr ClearType sind ihre eigenen.

### Hinweise

Befehle, die auf dem Bildschirm nichts ändern, bestätigen sich selbst mit einem kurzen Hinweis unten rechts; er verschwindet nach ein paar Sekunden und nimmt keine Tasten entgegen. Hinweise erscheinen bei:
- **Alt+Shift+Ins** / **Ctrl+Shift+Ins** – der kopierte Pfad / Name (oder „Nichts zu kopieren“);
- **Ctrl+C** / **Ctrl+X** (**Ctrl+Ins** / **Ctrl+Del**) im Panel – die in die Zwischenablage gelegten Dateien;
- dem Kopieren von Text im Viewer / Editor (ohne Auswahl – die aktuelle Zeile), in der Befehlszeile und in einem Terminal;
- **Ctrl+R** – das aktualisierte Panel;
- **Ctrl+Shift+O** – der Ordner, in den die Konsole gewechselt ist;
- **Ctrl+Alt+R** – das aus dem Papierkorb wiederhergestellte Element;
- **Ctrl+Alt+D** – der zur Hotlist hinzugefügte Ordner;
- einer Auswahl nach Maske (**Grau +/−**, **Ctrl+Grau +/−**, **Alt+Grau +/−**), die nichts geändert hat – in Rot angezeigt.

Hinweise werden unter **Optionen → Oberfläche...** ausgeschaltet („Popup-Hinweise anzeigen“). Eine Ausnahme ist der Hinweis zur Update-Suche: er hat ein eigenes Kontrollfeld (siehe [Updates](updates.md)).

### Updates

Die Suche nach neuen Versionen und ihre Installation, ihre Einstellungen und was über das Netzwerk geht, stehen auf der Seite [Updates](updates.md).

---

[Inhalt](index.md)
