---
id: T-257
title: Linux – úložiště hesel v Secret Service přes D-Bus (GNOME Keyring, KWallet, KeePassXC)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Systémy bez Secret Service se nepodporují: aplikace běží, ale hesla
> neuloží (dnešní `UnsupportedSecretStore`). Protějšky: `WindowsCredentialSecretStore` (T-002), `KeychainSecretStore`
> (T-021).

## Cíl
Na Linuxu ukládá `ISecretStore` hesla PrusaLink do úložiště podle specifikace freedesktop Secret Service
(https://specifications.freedesktop.org/secret-service-spec/latest/), které poskytuje GNOME Keyring, KWallet
(od KDE Frameworks 5.97 / Plasma 6 s rozhraním Secret Service), KeePassXC a další. Bez služby aplikace běží dál
a uživatel dostane srozumitelnou informaci, proč heslo nejde uložit.

## Rozsah
- **Implementace v App** (`src/LayerPeek.App/Platform/Linux/`), registrace v `Composition/AppServices.CreateSecretStore`
  (dnes `UnsupportedSecretStore` pro „ostatní OS“, ~ř. 1250). Atributy položek po vzoru Keychainu: služba
  `LayerPeek`, účet podle id tiskárny (shodné klíče s `ISecretStore` v Core), štítek čitelný pro uživatele
  („LayerPeek – <název tiskárny>“), kolekce `default` (alias), bez vlastní kolekce.
- **Cesta k API (rozhodnuto 2026-11-29):** **přímo Secret Service přes D-Bus** pomocí Tmds.DBus.Protocol (T-254
  otázka 1), **bez libsecret** (žádná běhová závislost `libsecret-1-0`, žádné `[LibraryImport]` do libsecret). Rozhraní
  `org.freedesktop.Secret.Service` / `.Collection` / `.Item` / `.Prompt` (`OpenSession`, `SearchItems`, `CreateItem`,
  `GetSecret`, `Delete`, `Unlock` s výzvou `Prompt`). **Jen relace `plain`**, bez DH a AES
  (rozhodnuto 2026-11-29). Zdůvodnění: sběrnice relace patří jen přihlášenému uživateli; proces, který by ji uměl
  odposlouchávat, se může Secret Service na heslo zeptat přímo, šifrování relace by tedy ochranu nezvýšilo. Zdůvodnění
  zapsat i do komentáře v kódu. Pokud je úkol první, kdo Tmds.DBus.Protocol použije, přidá
  `PackageVersion` a kontrolu sladění s Avalonií podle pravidla v T-254.
- **Flatpak** (rozhodnuto 2026-11-29): **stejný kód jako mimo sandbox**, manifest (T-268) povolí
  `--talk-name=org.freedesktop.secrets` (zdůvodnění pro review Flathubu: hesla tiskáren v systémovém úložišti klíčů).
  Portál `org.freedesktop.portal.Secret` se nepoužije.
- **Zamčená kolekce / odepřené odemknutí:** GNOME Keyring i KWallet mohou zobrazit vlastní dialog odemknutí; volání
  neblokuje UI vlákno (async, `CancellationToken`, časový limit) a odmítnutí = stav „heslo nedostupné“, ne pád.
- **Chybějící služba** (rozhodnuto 2026-11-29): detekce (D-Bus jméno `org.freedesktop.secrets` neexistuje a nejde
  aktivovat) → stávající chování `UnsupportedSecretStore` plus **hláška u pole hesla v Nastavení** a **řádek
  v Diagnostice**, obojí s odkazem do příručky (návod na GNOME Keyring / KWallet / KeePassXC, T-269); **žádná
  notifikace**. Nové lokalizované texty ve všech 8 `Strings.*.resx`.
- **Bez migrace** (rozhodnuto 2026-11-29): Linux dosud hesla neukládal, nic se nečte ze `settings.json` ani odjinud.
- **Testovací režim (T-044 / T-067):** na Linuxu `TestModeSecretStore` v paměti jako na macOS; testy proti skutečné
  službě jen s izolovanou relací (`dbus-run-session` + `gnome-keyring-daemon --unlock` s dočasným `XDG_DATA_HOME`,
  úklid i po pádu – zásada „testy po sobě nic nenechají“), jinak se přeskočí se `SkipReason`.
- **Bezpečnost:** heslo nikdy do logu ani do výjimek; buffery s heslem po použití vynulovat (`CryptographicOperations.ZeroMemory`).
- **Licence:** Tmds.DBus.Protocol (MIT) do `ThirdPartyLicenses`, pokud tam ještě není (je v AOT binárce už přes
  Avalonii – ověřit, zda ho okno licencí uvádí). Kompatibilita s Native AOT: `IsTrimmable`, bez reflexe.
- **Integrační testy v CI** (T-265, rozhodnuto 2026-11-29): běží pod `dbus-run-session` s `gnome-keyring` v kontejneru.
- **Dokumentace:** `docs/architecture.md` (řádek Tajné údaje pro Linux), `docs/prerequisites.md` (balíčky pro testy:
  `gnome-keyring`, `dbus`, `dbus-x11` / `dbus-run-session`).

## Akceptační kritéria
- [ ] Heslo tiskárny se uloží, načte a smaže přes Secret Service (GNOME Keyring na Ubuntu 24.04 GNOME, KWallet na
      Debian 13 KDE) a po restartu aplikace se načte (ruční část → přesunuto do T-270, pokud agent nemá plochu)
- [ ] Bez služby Secret Service aplikace běží, sleduje tiskárny bez hesla; Nastavení ukáže hlášku u pole hesla a
      Diagnostika řádek, obojí s odkazem do příručky; žádná notifikace
- [ ] Zamčená kolekce / zrušené odemknutí nezablokuje UI a nespadne (test s falešnou implementací)
- [ ] Integrační testy proti izolované relaci `gnome-keyring-daemon` pod `dbus-run-session` (lokálně i v CI; bez
      nástrojů skip), po sobě nic nenechají
- [ ] Tmds.DBus.Protocol přes centrální `PackageVersion` sladěnou s Avalonií (kontrola podle T-254, přidá ji první
      úkol, který balíček použije)
- [ ] Jen relace `plain`, zdůvodnění v komentáři kódu; ve Flatpaku stejná implementace (běh v sandboxu v T-268 / T-270)
- [ ] Nové texty ve všech 8 jazycích, `docs/architecture.md` a `docs/prerequisites.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~libsecret přes `[LibraryImport]`, nebo vlastní klient Secret Service přes D-Bus?~~ → přímo Secret Service přes D-Bus
   s Tmds.DBus.Protocol, bez libsecret (rozhodnuto 2026-11-29).
2. ~~Hláška při chybějícím Secret Service~~ → u pole hesla v Nastavení + řádek v Diagnostice, obojí s odkazem do
   příručky; žádná notifikace (rozhodnuto 2026-11-29).
3. ~~Přechod ze stávajícího stavu~~ → migrace není potřeba, nic se nečte (rozhodnuto 2026-11-29, uživatel nenamítal).
4. ~~Hesla ve Flatpaku~~ → `--talk-name=org.freedesktop.secrets`, stejný kód jako mimo sandbox (rozhodnuto 2026-11-29,
   sdílí T-268).
5. ~~Algoritmus relace Secret Service~~ → jen `plain`, bez DH; sběrnice relace patří uživateli a kdo ji umí číst, může se
   Secret Service zeptat přímo (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
