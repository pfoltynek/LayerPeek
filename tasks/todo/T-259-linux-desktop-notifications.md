---
id: T-259
title: Linux – notifikace (Desktop Notifications přes D-Bus)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-258]
---

> **Rozhodnutí uživatele 2026-11-28 (T-259 otázka 1):** notifikace přes `org.freedesktop.Notifications` (bez portálu;
> Flatpak se nebalí, T-265). Knihovna D-Bus `Tmds.DBus.Protocol` podle T-258.

> **Rozhodnutí uživatele 2026-11-28 (T-259 otázka 2):** varování „notifikace jsou vypnuté“ a tlačítko „Otevřít nastavení
> systému“ se v okně Nastavení na Linuxu skrývají (stav nejde zjistit).

## Cíl
Notifikace o událostech tisku, vychladnutí, poplachu detekce chyb tisku a nové verzi musí fungovat i na Linuxu. Dnes
Linux dostane `NullNotificationService` (`AppServices.CreateNotificationService`, „on any other OS notifications are
silently not sent“) a žádné `ISystemNotificationSettings`.

## Rozsah
- Implementace `INotificationService` nad specifikací Desktop Notifications
  (https://specifications.freedesktop.org/notification-spec/latest/, `org.freedesktop.Notifications`: `Notify`,
  `CloseNotification`, signály `ActionInvoked`, `NotificationClosed`, `GetCapabilities`) v
  `src/LayerPeek.App/Platform/Linux/`.
- Funkční parita s T-010 / T-020 / T-154: klik na notifikaci (akce `default`) otevře web tiskárny přes stejný router jako
  toast; poplach detekce s obrázkem (hint `image-path` / `image-data`, podle `GetCapabilities` `body-images`) a tlačítkem
  „Falešný poplach“ (akce, jen když server hlásí `actions`); název aplikace a ikona (`app_name`, `app_icon` / `desktop-entry`
  hint – název `.desktop` souboru z T-265).
- Kliknutí na notifikaci, když aplikace mezitím skončila – Linux notifikaci po skončení procesu neaktivuje; zapsat chování.
- `ISystemNotificationSettings` na Linuxu: žádné (varování a tlačítko „Otevřít nastavení systému“ skryté); testovací
  notifikace z Nastavení (T-101) funguje.
- Testovací režim (T-044 / T-067): žádné skutečné notifikace kromě explicitního přepínače.
- Testy s falešným D-Bus serverem nebo abstrakcí nad voláním (bez skutečného sezení D-Bus v CI).
- Knihovna D-Bus a sdílené připojení ze T-258 (žádná další závislost).

## Akceptační kritéria
- [ ] Varování „notifikace vypnuté“ se na Linuxu v Nastavení nezobrazuje (UI test)
- [ ] Notifikace všech typů se na prostředích matice z T-270 zobrazí s textem v jazyce aplikace
- [ ] Klik na notifikaci otevře web tiskárny; tlačítko „Falešný poplach“ funguje tam, kde server akce podporuje, jinde se
      notifikace zobrazí bez tlačítka
- [ ] Obrázek poplachu se zobrazí, kde to server podporuje; dočasné soubory se uklízejí (`AlarmNotificationImages`)
- [ ] Bez serveru notifikací (`org.freedesktop.Notifications` nedostupné) aplikace běží dál, zapíše jeden řádek do logu
- [ ] Testy pro linuxovou implementaci, bez reflexe (AOT)
- [ ] `docs/architecture.md` – řádek „Notifikace“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
