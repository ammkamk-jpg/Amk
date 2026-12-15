# LiDAR Scan: 3D-Scanner fürs iPhone (eigene App)

Räume, Gegenstände und Umgebungen in 3D scannen, direkt auf dem iPhone, ohne Cloud und ohne Abo.

| Modus | Ergebnis | Braucht |
|---|---|---|
| **Raum & Grundriss** (Apple RoomPlan) | 3D-Raum (USDZ) + Grundriss als PNG mit Wandlängen, Fläche, Raumhöhe; Türen, Fenster, Möbel | iPhone/iPad mit LiDAR, iOS 17 |
| **LiDAR-Scan** (ARKit Mesh) | 3D-Mesh als OBJ in Metern, für Blender, SketchUp, CAD | iPhone/iPad mit LiDAR, iOS 17 |
| **Objekt** (Apple Object Capture) | texturiertes 3D-Modell (USDZ), auf dem Gerät berechnet | LiDAR-iPhone, iOS 17 |

Alles liegt in der Dateien-App unter *Auf meinem iPhone › LiDAR Scan* und lässt sich teilen (AirDrop, Mail, …).
USDZ-Modelle kann man mit „AR“ in den Raum stellen.

## Installieren (ohne Mac)

1. **App in der Cloud bauen**
   - GitHub: Tab **Actions** › **Build TangaScan iOS (unsigned IPA)** › letzter Lauf auf `scan3d` › Artifact **TangaScan-unsigned-ipa** laden und entpacken.
   - Oder Codemagic (codemagic.io): Repo hinzufügen, Branch `scan3d`, Workflow **TangaScan iOS (unsigned IPA)**, Start, `TangaScan-unsigned.ipa` laden.
2. **Aufs iPhone mit Sideloadly** (Windows/Mac, kostenlos): iPhone anstecken, IPA reinziehen, Apple-ID eingeben, Start.
3. Auf dem iPhone: *Einstellungen › Allgemein › VPN & Geräteverwaltung › deine Apple-ID › Vertrauen*.

Mit kostenloser Apple-ID läuft die App 7 Tage, danach in Sideloadly neu installieren (die Scans bleiben).

## Grenzen

- LiDAR-Genauigkeit ca. ±2–5 cm: zum Aufmaß gut, für exakte Planung mit dem Laser nachmessen.
- Gaussian Splats und Cloud-Berechnung (wie bei Polycam) gibt es nicht; alles läuft auf dem Gerät.
- Ohne LiDAR (normale iPhones) sind Raum und LiDAR-Scan gesperrt.
