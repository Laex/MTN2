## Suche und Filter

| Taste | Aktion |
| --- | --- |
| Alt+F7 | Dateien suchen (Maske, Inhalt, Unterordner, Groß-/Kleinschreibung, ganze Wörter, reguläre Ausdrücke) |
| Ctrl+I | Panel-Filter: ein Dialog mit einer Liste fertiger Filter und einer Zeile für die eigene Maske; Enter oder ein Doppelklick auf die Liste wendet den Filter an, Löschen entfernt ihn; Entf in der Liste löscht eine zuletzt benutzte Maske, Umschalt+Entf alle; in Plugin-Listen (Dienste, Prozesse) wird ein Wort ohne * und ? überall in der Zeile gefunden |
| Ctrl+B | flache Ansicht: alle Dateien des Teilbaums in einer Liste; erneut der Ordner der Datei unter dem Cursor, auf .. der vorherige Ort |
| Alt+Buchstabe | Schnellsuche nach Name |

### Dateien suchen (Alt+F7)

Mehrere Namensmasken durch Semikolon trennen, etwa `*.pas;*.dpr`. Für die reine Namenssuche bleibt das Inhaltsfeld leer. Unter **Filter** lassen sich Größe, Änderungsdatum und Attribute eingrenzen. Bei der Hintergrundsuche bleiben die Fenster bedienbar.

**Suchbereich**

- **Ab aktuellem Ordner** berücksichtigt **In Unterordnern suchen**. **Nur aktueller Ordner** und **Ordner in PATH** überspringen alle Unterordner.
- **Markierte Dateien und Ordner** – vor Alt+F7 im aktiven Fenster markieren. **Nur in Auswahl suchen** wählt denselben Bereich. Markierte Dateien werden direkt geprüft. In jedem markierten Ordner beginnt die Tiefe bei null.
- **Ab Laufwerkswurzel** beginnt im Stammverzeichnis des aktuellen Laufwerks. **Alle lokalen Laufwerke** umfasst Festplatten und RAM-Laufwerke. **Alle festen Laufwerke** umfasst zusätzlich verbundene Netzlaufwerke.
- **Laufwerke auswählen...** und **Angegebene Ordner...** öffnen **Erweitert**. Unter **Laufwerk/Ordner** Buchstaben wie `C;D` oder Pfade wie `C:\Docs;D:\Work` eingeben. Relative Pfade wie `src;tests` beziehen sich auf den aktuellen Ordner.
- **Beide Fenster** durchsucht die links und rechts geöffneten Laufwerksordner. Zum Eingrenzen einer Trefferliste im Ergebnisfenster Alt+F7 drücken und **In Suchergebnissen** wählen. Nur vorhandene Treffer werden geprüft.

**Grenzen unter „Erweitert“**

- **Ordner auslassen** prüft Ordnernamen. Masken wie `.git;build*;node_modules` schließen passende Ordner samt Inhalt aus, auch in Archiven.
- **Max. Tiefe** – leer für unbegrenzte Tiefe, `0` für Dateien direkt im jeweiligen Startordner, `1` auch für Dateien in dessen direkten Unterordnern. Dazu **In Unterordnern suchen** aktivieren.

**Kein Treffer im Inhalt** ist nach Eingabe von Text, einem regulären Ausdruck oder einer Bytefolge unter **Hex** verfügbar. Mit der Maske `*.log`, dem Text `ERROR` und dieser Option findet die Suche Protokolle ohne `ERROR`. Namensmasken und Filter gelten weiterhin. Unlesbare Dateien und Dateien über der Größenbeschränkung für die Inhaltsprüfung werden übersprungen.

Bei umgekehrter Suche, mehreren Startordnern, ausgeschlossenen Ordnern oder begrenzter Tiefe übernimmt die eingebaute Suche den Verzeichnisdurchlauf.

### Suche über Plugins

Das Everything-Plugin beantwortet Namenssuchen in lokalen Ordnern aus seinem Index, das ripgrep-Plugin (`rg` im PATH oder neben dem Plugin) durchsucht den Dateitext, und das Plugin Dokumentenansicht lässt eine Textsuche auch in `.docx`, `.xlsx`, `.pptx`, `.pdf`, `.svg` und SQLite-Dateien schauen. Suchen in Archiven, nach Hex-Bytes oder nach Attributen nutzen die eingebaute Suche. Eine Textsuche mit selektiver Maske läuft als Pipeline: die erste Stufe listet die Dateien nach Namen auf (Everything oder der eingebaute Durchlauf), die zweite sucht darin den Text (ripgrep oder die eingebaute Prüfung). Die Schaltfläche **Pipeline** im Suchdialog öffnet einen Dialog mit einer Liste je Stufe: **Auto** wählt das beste Plugin, **Eingebaut** nutzt den eingebauten Code, oder ein Plugin wird nach Namen gewählt; kann dieses Plugin die Stufe nicht bedienen, läuft der eingebaute Code.

### Schnellsuche

Alt+Buchstabe öffnet ein Suchfeld im aktiven Panel; weitere Buchstaben werden angehängt, und der Cursor springt zur ersten Datei, deren Name mit dem getippten Text beginnt. Rücktaste löscht das letzte Zeichen, Esc schließt das Feld, Enter öffnet die Datei unter dem Cursor. Pfeil auf und ab wechseln zu den Nachbardateien; jede andere Taste oder ein Ctrl-Kürzel schließt die Suche und wirkt wie gewohnt.

Optionen (Einstellungen – Oberfläche):

- **Schnellsuche nach dem Loslassen von Alt offen halten** – das Feld bleibt bis Esc oder Enter offen;
- **Leere Schnellsuche offen halten** – ein leeres Feld wird durch die Rücktaste nicht geschlossen;
- **Schnellsuche filtert auch das Panel** – neben dem Cursor bleiben nur die passenden Dateien im Panel; das Feld bleibt nach dem Loslassen von Alt offen, Esc oder Enter bringt alle Dateien zurück, und der Cursor bleibt auf derselben Datei;
- **Schnellsuchfilter in anderen Ordnern beibehalten** – Enter auf einem Ordner oder ein Klick trägt den Filter in den neuen Ordner, danach entfernt ihn nur Esc;
- **Unscharfer Schnellsuchfilter** – auch Namen, die die getippten Buchstaben in dieser Reihenfolge, aber nicht unbedingt nebeneinander enthalten, passen (`mnr` findet `main_readme.txt`); der Cursor geht zu einer Datei mit passendem Anfang, sonst zur ersten der Liste.

Suchergebnisse öffnen sich als Panel – die üblichen Operationen funktionieren damit.

Esc während einer laufenden Suche fragt „Suche beenden?“: **Stopp** beendet die Suche, **Fortsetzen** (Esc) lässt sie weiterlaufen.

Ist der vollständige Pfad bereits in der Liste, fragt **F5** je nach Modus nach, überspringt den Eintrag oder ersetzt ihn. Die Datei auf dem Datenträger bleibt unverändert. Gleichnamige Dateien aus verschiedenen Ordnern erhalten eigene Einträge.

Im temporären Panel entfernt **F7** nach Bestätigung Einträge aus der Liste. **F8** löscht die Dateien und Ordner auf dem Datenträger. [Laufwerke und besondere Orte](drives.md)

---

[Inhalt](index.md)
