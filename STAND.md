# Hear Me Coach: aktueller Stand (28.11.2026, Version 1.22.0)

## Links zum Verteilen

| Wofür | Link |
|---|---|
| **Info-Seite** zum Weitergeben (GIF, QR-Code, Beitreten, Anmelden) | https://j3sk0.github.io/hear-me-coach/info.html |
| **App** direkt | https://j3sk0.github.io/hear-me-coach/ |
| In eine **bestimmte Mannschaft** einladen | In der App: Reiter „Team“ → Einladen (QR-Code oder Link mit Code) |
| **Administrator** (nur du) | App → ganz unten „Administrator-Zugang“ |
| Datenschutz / Impressum | `…/datenschutz.html`, `…/impressum.html` |
| Animiertes GIF zum Posten | `docs/hear-me-coach.gif` |
| **Pitch-Videos** (Hochformat 1080×1920, mit Ton) | Kurz 18 s: `…/media/HearMeCoach_Pitch_Kurz.mp4` · Story mit Text 29 s: `…/media/HearMeCoach_Pitch_Text.mp4` · Story mit Sprecher 33 s: `…/media/HearMeCoach_Pitch_Sprecher.mp4` |
| **Alles gesammelt** | App → Administrator-Zugang → „Teilen & Werbung“ (Videos teilen/herunterladen, GIF, QR-Code, Einladungstext, Links) |

**Faustregel:** Freunde und Kollegen bekommen die **Info-Seite**. Wer in eine schon bestehende Mannschaft soll, bekommt den **Einladungs-QR des Coaches**.

## Was die App kann

**Aufbau (Einfach-Ansicht):** Spieler sehen die Reiter **Pool**, **Training** und **Team**, Coaches zusätzlich **Coach**. Im Pool schaltet man zwischen „Offen zum Upvoten“ und „Meine“. Oben im Reiter Team führen Knöpfe zu **Statistik** und **Entdecken**. Darunter stehen Einladen, Zugangscode und „App weiterempfehlen“, alles andere (Mitglieder verwalten, Einstellungen, Aussehen, Benachrichtigungen, Backup, Hilfe) liegt unter **„Mehr“**. Pro Start erscheint höchstens ein Hinweis.


- **Mannschaft:** Spieler teilen Video-Links (TikTok, Instagram, YouTube, …), das Team upvotet, ab der Schwelle landet das Video beim Coach. Der Coach nimmt es ins Training auf, plant Trainings (auch per Zufall), die Spieler bewerten.
- **Allein trainieren:** eigene Sammlung mit Bewertung und Statistik.
- **Vorschaubilder:** Jedes geteilte Video bekommt automatisch Titel und Vorschaubild. Der Server holt sie und speichert eine Kopie in Frankfurt, die App lädt nichts von TikTok & Co.
- **Video-Player in der App:** Tippen aufs Vorschaubild spielt das Video direkt in der App ab, auch **ohne TikTok- oder Instagram-Konto**, und man kann im Player upvoten. Beim ersten Mal fragt der Player kurz nach (Datenschutz). Manche Videos erlauben kein Einbetten, dann hilft „In TikTok öffnen“, das geht im Browser auch ohne Konto.
- **Weiterempfehlen für alle:** ↗ oben rechts öffnet Kurzvideo, Link, WhatsApp und QR-Code. Im Team-Reiter gibt es die Karte „App weiterempfehlen“. Nach einigen Starts fragt die App einmal freundlich nach einer Bewertung.
- **Rückmeldungen:** Bewerten (Sterne), Ideen und Fehler melden (unter ↗ und „Hilfe und Version“). Unerwartete Fehler meldet die App automatisch. Alles landet beim Administrator unter „Rückmeldungen“, neue mit Zähler.
- **Trainingspläne:** Übungen mit Abschnitten (Aufwärmen, Spiel, Abschluss oder eigene Namen), Vorlagen mit eigenem Namen ohne Datum („⭐ Meine Vorlagen“, mit „📅 Einplanen“). Pläne sind geheim, bis der Coach sie veröffentlicht, wahlweise mit oder ohne Benachrichtigung. Zurückziehen jederzeit.
- **Coach-Sammlung:** Reiter Training → „📚 Sammlung“, nach Kategorien gruppiert, Kategorie mit 🏷️ änderbar.
- **Eigene Videos:** Wer teilt, upvotet automatisch mit und kann den Upvote jederzeit zurücknehmen.
- **Durchswipen:** Im Pool „▶ Durchswipen“: ein Video nach dem anderen, rechts wischen = gut (Upvote), links = nicht so gut (auch per Knopf oder Pfeiltasten).
- **Kommentare:** zu jedem Video (💬 neben dem Upvote oder im Player), mit Upvotes auf Kommentare. Die besten stehen oben. Eigene löschen, der Coach darf jeden löschen.
- **Entdecken:** beliebte Videos anderer Mannschaften, anonym.
- **Konto ohne E-Mail:** Name + persönlicher Zugangscode zum Anmelden auf anderen Geräten. Doppelte Mitglieder kann der Coach zusammenführen.
- **Coach-Werkzeuge:** Farbe und Logo, Kategorien, Upvote-Schwelle, Mitgliederübersicht mit Statistik, Backup (CSV/JSON).
- **Benachrichtigungen** (Web-Push vorbereitet, voll erst mit der nativen App).
- **Administrator:** sieht alle Vereine, arbeitet darin mit Coach-Rechten, ändert Rollen.
- **Datenschutz:** Altersabfrage (ab 16 / unter 16 mit Eltern), Einwilligungsnachweis, Vorschaubilder vom eigenen Server, Player lädt erst nach Antippen, keine Google-Schriften, kein Tracking.
- **Hilfe:** Anleitung für Coach und Spieler, „Neu in dieser Version“, Versionsverlauf, App weiterempfehlen, „Spendier mir ein Bier“.

## Technik in einem Satz

Eine einzelne Web-App (`docs/index.html`, GitHub Pages) spricht mit einer Supabase-Datenbank in Frankfurt. Alle Zugriffe laufen über geprüfte Funktionen, die Tabellen sind direkt gesperrt. Migrationen: `supabase/migrations/0001–0025`. Die Edge Function `supabase/functions/ai-plan` ist die optionale KI-Hilfe für Trainingspläne (Schlüssel, Adresse und Modell trägt der Administrator unter „Hinweise & KI“ ein). Die Edge Function `supabase/functions/media` holt Vorschaubilder (ausgelöst per Datenbank-Trigger beim Teilen, nachts räumt sie Bilder gelöschter Beiträge auf).

## Checkliste vor dem Verteilen

| | Punkt | Status |
|---|---|---|
| ✅ | Impressum und Datenschutzerklärung ausgefüllt | erledigt |
| ❗ | **Administrator-Passwort anlegen** (Code steht in Supabase → Table Editor → `admin_setup`) | offen |
| ❗ | **Supabase-Auftragsverarbeitung (DPA)** im Dashboard abschließen | offen |
| ✅ | Datenbank-Wachhalter (GitHub Action alle 3 Tage) | läuft, am 28.11. getestet |
| ⚠️ | **Backups:** Der kostenlose Supabase-Tarif hat keine automatischen Backups. Coaches können über „Backup“ exportieren. Für den Ernstfall: Supabase Pro (ca. 25 $/Monat) oder regelmäßiger Export | bewusst entscheiden |
| ⚠️ | Migration `0016_multi_team_push.sql` (Push für mehrere Mannschaften auf einem Gerät) | noch nicht eingespielt, erst mit der nativen App nötig |
| ⚠️ | Mit dem Verein klären, wie die Eltern von unter 16-Jährigen zustimmen | offen |

## Grenzen, die man kennen sollte

- **Mehrere Mannschaften** gehen jetzt: oben auf den Mannschaftsnamen tippen → wechseln oder „+ Weitere Mannschaft“. Jede Mannschaft hat ihren eigenen Zugangscode.
- **iPhone:** Apple lässt Web-Apps nicht ins Teilen-Menü. Lösung: Kurzbefehl „Hear Me Coach“ (Reiter Team, oben, bis er eingerichtet ist) oder später die native App. Auf Android erscheint Hear Me Coach direkt im Teilen-Menü.
- **Zugangscode merken:** Wer ihn verliert und den Browser-Speicher löscht, kommt nicht mehr in sein Profil. Der Coach kann aber ein neues Mitglied zusammenführen.
- **Kostenloser Supabase-Tarif:** 500 MB Datenbank. Da nur Links und Texte gespeichert werden, reicht das für Freunde und etliche Vereine weit.

## Späterer Umzug auf eine eigene Domain

1. Neue Domain **getrennt** hosten (zweites Repo, Cloudflare Pages oder Netlify), **nicht** per CNAME auf dieses Repo.
2. Die alte GitHub-Seite bleibt und leitet weiter. Dabei wird die Anmeldung mitgegeben, niemand muss sich neu anmelden. (Wird gebaut, sobald die Domain feststeht.)
3. Datenbank bleibt gleich, nichts geht verloren.
4. Wer die App auf dem Startbildschirm hat, legt sie einmal neu an.
5. Impressum, Datenschutz und `og:image` in `info.html` auf die neue Domain anpassen.

## Noch nicht gebaut

- Anleitungsschritt „App auf den Startbildschirm“ (Android / iPhone)
- Native App (Expo): wartet auf Expo-, Apple- und Google-Konten
- Weiterleitung für den Domain-Umzug
- Wiederherstellen aus Backup

## Werbematerial selbst ändern

Die Videos entstehen aus `marketing/story.html` (Szenen und Texte), `marketing/render.py` (Bilder → MP4) und `marketing/music.py` (selbst erzeugte Musik). Die Stimme ist „Thorsten“ aus Piper (CC0). Musik und Stimme sind frei verwendbar.


## Neu in 1.20.0
- Feedback, Ideen und Fehlermeldungen: bis zu 3 Bilder anhängen (verkleinert, nur im Admin-Bereich sichtbar), Eingabe per Sprache (🎤, Browser-Spracherkennung, keine Aufnahme).
- Admin: „Hinweise & KI“ mit Discord-Webhook, Telegram-Bot und OpenAI-kompatibler KI. Die Zugangsdaten liegen nur in `admin_config`.
- Rote Zähler an den Reitern (`activity`), Flammen für Videos und Kommentare, 🏆 für das beste Video der Mannschaft.
- Entdecken: „Heißeste“, Kategorie-Filter, Vereinsname nur wenn der Coach ihn freigibt (`team.share_name`).
- Trainingsplan: Notiz-Abschnitte ohne Video (`session_item.post_id` ist jetzt leer erlaubt).

## Neu in 1.21.0: Verein und Vorstand
- Tabellen `club` und `club_board`; Vorstand meldet sich mit eigenem Token an (Team-Reiter ganz unten „Verein (Vorstand)“, oder die App-Adresse mit ?verein), weitere Vorstandsmitglieder treten mit dem Vorstands-Code bei.
- Der Vorstand nimmt Mannschaften per Coach-Code auf, sieht Mitglieder, Rollen und Zahlen, ernennt Coaches (`club_set_role`) und sieht die heißesten Videos (Woche, Monat, Immer, Kategorie).
- Coaches bleiben in ihrer Mannschaft; nur der Vorstand ändert Rollen oder entfernt eine Mannschaft.
- Entdecken: Vereinspool (`club_pool`) mit Mannschaftsnamen; Mannschaften können das Teilen im Verein ausschalten (`team.share_club`).

## Ideen, noch nicht gebaut
- Coach zwischen Mannschaften des Vereins verschieben (aktuell: über Rollen und Coach-Code).
- Eigene Pool-Stufe für eine Region (öffentlich, freiwillig).
- Echte Sprachaufnahme am Feedback (bewusst nicht gewünscht).
