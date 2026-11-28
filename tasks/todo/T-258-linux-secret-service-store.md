---
id: T-258
title: Linux – úložiště tajných údajů (Secret Service / klíčenka sezení)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 1):** Secret Service API přímo přes D-Bus s knihovnou
> `Tmds.DBus.Protocol` (MIT); AOT/trim kompatibilitu a přímou referenci (centrální správa balíčků) je nutné ověřit. Stejná
> knihovna D-Bus platí pro T-259 a T-261.

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 2):** bez služby Secret Service jsou hesla nedostupná a okno Nastavení
> to vysvětlí (žádný náhradní soubor ani heslo v paměti).

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 3):** popisek položky v klíčence „LayerPeek – <tiskárna>“ jako na
> ostatních OS.

## Cíl
Implementace `ISecretStore` pro Linux, aby se hesla a API klíče tiskáren ukládaly bezpečně jako na Windows (Credential
Manager, T-002) a macOS (Keychain, T-021). Dnes Linux dostane `UnsupportedSecretStore`
(`src/LayerPeek.App/Composition/AppServices.cs:1253-1259`) – hesla nejdou uložit a `PasswordPolicy` je hlásí jako
nepodporovaná.

## Rozsah
- Nová třída v `src/LayerPeek.App/Platform/Linux/` (nová složka, `[SupportedOSPlatform("linux")]`, `internal sealed`).
- Kontrakt zrcadlí `WindowsCredentialSecretStore` a `KeychainSecretStore`: striktní UTF-8, chyby argumentů hned, chyby
  OS jako `SecretStoreException` bez tajného údaje, chybějící položka `null`/`false`, `SetAsync` vytvoří nebo přepíše,
  **klíče nerozlišují velikost písmen** (jednotná normalizace jako v T-021), maximální délka do `PasswordPolicy`.
- Knihovna: `Tmds.DBus.Protocol` jako přímá `PackageReference` (verze v `Directory.Packages.props`, shodná s verzí
  tranzitivní z `Avalonia.FreeDesktop`, dnes 0.94.1, aby v grafu nebyly dvě); ověřit AOT/trim (publish bez varování) a
  licenci MIT, zapsat do poznámek a `ThirdPartyLicenses`. Sdílená vrstva pro připojení k session bus v
  `Platform/Linux/` (použijí ji T-259 a T-261).
- Šifrovaná relace Secret Service `dh-ietf1024-sha256-aes128-cbc-pkcs7` (plaintext jen pokud ji služba nepodporuje –
  zapsat do logu bez údajů); protokol: https://specifications.freedesktop.org/secret-service-spec/latest/.
- Atributy položky: služba = prefix aplikace, účet = klíč; popisek „LayerPeek – <tiskárna>“ jako na ostatních OS
  (zkontrolovat přesný text v `WindowsCredentialSecretStore` / `KeychainSecretStore` a sjednotit).
- Volání mimo UI vlákno (odemčení klíčenky může zobrazit systémový dialog a čekat).
- Bez služby Secret Service (minimální WM, sezení bez D-Bus) nebo při zrušeném dialogu odemčení: hesla nedostupná
  (`PasswordPolicy` nepodporováno), v okně Nastavení vysvětlující text (nový lokalizovaný řetězec ve všech
  `Strings.*.resx`), aplikace běží dál. Žádný náhradní soubor.
- Testovací režim (T-044): `TestModeSecretStore` v paměti nebo testovací kolekce – nikdy klíčenka uživatele (`AppServices`
  dnes testovací prefix řeší jen pro Windows, řádek 1247).
- Testy: kontraktové testy `ISecretStore` (sdílené s ostatními implementacemi, pokud existují) proti skutečné službě jen
  s explicitním přepínačem (CI bez D-Bus je přeskočí), jinak proti falešnému D-Bus / falešné knihovně.

## Akceptační kritéria
- [ ] Výsledek na každé distribuci a prostředí matice z T-270 (která služba poskytuje Secret Service, zda bez doinstalace)
      v tabulce v poznámkách
- [ ] Na Linuxu s GNOME Keyring i KWallet (Secret Service API) jde heslo tiskárny uložit, přečíst, přepsat a smazat;
      přežije restart aplikace i odhlášení
- [ ] Bez dostupné služby jsou hesla nedostupná, okno Nastavení to vysvětlí ve všech jazycích a aplikace nespadne
- [ ] Testy i testovací režim nikdy nezapíšou do klíčenky uživatele
- [ ] Žádný tajný údaj v logu ani ve výjimce (test)
- [ ] Licence (MIT) a AOT kompatibilita `Tmds.DBus.Protocol` ověřené a zapsané v poznámkách; publish bez varování
      trimu/AOT; jediná verze balíčku v grafu závislostí
- [ ] `docs/architecture.md` – řádek „Tajné údaje“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Kubuntu 22.04 a KWallet** (architekt 2026-11-28, k ověření; neblokuje úkol, jen kritérium pro Kubuntu 22.04).
   Rozhraní Secret Service v KWallet (`kwalletd`) má podle všeho až KDE Frameworks 5.97; Kubuntu 22.04 má KF 5.92, takže
   bez doinstalovaného `gnome-keyring` (nebo KeePassXC) by tam Secret Service chybělo a hesla by podle rozhodnutí
   2026-11-28 byla nedostupná. Nejdřív ověřit. Pokud se to potvrdí, rozhodne uživatel: (a) přijmout (Kubuntu 22.04 =
   hesla jen po doinstalaci `gnome-keyring`, popsat v příručce); (b) doplnit nativní rozhraní KWallet `org.kde.KWallet`
   (dříve zamítnutá varianta c). **Doporučení:** (a).

## Poznámky k implementaci
(vyplní agent po dokončení)
