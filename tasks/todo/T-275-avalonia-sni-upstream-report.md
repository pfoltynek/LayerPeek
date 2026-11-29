---
id: T-275
title: Linux – nahlásit upstream chyby StatusNotifierItem v Avalonii 12.1.6 (proměnlivé Id, premultiplikovaná ikona)
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-256]
---

## Cíl
Při ověření T-256 (2026-11-29, KDE Plasma 6.8.3 na CachyOS, Avalonia 12.1.6, `Avalonia.FreeDesktop/DBusTrayIconImpl.cs`)
se našly dvě chyby exportu ikony přes D-Bus StatusNotifierItem. Podle T-256 se v Avalonii neopravují vlastním kódem,
jen se nahlásí upstream (https://github.com/AvaloniaUI/Avalonia/issues) a sleduje se jejich oprava.

1. **`Id` a `Title` = text tooltipu.** `StatusNotifierItemDbusObj.SetTitleAndTooltip` nastaví `Id`, `Title` i kategorii
   na text tooltipu; vlastnost `ToolTip` zůstává prázdná. LayerPeek mění tooltip se stavem tiskáren, takže se mění i `Id`.
   Specifikace chce `Id` jako stálý název aplikace (https://www.freedesktop.org/wiki/Specifications/StatusNotifierItem/StatusNotifierItem/);
   Plasma si podle něj pamatuje nastavení položky v oznamovací oblasti („Vždy zobrazit“ / „Skrýt“), takže se nastavení
   uživatele pro LayerPeek neudrží. Ověřeno: `busctl --user get-property <jméno> /StatusNotifierItem
   org.kde.StatusNotifierItem Id` vrací např. `"[E2E] Core One: Printing – 0%\nMK4S: Ready"`.
2. **Premultiplikované pixely ikony.** `X11IconData` kopíruje pixely s `AlphaFormat.Premul` a `DBusTrayIconImpl.SetIcon`
   je posílá jako `IconPixmap` (ARGB32, které hostitelé čtou bez premultiplikace, Plasma jako `QImage::Format_ARGB32`).
   Ve 32px ikoně LayerPeek má 392 poloprůhledných pixelů a žádný z nich nemá barevnou složku vyšší než alfu, tedy data
   jsou premultiplikovaná; vyhlazené hrany ikony jsou v panelu tmavší, než mají být.

## Rozsah
- Ověřit obě chyby na aktuální Avalonii (nejnovější 12.x) a vyhledat existující issue.
- **Až po souhlasu uživatele** založit issue (případně jedno společné) s krokem k reprodukci (minimální aplikace s
  `TrayIcon` a měnícím se `ToolTipText`; výpis `busctl` výše) a odkazem na zdroj.
- Odkaz na issue zapsat sem a do `docs/architecture.md` (odstavec Linux, Tray). Aktualizace Avalonie jen kvůli opravě
  je samostatné rozhodnutí uživatele (rozhodnutí 2026-11-28: Avalonia se zatím neaktualizuje).

## Akceptační kritéria
- [ ] Obě chyby ověřené na nejnovější Avalonii 12.x, výsledek zapsaný
- [ ] Issue upstream založené (nebo nalezené existující) po souhlasu uživatele, odkazy zapsané
- [ ] `docs/architecture.md` odkazuje na issue

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
