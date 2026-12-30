## Dateien ansehen und bearbeiten

**F3** – ansehen, **F4** – bearbeiten, **F6** – zwischen Viewer ↔ Editor wechseln, ohne die Datei zu schließen.

**Alt+F3** / **Alt+F4** – die Datei unter dem Cursor im externen Viewer / Editor öffnen. Die Befehle werden unter **Optionen → Externer Viewer/Editor...** festgelegt; ohne sie öffnet Alt+F3 die Datei mit ihrem Windows-Programm und Alt+F4 mit dem Windows-Befehl „Bearbeiten“ oder, falls es keinen gibt, mit Notepad. Nur Dateien auf der Festplatte.

| Taste | Aktion |
| --- | --- |
| F7, Ctrl+F (im Viewer auch `/`) | der Suchdialog (siehe unten) |
| Shift+F7 / Alt+F7, F3 / Shift+F3 | nächster / vorheriger Treffer (bei eingeschalteter **Rückwärtssuche** tauschen die beiden) |
| Ctrl+F7 | Suchen und Ersetzen (Editor): dieselben Optionen und Schaltflächen, dazu **Ersetzen** und **Alle** |
| Alt+F8 | Gehe zu Zeile |
| F8 | nächste Kodierung; Shift+F8 – eine Kodierung wählen |
| F4 (im Viewer), Ctrl+H | HEX-Modus (im HEX-Modus des Editors lassen sich Bytes bearbeiten) |
| Ctrl+M | Markdown: dargestellte Ansicht ↔ Quelltext |
| Tab / Shift+Tab | Markdown: nächster / vorheriger Link |
| Enter, Klick auf einen Link | Markdown: einen lokalen Link (`other.md`, `other.md#abschnitt`, `#abschnitt`) im selben Fenster öffnen; ein externer Link (`https://…`, `mailto:…`) wird nach einer Bestätigung in der Standardanwendung geöffnet |
| Rücktaste / Alt+← | Markdown: von einem gefolgten lokalen Link zurückkehren |
| F2 | speichern (Editor) / Zeilenumbruch (Viewer; wird pro Datei zusammen mit der Position gemerkt) |
| Ctrl+Shift+F | Viewer: dem Ende einer wachsenden Datei (Log) folgen; Ende mit derselben Taste, Hochscrollen, Up, PgUp, Home oder einem anderen Modus |
| Ctrl+S | speichern |
| Ctrl+Z / Ctrl+Shift+Z | rückgängig / wiederholen |
| Ctrl+Y, Ctrl+D | die Zeile löschen |
| Ctrl+K | bis zum Zeilenende löschen |
| Ctrl+N | eine leere Zeile darunter einfügen |
| Horizontale Bildlaufleiste | erscheint in F3 und F4 am unteren Rand, wenn der Zeilenumbruch ausgeschaltet ist und eine Zeile breiter als das Fenster ist. Auf die Pfeile oder die Leiste klicken oder den Schieber ziehen |
| Alt+Z | visuellen Zeilenumbruch im Editor ohne Dateiänderung umschalten. Die Einstellung wird pro Datei gespeichert. Auf, Ab, Home und End folgen den Bildschirmzeilen |
| Ctrl+Alt+S / Ctrl+Alt+Shift+S | ausgewählte Zeilen (ohne Auswahl die ganze Datei) auf- / absteigend sortieren |
| Ctrl+Alt+U | doppelte Zeilen entfernen |
| Ctrl+Alt+F | Text auf eine vorgegebene Breite umbrechen (Absätze trennen Leerzeilen) |
| Alt+→ / Alt+← | ausgewählte Zeilen (ohne Auswahl die aktuelle) nach rechts / links einrücken |
| Alt+Shift+Pfeiltasten (auch Home / End / PgUp / PgDn), Alt+Maus | rechteckigen Block auswählen – dieselben Spalten mehrerer Zeilen; Del, Backspace, Eingabe und Ctrl+X / Ctrl+C / Ctrl+V wirken auf jede Zeile des Blocks, ein kopierter Block wird als Block eingefügt |
| Enter (Editor) | die neue Zeile beginnt mit dem Einzug der Zeile, die sie fortsetzt (die Leerzeichen links vom Cursor); der Modus wird mit **Ctrl+Alt+I**, im Menü „Bearbeiten“ und in den Einstellungen (Oberfläche) ein- und ausgeschaltet |
| Ctrl+Shift+8 | Leerzeichen (·), Tabulatoren (→), geschützte Leerzeichen (°), Zeilenumbrüche (¶) und andere Steuerzeichen (□) im Textmodus ein- oder ausblenden |
| Ctrl+F2 | Lesezeichen der Cursorzeile setzen / entfernen (die Zeile ist im Rahmen links mit ■ markiert) |
| Ctrl+Shift+F2 / Ctrl+Alt+F2 | zum nächsten / vorherigen Lesezeichen springen (zyklisch) |
| Ctrl+Alt+B | Liste der Lesezeichen (Zeilennummer und Text): Enter springt zum gewählten |
| Ctrl+Home / Ctrl+End | zum Anfang / Ende der Datei |
| Ctrl+C / Ctrl+X / Ctrl+V | kopieren (ohne Auswahl – die Zeile) / ausschneiden / einfügen |
| Esc, F10 (im Viewer auch 5 auf dem Ziffernblock) | schließen |

Große Dateien werden gestreamt und nicht als Ganzes geladen. Ändert sich die Datei auf der Festplatte, wird das geöffnete Fenster aktualisiert. Bei einer schreibgeschützten Datei bietet das Programm an, sie zum Schreiben zu öffnen, indem das Attribut aufgehoben wird.

<!--bookmarks-->**Lesezeichen.** **Ctrl+F2** setzt und entfernt das Lesezeichen der Cursorzeile, **Ctrl+Shift+F2** / **Ctrl+Alt+F2** springen zum nächsten / vorherigen, **Ctrl+Alt+B** öffnet die Liste: Enter springt zur gewählten Zeile, Esc schließt.

<!--find-->**Suchdialog.** Das Feld merkt sich frühere Suchen (**Ctrl+↓** / **Alt+↓**); die Optionen sind **Groß-/Kleinschreibung**, **Ganze Wörter**, **Reguläre Ausdrücke** und **Rückwärts suchen**.

**Feld und Treffer**
- **Wort** setzt das Wort unter dem Cursor in das Feld, **Auswahl** setzt die Auswahl ein (die aktuelle Zeile, wenn nichts ausgewählt ist; die erste Zeile einer mehrzeiligen Auswahl). Bei eingeschalteten **Regulären Ausdrücken** wird der Text dieser beiden Schaltflächen maskiert.
- Ein gefundener Treffer wird ausgewählt, und **F3** / **Shift+F3** machen von dort aus weiter. Ein Treffer erstreckt sich nie über einen Zeilenumbruch.
- Bei **Regulären Ausdrücken** ist das Muster ein PCRE-Ausdruck, und in der Ersetzung ist `$0` der ganze Treffer, `$1` ... `$9` sind die Gruppen und `$$` ist ein Dollarzeichen; ohne die Option wird die Ersetzung unverändert übernommen. Ein Muster, das sich nicht kompilieren lässt, wird gemeldet, und es wird nichts gesucht.

<!--replace-->**Ersetzen**
- **Ersetzen** im Dialog „Ersetzen“ geht die Treffer einzeln durch: jeder wird ausgewählt angezeigt, mit dem Text, seiner Ersetzung und der Zeile, die ihn enthält, und mit **Ersetzen** (ersetzen und zum nächsten weitergehen), **Alle** (den Rest ohne Nachfrage ersetzen), **Überspringen** oder **Abbrechen** beantwortet.
- Wird das Textende erreicht und die Suche hat in der Mitte begonnen, bietet es an, am Anfang fortzusetzen (beim Rückwärtssuchen am Ende).
- **Alle** im Dialog „Ersetzen“ ersetzt alle Treffer des ganzen Textes auf einmal.
- Beide Wege zeigen am Ende von **Alle** an, wie viele Ersetzungen vorgenommen wurden, werden mit einem einzigen **Ctrl+Z** rückgängig gemacht und setzen den Cursor dorthin zurück, wo er vor dem Ersetzen stand.

**Lange Suchläufe.** Dauert das Suchen oder Ersetzen länger als einen Augenblick, öffnet sich ein Fortschrittsfenster mit Prozentangabe (beim Ersetzen auch mit der Zahl der Treffer); **Esc** oder die Schaltfläche **Abbrechen** bricht ab, und bis zum Ende lässt sich der Text nicht bearbeiten. Ein abgebrochenes **Alle** des Dialogs „Ersetzen“ ändert nichts; nach **Alle** in der Frage zu einem Treffer bleiben die bereits vorgenommenen Ersetzungen erhalten, und ein **Ctrl+Z** macht sie rückgängig.

**Was gemerkt wird.** Groß-/Kleinschreibung, ganze Wörter und reguläre Ausdrücke werden zwischen den Starts gemerkt; **Rückwärts suchen** nur, bis MTN2 geschlossen wird.

---

[Inhalt](index.md)
