#!/usr/bin/env python3
"""Single source for version, changelog and guides.
Writes the block between the @@CONTENT markers in app/index.html and the Markdown docs
(CHANGELOG.md, NUTZUNG.md) so the in-app text and the repo docs never drift apart.
Usage: python3 tools/build_content.py   (run from the repo root)"""
import json, re, pathlib

VERSION = "1.22.1"

CHANGELOG = [
 {"v":"1.22.1","date":"29.11.2026","title":"Passwort anzeigen","items":[
   "Bei Passwort-Feldern gibt es jetzt „Passwort anzeigen“. Die Tastatur schreibt dort nicht mehr automatisch groß und korrigiert nichts, damit sich beim Anmelden niemand vertippt."]},
 {"v":"1.22.0","date":"29.11.2026","title":"Administrator kann löschen","items":[
   "Der Administrator kann Mannschaften löschen. Zur Sicherheit muss er den Namen der Mannschaft eintippen.",
   "Neue Liste „Vereine (Vorstand)“ im Administrator-Bereich. Beim Löschen eines Vereins bleiben die Mannschaften bestehen."]},
 {"v":"1.21.1","date":"29.11.2026","title":"Vorstands-Zugang dezenter","items":[
   "Der Link „Verein (Vorstand)“ steht nicht mehr auf der Startseite, sondern nur noch im Team-Reiter ganz unten. Für Vorstände ohne Mannschaft: Adresse der App mit ?verein am Ende öffnen."]},
 {"v":"1.21.0","date":"29.11.2026","title":"Verein und Vorstand","items":[
   "Neu: Verein. Der Vorstand legt den Verein an (unten auf der Startseite: „Verein (Vorstand)“) und nimmt Mannschaften mit ihrem Coach-Code auf.",
   "Der Vorstand sieht alle Mannschaften des Vereins, ernennt Coaches und sieht, welche Videos der Woche, des Monats und aller Zeiten am heißesten brennen. Er ist kein Administrator der App.",
   "Coaches bleiben in ihrer Mannschaft. Nur der Vorstand ändert Rollen oder entfernt eine Mannschaft aus dem Verein.",
   "Unter „Entdecken“ gibt es jetzt den Vereinspool: Videos aus den Mannschaften deines Vereins, mit Mannschaftsnamen. Jede Mannschaft kann das Teilen im Verein ausschalten."]},
 {"v":"1.20.0","date":"29.11.2026","title":"Bilder im Feedback, rote Zähler, Flammen, Notizen im Plan","items":[
   "Feedback, Ideen und Fehlermeldungen: Du kannst jetzt bis zu 3 Bilder oder Screenshots anhängen. Sehen kann sie nur der Entwickler.",
   "Per Sprache eingeben: Neben Textfeldern gibt es ein 🎤. Dein Browser wandelt Sprache in Text um, eine Aufnahme wird nicht gespeichert.",
   "Rote Zähler an den Reitern zeigen, was neu ist: neue Videos und Upvotes im Pool, veröffentlichte Trainingspläne, neue Mitglieder.",
   "Flammen 🔥: Je mehr Upvotes ein Video oder Kommentar hat, desto höher brennt die Flamme. Das beste Video eurer Mannschaft aller Zeiten bekommt einen 🏆.",
   "Entdecken: neue Sortierung „Heißeste“, Kategorien zum Filtern und, wenn ein Verein es erlaubt, sein Name.",
   "Trainingsplan: eigene Notizen und Pausen als Abschnitte, z. B. „Trinkpause“ oder „Max macht das Tor-Training“.",
   "Optional für den Administrator: Rückmeldungen auf Telegram oder Discord erhalten und eine KI (OpenAI-kompatibel) für den Trainingsplan anschließen."]},
 {"v":"1.19.0","date":"29.11.2026","title":"Trainingspläne mit Abschnitten und Vorlagen","items":[
   "Übungen im Trainingsplan bekommen Abschnitte wie Aufwärmen, Spiel oder Abschluss, auch mit eigenen Bezeichnungen.",
   "Vorlagen: Speichere einen Plan mit eigenem Namen ohne Datum (z. B. „Standard Dienstag“) und plane ihn später mit einem Tipp für einen Tag ein.",
   "Sichtbarkeit: Pläne bleiben geheim, bis du sie veröffentlichst. Beim Veröffentlichen entscheidest du, ob die Mannschaft benachrichtigt wird. Zurückziehen geht jederzeit.",
   "Coach-Sammlung: Alle aufgenommenen Videos nach Kategorien gruppiert, Kategorie mit 🏷️ direkt änderbar."]},
 {"v":"1.18.0","date":"29.11.2026","title":"Eigene Videos upvoten","items":[
   "Wenn du ein Video teilst, bekommt es automatisch deinen Upvote. Findest du später ein besseres, nimmst du ihn mit ▲ einfach wieder zurück.",
   "Durchswipen: rechts = gut (Upvote), links = nicht so gut."]},
 {"v":"1.17.0","date":"29.11.2026","title":"Durchswipen","items":[
   "Neu im Pool: „▶ Durchswipen“. Ein Video nach dem anderen ansehen und abstimmen: nach rechts wischen = Upvote, nach links = weiter. Geht auch mit den Knöpfen.",
   "Kommentare lassen sich beim Swipen öffnen, danach geht es beim selben Video weiter.",
   "Tippst du bei deinem eigenen Video auf ▲, erklärt die App jetzt, warum du es nicht selbst upvoten kannst."]},
 {"v":"1.16.0","date":"29.11.2026","title":"Mehrere Mannschaften","items":[
   "Du kannst jetzt in mehreren Mannschaften sein, als Coach oder Spieler, und schnell wechseln: Tippe oben auf den Mannschaftsnamen.",
   "„+ Weitere Mannschaft“: mit Einladungs-Code beitreten, neue Mannschaft anlegen oder mit dem Zugangscode einer anderen Mannschaft anmelden.",
   "Beim Teilen wählst du, in welche Mannschaft das Video kommt.",
   "Öffnest du eine Einladung, während du schon angemeldet bist, kannst du zusätzlich beitreten."]},
 {"v":"1.15.0","date":"29.11.2026","title":"Besser auf dem iPhone","items":[
   "Die Zustimmung beim ersten Start wird auf dem iPhone jetzt sauber dargestellt.",
   "iPhone: Der Kurzbefehl „Hear Me Coach“ steht jetzt oben im Reiter „Team“, bis er eingerichtet ist. Damit teilst du direkt aus Instagram und TikTok, ohne Kopieren."]},
 {"v":"1.14.0","date":"29.11.2026","title":"Weiterempfehlen, bewerten, Fehler melden","items":[
   "Neu oben rechts: ↗ Teilen. Damit gibst du die App mit Kurzvideo, Link, WhatsApp oder QR-Code an andere Mannschaften weiter.",
   "Du kannst die App jetzt bewerten und Ideen oder Fehler direkt an den Entwickler schicken (unter ↗ oder unter „Hilfe und Version“).",
   "Unerwartete Fehler meldet die App automatisch, ohne persönliche Inhalte, damit sie schnell behoben werden können."]},
 {"v":"1.13.0","date":"29.11.2026","title":"Pitch-Videos und Werbematerial","items":[
   "Drei kurze Werbevideos (Story mit Text, Story mit Sprecher, Kurzfassung für Status und Stories) mit selbst erzeugter Musik.",
   "Für den Administrator: Bereich „Teilen & Werbung“ mit allen Videos, dem GIF, QR-Code, Einladungstext und Links an einem Ort."]},
 {"v":"1.12.0","date":"28.11.2026","title":"Kommentare","items":[
   "Neu: Kommentare zu jedem Video, z. B. „Starke Passübung“ oder „Haben wir letzte Woche schon gemacht“. Tippe auf 💬 neben dem Upvote oder im Player auf „Kommentare“.",
   "Kommentare kannst du upvoten, die besten stehen oben. Eigene Kommentare kannst du löschen, der Coach jeden.",
   "Lässt sich ein TikTok-Video nicht abspielen (gelöscht, privat, gesperrt), sagt der Player das jetzt klar und bietet „In TikTok öffnen“ an."]},
 {"v":"1.11.0","date":"28.11.2026","title":"Aufgeräumt, mit Vorschaubildern und Video-Player","items":[
   "Weniger Reiter: Pool, Training und Team (Coaches zusätzlich „Coach“). „Meine“ findest du jetzt im Pool, Statistik und Entdecken oben im Reiter „Team“.",
   "Der Reiter „Team“ zeigt oben nur das Wichtigste. Einstellungen, Benachrichtigungen, Backup und Hilfe liegen unter „Mehr“.",
   "Jedes Video hat jetzt ein Vorschaubild. Die Bilder liegen auf unserem Server in Frankfurt, TikTok und Co. erfahren beim Öffnen des Pools nichts von dir.",
   "Videos laufen direkt in der App, auch ohne TikTok- oder Instagram-Konto. Tippe auf das Vorschaubild und upvote gleich im Player."]},
 {"v":"1.10.0","date":"28.11.2026","title":"App weiterempfehlen","items":["Im Reiter „Team“ gibt es jetzt „App weiterempfehlen“: animierte Kurzerklärung, QR-Code und Teilen per WhatsApp oder Teilen-Menü. Das führt auf die allgemeine Info-Seite, nicht in deine Mannschaft."]},
 {"v":"1.9.0","date":"28.11.2026","title":"Datenschutz und Altersbestätigung","items":[
   "Beim ersten Start fragt die App nach deinem Alter (ab 16, oder unter 16 mit Zustimmung der Eltern) und nach deinem Einverständnis mit der Datenschutzerklärung.",
   "Neu: Datenschutzerklärung und Impressum, verlinkt in der App.",
   "Vorschaubilder und Titel von TikTok, YouTube & Co. werden nur noch geladen, wenn du das erlaubst. Du kannst das unter „Hilfe und Version“ jederzeit ändern.",
   "Keine Schriften mehr von Google: Es wird beim Öffnen der App keine Verbindung zu fremden Servern aufgebaut."]},
 {"v":"1.8.1","date":"28.11.2026","title":"Ein Bier für die App","items":["Im Reiter „Team“ unter „Hilfe und Version“ gibt es jetzt „Spendier mir ein Bier“. Die App bleibt kostenlos, das ist freiwillig."]},
 {"v":"1.8.0","date":"28.11.2026","title":"Administrator über allen Vereinen","items":[
   "Neu: ein Administrator, der in jeden Verein hineinschauen und dort wie ein Coach alles einstellen kann: Videos, Training, Farbe und Logo, Mitglieder.",
   "Das Passwort legt der Administrator beim ersten Mal selbst an. Nach 5 falschen Versuchen ist die Anmeldung 15 Minuten gesperrt.",
   "Der Administrator sieht alle Vereine mit Kennzahlen und kann Rollen ändern (Coach oder Spieler). Eigene Aktionen wie Upvote, Teilen oder Bewerten sind für ihn gesperrt.",
   "Den Zugang findest du unten auf der Startseite und im Reiter „Team“: „Administrator-Zugang“."]},
 {"v":"1.7.1","date":"28.11.2026","title":"Stabilere Verbindung","items":[
   "Bei schlechter Verbindung oder wenn der Server nicht antwortet, zeigt die App jetzt eine klare Meldung statt Fehlertext.",
   "Wer schon angemeldet ist, landet bei fehlender Verbindung nicht mehr im Demo-Modus, sondern auf einer Seite mit „Nochmal versuchen“. Die Daten bleiben unberührt.",
   "Lesende Abfragen werden bei einem Aussetzer automatisch noch einmal versucht."]},
 {"v":"1.7.0","date":"28.11.2026","title":"Anleitung, Backup und Neuigkeiten","items":[
   "Geführte Anleitung für Coaches, Mitglieder und Solo-Training. Du findest sie jederzeit über das ? oben rechts.",
   "Checkliste „Erste Schritte“ mit Direktsprung zur richtigen Stelle.",
   "Backup: Der Coach lädt die ganze Mannschaft als Datei herunter, jede Person ihre eigenen Daten.",
   "Versionsverlauf und Hinweis „Neu in dieser Version“."]},
 {"v":"1.6.0","date":"28.11.2026","title":"Mannschaft und Zufallstraining","items":[
   "Im Reiter „Team“ siehst du jetzt, wer in der Mannschaft ist, mit Statistiken pro Person und Top-Scout.",
   "Coach: 🎲 Zufallstraining stellt aus Videos mit genug Upvotes eine Einheit zusammen."]},
 {"v":"1.5.0","date":"28.11.2026","title":"Entdecken","items":[
   "Neuer Reiter „Entdecken“: Was andere Mannschaften derselben Sportart gerade beliebt finden und trainieren. Nur Zahlen, keine Namen.",
   "Coach: Teilnahme lässt sich unter „Team“ abschalten."]},
 {"v":"1.4.0","title":"Einladen und Zugangscode","items":[
   "Einladung per QR-Code und Link. Ohne den Code vom Coach kommt niemand in die Mannschaft.",
   "Persönlicher Zugangscode zum Speichern, damit dein Profil auf jedem Gerät wiederkommt.",
   "Namen sind in der Mannschaft eindeutig. Coach: doppelte Mitglieder lassen sich zusammenführen."]},
 {"v":"1.3.0","title":"App und Benachrichtigungen","items":[
   "Android- und iPhone-App: Videos direkt aus TikTok, Instagram und YouTube teilen.",
   "Benachrichtigungen für neue Videos, Upvotes, Coach-Warteschlange, neue Trainingspläne, Bewertungserinnerung und Ergebnis. Jede Art einzeln abschaltbar, Nachtruhe 22 bis 7 Uhr."]},
 {"v":"1.2.0","title":"Training und Statistik","items":[
   "Trainingspläne mit Datum, Ort und Übungen, Bewertung nach dem Training.",
   "„Gemacht“ pro Übung und persönliche Statistik.",
   "Anmeldung ohne E-Mail per Zugangscode."]},
 {"v":"1.1.0","title":"Design","items":[
   "Farben und Linien passend zur Sportart, eigene Vereinsfarbe und Logo.",
   "Heller und dunkler Modus, bessere Darstellung am PC."]},
 {"v":"1.0.0","title":"Beta","items":[
   "Videolinks aus TikTok, Instagram und YouTube in den Pool der Mannschaft teilen.",
   "Upvotes, ab einer Schwelle prüft der Coach und nimmt Videos ins Training auf.",
   "Jede Sportart mit eigenen Kategorien, Solo-Modus für Training allein."]},
]

# act: invite | share | code | random | prefs | backup  (what "Zeig mir" does after switching to the tab)
GUIDES = {
 "coach": {"title":"Anleitung für Coaches","steps":[
  {"icon":"👋","title":"So läuft es ab","text":[
    "Deine Spieler teilen Trainingsvideos in einen gemeinsamen **Pool**. Die Mannschaft **upvotet**, was sie trainieren will. Ab einer Schwelle landet ein Video bei dir. Du nimmst es **ins Training** auf und plant daraus eine Einheit.",
    "Die nächsten Schritte zeigen dir, wo du was findest. Über das **?** oben rechts kommst du jederzeit zurück."]},
  {"icon":"📲","title":"Mitspieler einladen","text":[
    "Im Reiter **Team** findest du ganz oben den QR-Code und den Einladungslink. Wer ihn öffnet, gibt nur noch seinen Namen ein.",
    "Der **Spieler-Code** ist für die Mannschaft. Den **Co-Trainer-Code** (weiter unten) gibst du nur an andere Trainer. Ohne Code kommt niemand rein."],"tab":"team","act":"invite","go":"Einladung zeigen"},
  {"icon":"🔗","title":"Videos teilen","text":[
    "**Android und App:** In TikTok, Instagram oder YouTube auf **Teilen** tippen und **Hear Me Coach** wählen.",
    "**iPhone im Browser:** Im Video Teilen, **Link kopieren**, dann hier auf **+ Link teilen** tippen. Der Link wird erkannt. Wähle eine Kategorie und sende ihn ab.",
    "Auf dem PC reicht Einfügen mit Strg+V, egal wo du in der App bist."],"tab":"pool","act":"share","go":"Link teilen"},
  {"icon":"▲","title":"Pool und Upvotes","text":[
    "Im **Pool** sieht jeder die Videos und kann sie upvoten. Eigene Videos lassen sich nicht upvoten. Wer anonym teilt, bleibt für Mitspieler unsichtbar, du siehst es immer.",
    "Wie viele Upvotes nötig sind, stellst du unter **Team → Coach-Einstellungen** ein."],"tab":"pool","go":"Pool öffnen"},
  {"icon":"⭐","title":"Videos prüfen","text":[
    "Im Reiter **Coach** liegen die Videos, die die Schwelle erreicht haben, oben. Gib Sterne, schreibe eine Notiz (privat oder für alle) und entscheide: **Ins Training**, **Angeschaut** oder **Ablehnen** mit Grund.",
    "Die Mannschaft sieht, was aus ihren Videos wurde."],"tab":"coach","go":"Coach-Reiter öffnen"},
  {"icon":"📋","title":"Training planen","text":[
    "Im Reiter **Training** erstellst du mit **+ Neue Einheit** einen Plan: Datum, Ort und Übungen aus den aufgenommenen Videos mit Minuten.",
    "Keine Zeit? **🎲 Zufall** wählt Videos mit mindestens so vielen Upvotes, wie du vorgibst, und sortiert sie nach euren Kategorien. Du kannst alles ändern.",
    "Mit **Veröffentlichen** sehen es alle und bekommen eine Benachrichtigung. Vorher bleibt es ein Entwurf nur für dich."],"tab":"training","act":"random","go":"Zufallstraining testen"},
  {"icon":"✅","title":"Nach dem Training","text":[
    "Alle können das Training bewerten (Sterne, Kommentar ohne Namen für dich) und bei Übungen **✓ Gemacht** antippen. Das füllt die **Statistik**.",
    "Unter **Team** siehst du, wer wie viele Videos geteilt hat und wessen Videos ankommen. Oben im Reiter **Team** führt **🌍 Entdecken** zu dem, was andere Mannschaften trainieren, und **📊 Statistik** zu euren Trainingstagen."],"tab":"team","go":"Mannschaft ansehen"},
  {"icon":"🔐","title":"Zugangscode und Backup","text":[
    "Speichere deinen **persönlichen Zugangscode** (Notizen oder Bildschirmfoto). Ohne ihn kommst du nach einem Gerätewechsel nicht mehr in dein Profil.",
    "Unter **Team → Sichern** lädst du die ganze Mannschaft als Backup herunter. Das lohnt sich zum Beispiel einmal im Monat."],"tab":"team","act":"backup","go":"Zum Backup"}]},
 "player": {"title":"Anleitung für Mitglieder","steps":[
  {"icon":"👋","title":"Willkommen im Team","text":[
    "Hier sammelt die Mannschaft Trainingsvideos aus TikTok, Instagram und YouTube. Ihr stimmt ab, was ihr trainieren wollt. Der Coach wählt aus und plant das Training.",
    "Über das **?** oben rechts kommst du jederzeit zu dieser Anleitung."]},
  {"icon":"🔐","title":"Zugangscode sichern","text":[
    "Du hast einen **persönlichen Zugangscode** bekommen. Speichere ihn in den Notizen oder mit einem Bildschirmfoto.",
    "Damit meldest du dich auf einem neuen Handy oder in der App wieder an. Ohne Code sind deine Videos und Upvotes weg."],"tab":"team","act":"code","go":"Zum Zugangscode"},
  {"icon":"🔗","title":"Ein Video teilen","text":[
    "**Android und App:** In TikTok, Instagram oder YouTube auf **Teilen** tippen und **Hear Me Coach** wählen.",
    "**iPhone im Browser:** Im Video Teilen, **Link kopieren**, hier auf **+ Link teilen** tippen. Kategorie wählen, absenden. Auf Wunsch anonym, nur der Coach sieht dann deinen Namen."],"tab":"pool","act":"share","go":"Link teilen"},
  {"icon":"▲","title":"Upvoten","text":[
    "Im **Pool** siehst du die Videos der anderen. Tippe auf **▲**, wenn du das trainieren willst. Ab einer bestimmten Zahl Upvotes schaut der Coach es sich an.",
    "Im Pool unter **Meine** siehst du, was aus deinen Videos geworden ist."],"tab":"pool","go":"Pool öffnen"},
  {"icon":"📋","title":"Training und Bewertung","text":[
    "Im Reiter **Training** steht der nächste Plan des Coaches mit den Übungen. Nach dem Training kannst du es bewerten, der Coach sieht dein Feedback ohne Namen.",
    "Tippe bei Übungen auf **✓ Gemacht**. Das ergibt deine **Statistik**."],"tab":"training","go":"Training öffnen"},
  {"icon":"👥","title":"Mannschaft und Entdecken","text":[
    "Unter **Team** siehst du, wer dabei ist und wessen Videos am besten ankommen. Oben im Reiter **Team** führt **🌍 Entdecken** zu dem, was andere Mannschaften derselben Sportart gerade beliebt finden."],"tab":"team","go":"Mannschaft ansehen"},
  {"icon":"🔔","title":"Benachrichtigungen","text":[
    "In der App bekommst du Hinweise zu neuen Plänen, Upvotes und der Bewertung nach dem Training. Unter **Team → Benachrichtigungen** stellst du ein, was du willst. Nachts ist Ruhe."],"tab":"team","act":"prefs","go":"Einstellungen öffnen"}]},
 "solo": {"title":"Anleitung für dein Training","steps":[
  {"icon":"👋","title":"Dein Training allein","text":[
    "Sammle Übungsvideos aus TikTok, Instagram und YouTube, ordne sie nach Kategorien (zum Beispiel Brust, Beine) und halte fest, was du gemacht hast.",
    "Über das **?** oben rechts kommst du jederzeit zu dieser Anleitung."]},
  {"icon":"🔐","title":"Zugangscode sichern","text":[
    "Speichere deinen **persönlichen Zugangscode**. Damit bekommst du deine Sammlung auf jedem Gerät zurück."],"tab":"team","act":"code","go":"Zum Zugangscode"},
  {"icon":"🔗","title":"Videos speichern","text":[
    "**Android und App:** In TikTok, Instagram oder YouTube auf **Teilen** tippen und **Hear Me Coach** wählen.",
    "**iPhone im Browser:** Link kopieren, hier **+ Video speichern** tippen, Kategorie wählen."],"tab":"all","act":"share","go":"Video speichern"},
  {"icon":"⭐","title":"Bewerten und sortieren","text":[
    "Gib Sterne direkt auf der Karte, markiere **Favorit / Okay / Nicht meins** und sortiere nach Bewertung, Neu oder Häufigkeit."],"tab":"all","go":"Sammlung öffnen"},
  {"icon":"✅","title":"Gemacht und Statistik","text":[
    "Tippe nach dem Training bei einer Übung auf **✓ Gemacht**. Im Reiter **Statistik** siehst du Trainingstage, Wochen in Folge und welche Kategorien du bevorzugst."],"tab":"stats","go":"Statistik öffnen"},
  {"icon":"🔍","title":"Entdecken und Backup","text":[
    "**🌍 Entdecken** (oben in den Einstellungen) zeigt, was bei anderen in deiner Sportart beliebt ist. Unter **Einstellungen → Mehr → Backup** lädst du deine Daten als Datei herunter."],"tab":"team","act":"backup","go":"Zum Backup"}]},
}

root = pathlib.Path(__file__).resolve().parent.parent
block = ("// @@CONTENT-START (generiert von tools/build_content.py, nicht von Hand ändern)\n"
         f"const APP_VERSION = {json.dumps(VERSION)};\n"
         f"const CHANGELOG = {json.dumps(CHANGELOG, ensure_ascii=False)};\n"
         f"const GUIDES = {json.dumps(GUIDES, ensure_ascii=False)};\n"
         "// @@CONTENT-END")
p = root / ("docs" if (root / "docs" / "index.html").exists() else "app") / "index.html"
s = p.read_text()
if "// @@CONTENT-START" in s:
    s = re.sub(r"// @@CONTENT-START.*?// @@CONTENT-END", lambda m: block, s, flags=re.S)
else:
    s = s.replace("const store = {", block + "\nconst store = {", 1)
p.write_text(s)

md = ["# Änderungsverlauf", "", "Neueste Version zuerst. Derselbe Text steht in der App unter „Team → Versionsverlauf“.", ""]
for c in CHANGELOG:
    md += [f"## {c['v']}" + (f" ({c['date']})" if c.get("date") else "") + f": {c['title']}", ""] + [f"- {i}" for i in c["items"]] + [""]
(root / "CHANGELOG.md").write_text("\n".join(md))

def plain(t): return t
md = ["# Anleitung zur Nutzung", "", "Diese Anleitung gibt es auch in der App (? oben rechts). Sie führt Schritt für Schritt durch alles und springt auf Wunsch direkt zur richtigen Stelle.", ""]
for k in ("coach", "player", "solo"):
    g = GUIDES[k]; md += [f"## {g['title']}", ""]
    for i, st in enumerate(g["steps"], 1):
        md += [f"### {i}. {st['title']}", ""]
        for para in st["text"]: md += [para, ""]
(root / "NUTZUNG.md").write_text("\n".join(md))
print("ok", VERSION)
