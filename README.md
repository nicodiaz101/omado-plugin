# OmaDo-plugin

> Official bar-widget plugin for the **Omarchy** desktop shell, integrating with the **OmaDo v3** task daemon via D-Bus.

Displays your daily tasks (*My Day*), read-only calendar events synced via the OmaDo P2P mesh, natural-language quick add, overdue task management, one-time setup/repair, and signed release update prompts directly in the top bar.

> [!NOTE]
> Weather forecasts live exclusively inside the OmaDo desktop app (`omado`). This plugin contains zero weather logic or background polling.

---

## Features

- **Thin D-Bus Client + Verified Helper**: QML/JS bar widget talking to `io.omarchy.OmaDo` over the session bus, plus `bin/omado-helper` for one-time setup, starting `omado.service`, optional LAN `ufw` rules (`47831/tcp`, `5353/udp`), and Ed25519 + SHA-256 verified updates (`pubkey/omado-release.pub`).
- **One-Time Setup / Upgrade / Repair Screen**: Automatically shows `✓ Setup` (or `✓ Off` when `omado.service` is stopped) with a single-click action button, spinner feedback, silent handling of polkit cancellation (`exitCode == 126`), and a `Report on GitHub` link on errors.
- **Update Banner**: Reacts to `UpdateStateChanged`, displays `✓ N ↑` in the bar, and shows a compact `Update` banner inside the panel.
- **v3 Tasks & Calendar Events**:
  - Displays v3 task fields (`dueAt`, `dueHasTime`, `nextReminderAt`, `snoozedUntil`).
  - Displays read-only `TODAY'S EVENTS` from `GetCalendarEventsForToday` (`textFormat: Text.PlainText`, validated `#RRGGBB` accent colors and `https://` meeting links).
- **Clipboard-Safe Quick Add**: Natural-language task creation without reading `QClipboard` or triggering Wayland clipboard offers.
- **10-Second Grace Period & Inline Delete**: Circular checkboxes with 10s undo countdown and inline non-blocking delete confirmation.
- **Live Multilingual Support**: Uses Omarchy's native `Commons.Translations` (`en`, `es`, `es-MX`).

---

## Installation

```bash
omarchy plugin add https://github.com/nicodiaz101/omado-plugin.git --enable
```

If OmaDo v3 is not installed yet, click the widget in the bar and press **Set up OmaDo**.

---

## Architecture & File Structure

```text
omado-plugin/
├── manifest.json            # Omarchy plugin contract (ID: omado.panel, version 3.0.0)
├── BarWidget.qml            # Top bar widget (Setup/Off/Update/Count states, D-Bus listeners)
├── Panel.qml                # Keyboard panel (Setup/Repair view, Update banner, Tasks, Events)
├── Model.js                 # D-Bus helpers, strict sanitization, countdown & formatting
├── bin/omado-helper         # Verified setup/update/daemon/ufw/issue-url helper
├── pubkey/omado-release.pub # Ed25519 public key for SHA256SUMS.sig verification
├── i18n/                    # Flat JSON translation catalogs (en, es, es-MX)
├── LICENSE                  # GPL-3.0-or-later
└── README.md
```

---

## License

This project is licensed under the GNU General Public License v3.0 (GPLv3). See the [LICENSE](LICENSE) file for details.
