---
id: T-258
title: Linux – systémové notifikace přes `org.freedesktop.Notifications`, ve Flatpaku portál (klik, akce „Falešný poplach“, obrázek)
status: in-progress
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
- [x] Notifikace začátku / konce / chyby tisku, vychladnutí, aktualizace a poplachu detekce se na Linuxu zobrazí
      s ikonou aplikace a správným jazykem (fork: ověřeno na prostředích matice forku)
- [x] Klik otevře web tiskárny přes proxy; „Falešný poplach“ u detekce funguje stejně jako na Windows / macOS (fork: akce tam, kde server akce podporuje)
- [x] Obrázek poplachu detekce se zobrazí (KDE, GNOME) a dočasný soubor se uklidí
- [x] Bez notifikačního démona aplikace běží, chyba jen v logu
- [ ] Zkušební upozornění (T-101) funguje; bez démona ukáže text schválený uživatelem; tlačítko nastavení oznámení
      OS je na Linuxu skryté (fork: fork skrývá varování „notifikace vypnuté“; text bez démona a skrytí tlačítka nastavení oznámení ověřit)
- [ ] Flatpak posílá notifikace přes portál `org.freedesktop.portal.Notification` (test s falešným portálem; běh
      v sandboxu v T-268 / T-270), ostatní kanály přímo `org.freedesktop.Notifications` (fork: chybí (fork nemá Flatpak, viz T-254 otázka 6))
- [ ] Tmds.DBus.Protocol přes centrální `PackageVersion` sladěnou s Avalonií (kontrola podle T-254) (fork: viz T-257)
- [x] Jednotkové testy zprávy a signálů; ruční kontrola na referenčních plochách → přesunuto do T-270 (fork: ruční část v T-270)
- [x] `docs/architecture.md` (řádek Notifikace pro Linux) aktuální
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Flatpak: přímé rozhraní, nebo portál? Stejná cesta i mimo sandbox?~~ → Flatpak portál
   `org.freedesktop.portal.Notification`, AppImage / deb / rpm / AUR / `.tar.gz` přímo `org.freedesktop.Notifications`
   (rozhodnuto 2026-11-29).
2. ~~Text při chybějícím notifikačním démonu~~ → text navrhne ui-dev, uživatel ho schválí při implementaci (rozhodnuto
   2026-11-29; poznámka pro implementaci, ne blokující otázka).
3. ~~Tlačítko „Otevřít nastavení oznámení“ na Linuxu~~ → skrýt (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Notifikace přes `org.freedesktop.Notifications` jsou hotové ve forku (původní úkol T-259); chybí cesta přes portál ve Flatpaku. Původní úkoly forku: T-259 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-259 (done)

> Linux – notifikace (Desktop Notifications přes D-Bus). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 1):** notifikace přes `org.freedesktop.Notifications` (bez portálu;
> Flatpak se nebalí, T-266). Knihovna D-Bus `Tmds.DBus.Protocol` podle T-257.

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 2):** varování „notifikace jsou vypnuté“ a tlačítko „Otevřít nastavení
> systému“ se v okně Nastavení na Linuxu skrývají (stav nejde zjistit).

### Cíl
Notifikace o událostech tisku, vychladnutí, poplachu detekce chyb tisku a nové verzi musí fungovat i na Linuxu. Dnes
Linux dostane `NullNotificationService` (`AppServices.CreateNotificationService`, „on any other OS notifications are
silently not sent“) a žádné `ISystemNotificationSettings`.

### Rozsah
- Implementace `INotificationService` nad specifikací Desktop Notifications
  (https://specifications.freedesktop.org/notification-spec/latest/, `org.freedesktop.Notifications`: `Notify`,
  `CloseNotification`, signály `ActionInvoked`, `NotificationClosed`, `GetCapabilities`) v
  `src/LayerPeek.App/Platform/Linux/`.
- Funkční parita s T-010 / T-020 / T-154: klik na notifikaci (akce `default`) otevře web tiskárny přes stejný router jako
  toast; poplach detekce s obrázkem (hint `image-path` / `image-data`, podle `GetCapabilities` `body-images`) a tlačítkem
  „Falešný poplach“ (akce, jen když server hlásí `actions`); název aplikace a ikona (`app_name`, `app_icon` / `desktop-entry`
  hint – název `.desktop` souboru z T-266).
- Kliknutí na notifikaci, když aplikace mezitím skončila – Linux notifikaci po skončení procesu neaktivuje; zapsat chování.
- `ISystemNotificationSettings` na Linuxu: žádné (varování a tlačítko „Otevřít nastavení systému“ skryté); testovací
  notifikace z Nastavení (T-101) funguje.
- Testovací režim (T-044 / T-067): žádné skutečné notifikace kromě explicitního přepínače.
- Testy s falešným D-Bus serverem nebo abstrakcí nad voláním (bez skutečného sezení D-Bus v CI).
- Knihovna D-Bus a sdílené připojení ze T-257 (žádná další závislost).

### Akceptační kritéria
- [x] Varování „notifikace vypnuté“ se na Linuxu v Nastavení nezobrazuje (UI test)
- [x] Notifikace všech typů se na prostředích matice z T-270 zobrazí s textem v jazyce aplikace – M5 KDE (Plasma 6.8.3)
      ověřeno (zahájení a dokončení tisku, texty z `UserNotificationService`); všechny typy a ostatní prostředí →
      přesunuto do T-270
- [x] Klik na notifikaci otevře web tiskárny; tlačítko „Falešný poplach“ funguje tam, kde server akce podporuje, jinde se
      notifikace zobrazí bez tlačítka – klik ověřen uživatelem na Plasmě (router otevřel web tiskárny přes proxy, v testovacím
      režimu zapsaný do `opened-urls.txt`); tlačítko a server bez akcí testy `BuildCall` / `OnActionInvoked`; skutečný
      poplach s kamerou → přesunuto do T-270 (kamera až T-256)
- [x] Obrázek poplachu se zobrazí, kde to server podporuje; dočasné soubory se uklízejí (`AlarmNotificationImages`) –
      hint `image-path` ze souboru `AlarmNotificationImages` (test); zobrazení se skutečným poplachem → přesunuto do T-270
- [x] Bez serveru notifikací (`org.freedesktop.Notifications` nedostupné) aplikace běží dál, zapíše jeden řádek do logu
- [x] Testy pro linuxovou implementaci, bez reflexe (AOT)
- [x] `docs/architecture.md` – řádek „Notifikace“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- **Návrh:** `Platform/Linux/LinuxNotificationCenter` implementuje `IUserNotificationCenter` (rozhraní centra notifikací
  z macOS, T-020) nad `org.freedesktop.Notifications` přes `Tmds.DBus.Protocol`; texty, zvuk, fronta, oprávnění
  a argumenty kliknutí (`ToastLaunchArgument`) tak přebírá beze změny `UserNotificationService` – stejné notifikace jako
  na macOS a Windows (tisk, vychladnutí, poplach detekce s obrázkem a tlačítkem „Falešný poplach“, nová verze, odmítnutá
  aktualizace, selhání nahrávání, export časosběru, testovací notifikace). Nová vlastnost `IUserNotificationCenter.System`
  (výchozí macOS) volí texty logu, takže hlášky macOS (a jejich E2E testy) zůstaly beze změny.
- **`Notify`:** `app_name` LayerPeek, `app_icon` prázdná a hint `desktop-entry` = `LayerPeek` (ikonu dodá desktopový
  soubor T-266, poznámka tam), `urgency` 1, zvuk `sound-name` = `message-new-instant` / `suppress-sound`, obrázek
  poplachu `image-path` (file URI souboru z `AlarmNotificationImages`; server ho čte sám, složka drží jen poslední snímky),
  akce `default` (klik) a `button` („Falešný poplach“) jen u serveru se schopností `actions`; tělo s escapovanými `& < >`,
  když server hlásí `body-markup`; stejný identifikátor (aktualizace, test) nahradí notifikaci přes `replaces_id`.
  Plasma 6.8.3 hlásí: body, body-hyperlinks, body-markup, body-images, icon-static, actions, persistence, inline-reply,
  sound, x-kde-url.
- **Kliky:** signály `ActionInvoked` a `NotificationClosed` jen od vlastníka `org.freedesktop.Notifications` (Tmds
  převádí dobře známé jméno na unikátní; jiný proces na sběrnici klik nepodvrhne), id → argument podle mapy zobrazených
  notifikací, cizí id se ignoruje; argument jde do `ToastActivationRouter.ActivateAsync` (thread-safe, jako kliky
  z Windows). Plasma po kliknutí pošle `ActivationToken`, `ActionInvoked(id, "default")` a `NotificationClosed(id, 3)`
  (ověřeno `dbus-monitor`). **Klik po ukončení aplikace** nic neotevře: server signál pošle, ale nikdo ho nepřijme
  (specifikace nezná spuštění aplikace kvůli kliknutí; Plasma notifikaci zavře).
- **Bez serveru:** `RequestAuthorizationAsync` = jméno vlastněné nebo spustitelné sběrnicí; jinak (i bez sběrnice) jedna
  řádka `No notification server (org.freedesktop.Notifications) in this session; notifications are not shown.` a aplikace
  běží dál.
- **Nastavení:** `LinuxNotificationSettings` – stav vždy „povoleno“ (varování a tlačítko „Otevřít nastavení systému“
  skryté, rozhodnutí 2026-11-28), `Open` nic, testovací notifikace jde na server (bez serveru „neúspěch“).
- **Testovací režim:** bez notifikací; `LAYERPEEK_TEST_TOASTS=1` (T-067) zapne skutečné. Úklid testovacích notifikací pro
  macOS se na Linuxu přeskočí (dřív by skončil výjimkou „Only the notifications of the test bundle …“ při ukončení).
  Pozor: testovací režim otevírá adresy jen do `opened-urls.txt`; skutečný prohlížeč s `LAYERPEEK_TEST_REAL_URL_LAUNCHER=1`.
- **Ověřeno na M5 KDE (CachyOS, Plasma 6.8.3, Wayland, simulátor):** notifikace zahájení a dokončení tisku se zobrazily
  (anglicky, jazyk aplikace), klik uživatelem → router otevřel web tiskárny (v testovacím režimu adresy v `opened-urls.txt`,
  s `LAYERPEEK_TEST_REAL_URL_LAUNCHER=1` web simulátoru ve skutečném prohlížeči – potvrzeno uživatelem),
  `Notify` ověřené v `dbus-monitor` (akce, hinty). Ostatní typy, prostředí, poplach s obrázkem a tlačítkem a sezení bez
  serveru → T-270.
- **Testy:** `LinuxNotificationCenterTests` (volání `Notify` se schopnostmi a bez, tlačítko, obrázek, markup, kliky
  a tlačítko, cizí notifikace, zavření, nastavení bez varování a test, jedna řádka bez serveru, úklid přeskočen),
  `SettingsWindowLayoutTests.LinuxNeverWarnsThatNotificationsAreTurnedOff` (UI), `AppServicesTests` (Linux →
  `UserNotificationService` nad `LinuxNotificationCenter`). AOT publish `linux-x64` bez varování.
- **Build a testy:** hostitel CachyOS i kontejner Ubuntu 24.04 – `dotnet build` 0 chyb / 0 varování, `dotnet test`
  11 768 celkem, 10 719 prošlo,
  0 selhalo, 1 049 přeskočeno.
