# iPod 5 Retro EQ Player (iOS 9.3.5 / Jailbreak)

Dieses Projekt enthält die komplette native **Objective-C iOS-App** für deinen gejailbreakten **iPod touch 5 (iOS 9.3.5, 32-Bit / armv7)**.

## Enthaltene Features
* **Dark-Mode Retro-iPod-UI** mit **Clickwheel** (Mitte = Play/Pause, Oben = MENU, Unten = OK, Links/Rechts = Prev/Next)
* **4 kompakte Eck-Buttons** (Oben links: Settings, Oben rechts: Files, Unten links: Back, Unten rechts: Now Playing)
* **Sortierbares Startmenü** (Music, Equalizer, Playlists) über **Edit**
* **10-Band-EQ** mit `AVAudioEngine` + `AVAudioUnitEQ`
* **Crinacle Zero Blue**-Profil vorinstalliert + eigene Profile erstellen & bearbeiten
* **Hosentaschen-Steuerung** (`MPRemoteCommandCenter`) → funktioniert nahtlos mit **Activator**

## So bekommst du die `.ipa` auf deinen iPod (ohne Mac)
1. Lade alle Dateien aus diesem ZIP in ein neues **GitHub-Repository** hoch (Branch `main`).
2. Gehe im Repo auf **Actions** → wähle **Build iPod5 EQ IPA** → lade dir nach ~1 Minute die fertige **`iPodEQPlayer.ipa`** herunter.
3. Installiere in Cydia auf deinem iPod 5 **AppSync Unified** (und optional **Activator** für Lauter/Leiser-Skip in der Hosentasche).
4. Installiere die `.ipa` per **Sideloadly** oder **Filza** direkt auf dem iPod.
