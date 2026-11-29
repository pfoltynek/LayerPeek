---
id: T-258
title: Linux – systémové notifikace přes `org.freedesktop.Notifications`, ve Flatpaku portál (klik, akce „Falešný poplach“, obrázek)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Protějšky: T-010 (Windows, toast), T-020 (macOS,
> `UNUserNotificationCenter`), T-101 (zkušební upozornění), T-154 (poplach detekce s obrázkem a akcí).

## Cíl
Na Linuxu `INotificationService` posílá notifikace přes D-Bus rozhraní Desktop Notifications
(https://specifications.freedesktop.org/notification-spec/latest/, `org.freedesktop.Notifications.Notify`) se stejným
obsahem a chováním jako na Windows a macOS: klik otevře web tiskárny přes proxy (T-028), poplach detekce má obrázek
a tlačítko „Falešný poplach“, zkušební upozornění (T-101) funguje.

## Rozsah
- **Implementace v App** (`src/LayerPeek.App/Platform/Linux/`), registrace v `AppServices.CreateNotificationService`
  (dnes `NullNotificationService`, ~ř. 423). Knihovna D-Bus: Tmds.DBus.Protocol (T-254 otázka 1, rozhodnuto
  2026-11-29); pokud je úkol první, kdo ji použije, přidá `PackageVersion` a kontrolu sladění s Avalonií podle T-254.
- **Dvě cesty podle kanálu** (rozhodnuto 2026-11-29): **AppImage / deb / rpm / AUR / `.tar.gz`** volají přímo
  `org.freedesktop.Notifications`; **Flatpak** používá portál `org.freedesktop.portal.Notification`
  (https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Notification.html – `AddNotification` /
  `RemoveNotification`, tlačítka a klik jako akce aplikace přes signál `ActionInvoked` portálu, obrázek jako ikona
  `bytes` / soubor). Obě cesty za jedním `INotificationService`, výběr podle toho, zda aplikace běží ve Flatpaku (`FLATPAK_ID` /
  `/.flatpak-info`; pokud už existuje funkce rozpoznání kanálu z T-264, použít ji).
- **Funkce podle `GetCapabilities`:** `actions` (akce `default` = klik, `false-alarm` = „Falešný poplach“), `body`,
  `body-markup` (escapovat, nebo posílat prostý text), obrázek přes hint `image-path` (soubor, `file://`) nebo
  `image-data`; ikona aplikace `app_icon` / hint `desktop-entry` = `io.github.pfoltynek.LayerPeek` (ID aplikace, T-259 otázka 3); hint
  `urgency`. Bez schopnosti `actions` (např. některé démony) notifikace bez tlačítek, klik nic nedělá – zapsat do
  příručky.
- **Signály:** `ActionInvoked` a `NotificationClosed` (spárovat podle id, uvolnit obrázek a dočasný soubor);
  `ActivationToken` (xdg-activation, Wayland) předat při otevření okna / prohlížeče, pokud jde.
- **Obrázek poplachu detekce:** dočasná kopie souboru v soukromé složce aplikace (ne `/tmp` sdílený), smazání po
  zavření notifikace nebo při ukončení aplikace.
- **Bez notifikačního démona** (D-Bus jméno chybí): aplikace běží, chyba jen do logu; zkušební upozornění (T-101) ukáže
  srozumitelnou hlášku – **text navrhne ui-dev a uživatel ho schválí při implementaci** (rozhodnuto 2026-11-29; není
  blokující, nový text ve všech 8 `Strings.*.resx`).
- **Nastavení oznámení OS:** tlačítko „Otevřít nastavení oznámení“ (T-101) se na Linuxu **skryje** (rozhodnuto
  2026-11-29), žádné spouštění nastavení podle plochy.
- **Flatpak (T-268):** jen portál, žádné `--talk-name=org.freedesktop.Notifications` v manifestu.
- **Testy:** jednotkové testy sestavení zprávy `Notify` i `AddNotification` portálu (argumenty, hinty, akce) proti
  falešnému transportu; integrační test proti izolované relaci `dbus-run-session` s testovacím démonem (lokálně i v CI,
  T-265 otázka 2; bez nástrojů skip). Ruční kontrola na KDE, GNOME, COSMIC,
  XFCE (xfce4-notifyd) a Raspberry Pi OS (labwc + `mako` / `swaync`? ověřit, co tam běží).
- **Lokalizace:** žádné nové texty kromě hlášky „bez notifikačního démona“; stávající texty notifikací se použijí beze
  změny.

## Akceptační kritéria
- [ ] Notifikace začátku / konce / chyby tisku, vychladnutí, aktualizace a poplachu detekce se na Linuxu zobrazí
      s ikonou aplikace a správným jazykem
- [ ] Klik otevře web tiskárny přes proxy; „Falešný poplach“ u detekce funguje stejně jako na Windows / macOS
- [ ] Obrázek poplachu detekce se zobrazí (KDE, GNOME) a dočasný soubor se uklidí
- [ ] Bez notifikačního démona aplikace běží, chyba jen v logu
- [ ] Zkušební upozornění (T-101) funguje; bez démona ukáže text schválený uživatelem; tlačítko nastavení oznámení
      OS je na Linuxu skryté
- [ ] Flatpak posílá notifikace přes portál `org.freedesktop.portal.Notification` (test s falešným portálem; běh
      v sandboxu v T-268 / T-270), ostatní kanály přímo `org.freedesktop.Notifications`
- [ ] Tmds.DBus.Protocol přes centrální `PackageVersion` sladěnou s Avalonií (kontrola podle T-254)
- [ ] Jednotkové testy zprávy a signálů; ruční kontrola na referenčních plochách → přesunuto do T-270
- [ ] `docs/architecture.md` (řádek Notifikace pro Linux) aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Flatpak: přímé rozhraní, nebo portál? Stejná cesta i mimo sandbox?~~ → Flatpak portál
   `org.freedesktop.portal.Notification`, AppImage / deb / rpm / AUR / `.tar.gz` přímo `org.freedesktop.Notifications`
   (rozhodnuto 2026-11-29).
2. ~~Text při chybějícím notifikačním démonu~~ → text navrhne ui-dev, uživatel ho schválí při implementaci (rozhodnuto
   2026-11-29; poznámka pro implementaci, ne blokující otázka).
3. ~~Tlačítko „Otevřít nastavení oznámení“ na Linuxu~~ → skrýt (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
