# Briefly — Flutter

A PDF-native legal reading workspace built with Flutter, matching the React Briefly app.
Matters, PDFs, excerpts, notes, ink and notebooks stay on the device in Hive; accounts,
contacts, sharing and AI answers are served by the **Briefly Express API from the
`liquidtt` repository** (SQLite by default, port `3002`).

## Run

### 1. Start the Briefly API

```powershell
cd C:\Users\madan\liquidtt
npm run dev:api
```

The API listens on <http://localhost:3002> and stores data in
`C:\Users\madan\liquidtt\data\liquidtt.sqlite`. Check it with
<http://localhost:3002/api/health>.

### 2. Build and serve the Flutter app

```powershell
cd C:\Users\madan\liquid_flutter
& "$env:USERPROFILE\flutter\bin\flutter.bat" build web --debug
python -m http.server 5566 --bind 127.0.0.1 --directory build\web
```

Open <http://127.0.0.1:5566>. The app talks to `http://127.0.0.1:3002`; use
`--dart-define=BRIEFLY_API_URL=https://your-api` to point a build somewhere else.

## Run on other devices

The API listens on all interfaces, so a phone or tablet on the same Wi-Fi can reach it at
`http://<computer-lan-ip>:3002`. Find the IPv4 address with `ipconfig`, allow Node/Python
through Windows Firewall, and pass the URL at build/run time:

```powershell
flutter run -d <device-id> --dart-define=BRIEFLY_API_URL=http://192.168.1.20:3002
```

| Target | Status | Notes |
| --- | --- | --- |
| Web in Chrome / Edge | Verified | Current build is served on port `5566`. |
| iPad / iPhone via web | Supported | Serve with `--bind 0.0.0.0`, then open `http://<lan-ip>:5566`. The API host is inferred from the page. |
| Windows desktop | Code-ready | Needs Visual Studio "Desktop development with C++"; this machine also needs Developer Mode for plugin symlinks. |
| macOS desktop | Code-ready | Build on a Mac with Xcode. Sandbox entitlements for network, file picking and exports are configured. |
| iPhone / iPad (native) | Code-ready | Build on a Mac with Xcode and a signing team. iOS 15+; local-network prompt is configured. |
| Android phone / tablet | Code-ready | Android SDK + accepted licenses required. The emulator defaults to `10.0.2.2`; a physical device needs the `--dart-define` URL above. |
| Linux desktop | Not supported | `pdfx` has no Linux PDF backend and the project has no Linux runner. |

Notes:
- Local HTTP is allowed for development (Android cleartext flag and an iOS/macOS ATS
  exception). Use HTTPS and remove those dev exceptions before distributing.
- Exported files are saved to the app Documents folder on iOS (visible in Files), Downloads
  on macOS/Windows, and browser downloads on web.
- The single-line workspace toolbar and infinite canvas use standard Flutter gestures, so
  they work with mouse, trackpad, touch and stylus (Apple Pencil / S Pen).

## Sign in

- **Demo account:** `demo@liquidtt.local` / `liquidtt123` (seeded in the API database by
  `liquidtt/scripts/seed-mysql-user.mjs`)
- **Register:** create any new account from the auth screen; it is written to the API
  database, so you can sign in from another browser.
- **Guest:** choose *Try the demo* or *Continue as guest*. Guest data stays on this device
  and server features (sharing, community, AI) are unavailable until you sign in.

Every account gets its own seeded sample matter the first time it is used. Use
**Settings → Reset workspace** to rebuild the sample data.

## Backend features used

| Feature | API |
| --- | --- |
| Sign in / register / session | `POST /api/auth/login`, `/api/auth/register`, `GET /api/auth/me` |
| Community | `GET/POST/DELETE /api/contacts` |
| Share a matter (PDFs + workspace package) | `POST /api/shares`, `GET /api/shares/pending`, `/api/shares/sent`, `/api/shares/:id`, `/api/shares/:id/opened` |
| Counsel answers (when `OPENAI_API_KEY` is set) | `GET /api/ai/status`, `POST /api/ai/chat` |
| Connection status | `GET /api/health` (also shown in Settings) |

Sharing sends the same kind of package the React app sends: the matter JSON plus base64
PDF bytes and excerpt thumbnails. The recipient opens it from **Shared with you** and gets
an independent copy tagged with their own account.

## What works

- Backend accounts (JWT sessions), guest mode, per-account libraries and session restore.
- Library with search, sorting, folders, matter cards, notebooks and statistics.
- PDF import, page rendering, page navigation, zoom/scroll and drag-to-clip excerpts.
- Workpad with draggable/resizable excerpt cards, sticky notes, links, pen/highlighter/
  eraser ink, undo, pan/zoom and jump-back-to-source.
- Notebooks with ruled/grid/dotted/Cornell paper, pens, highlighters, shapes, sticky
  notes, multiple pages, undo/redo, autosave and PNG export.
- Share a matter with a registered colleague through the API, with sent/opened tracking.
- PDF/TXT case-brief export, dark mode, command palette (`Ctrl/⌘ + K`), keyboard shortcuts
  and responsive desktop/tablet/mobile layouts.
- Counsel chat answers from the server when an OpenAI key is configured, and from the
  local document index otherwise.

## Verify

```powershell
& "$env:USERPROFILE\flutter\bin\flutter.bat" analyze
& "$env:USERPROFILE\flutter\bin\flutter.bat" build web --debug
```

> PDF rendering uses a locally vendored copy of pdf.js in `web/pdfjs/`, so reading,
> clipping and export keep working without a PDF service.
