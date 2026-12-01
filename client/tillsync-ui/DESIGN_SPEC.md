# TillSync UI: design spec for Flutter

This folder is the source of truth for the new TillSync look. Every screen exists twice:

- `screens/<app>/<Screen>.png`: what it must look like (match this).
- `screens/<app>/<Screen>.html`: the same screen as plain HTML. Open it to read exact sizes, colours, paddings and text. Every value in the HTML is a real design value.

Sample data in the screens (Jugnoo Sajji, prices, staff names) is for layout only. Real data comes from the existing providers and API.

## 1. Look and feel in one paragraph

A "desktop OS" style POS. After login, the counter PC shows a full-screen wallpaper (flat night hills and a moon) with a frosted menu bar at the top, app icons for each module in a grid, widgets on the right and a dock at the bottom. Opening a module shows it as a rounded light window floating over the wallpaper. Tablets and phones use the same wallpaper as a header with light content panels. The kitchen display is dark and high contrast. Flat colours only: no gradients, no drop shadows.

## 2. Design tokens

Put these in `lib/theme/tillsync_tokens.dart` as constants. Never hardcode a colour or size in a screen.

### Colours

| Token | Value | Use |
|---|---|---|
| `wallBase` | `#0F2A2E` | wallpaper sky, app background |
| `wallHill1` | `#163F42` | back hills |
| `wallHill2` | `#11342F` | middle hills |
| `wallHill3` | `#0A221F` | front hills |
| `wallMoon` | `#F2D7A6` at 85% opacity | moon |
| `accent` | `#F2A541` | primary buttons, selection, brand (per client, from license) |
| `onAccent` | `#2A1A00` | text and icons on accent |
| `surface` | `#F7F5F0` | window and panel background |
| `surfaceRaised` | `#FFFFFF` | cards, tables, inputs, right panels |
| `titleBar` | `#EFECE4` | window title bar |
| `segmentBg` | `#E9E5DB` | segmented control track, selected side nav item |
| `border` | `#E2DED4` | panel dividers, chips |
| `borderCard` | `#E7E3DA` | card borders |
| `borderInput` | `#D9D4C8` | inputs and secondary buttons |
| `divider` | `#F1EEE6` | table row lines |
| `selectedRow` | `#FFF7EA` | selected table row or list item |
| `selectedBorder` | `#F0CB8E` | selected card border |
| `textPrimary` | `#1F1F1C` | main text, dark buttons |
| `textBody` | `#3D3A33` | labels, nav items |
| `textSecondary` | `#55524A` | secondary text, KPI labels |
| `textMuted` | `#6A665C` | hints, counts |
| `danger` | `#9B2C1A` | destructive text buttons |
| `kdsBg` | `#0E1B1D` | kitchen display background |
| `glassFill` | `rgba(8,24,26,0.55)` | frosted panels on wallpaper |
| `glassBorder` | `rgba(255,255,255,0.14 to 0.18)` | frosted panel border |
| `glassText2` | `rgba(255,255,255,0.75)` | secondary text on wallpaper |

Status pills (background / text):

| Pill | Background | Text | Used for |
|---|---|---|---|
| green | `#DDEFE4` | `#165236` | Paid, Complete, Free, Available, Active, Online |
| blue | `#DCE8F7` | `#163F75` | Open, Preparing |
| amber | `#FBE7CC` | `#7A4300` | Unpaid, Occupied, Not in license |
| purple | `#E7E0FA` | `#3E2A87` | Bill printed |
| red | `#F8D9D2` | `#7A2414` | Cancelled, Absent, Failed |
| gray | `#ECE9E2` | `#4A4740` | Unavailable, Checked out, Included |

Module icon colours (launcher tiles, window title icon):

| Module | Colour | Module | Colour |
|---|---|---|---|
| Order booth | `accent` (icon `onAccent`) | Tables | `#8A5A2B` |
| Menu | `#2F6FDB` | Kitchen | `#C2410C` |
| Products | `#0F7A5E` | Staff | `#4361D8` |
| Orders | `#6D4AE0` | Users | `#475569` |
| Sales | `#C23B5E` | Settings | `#4B5563` |
| Daily report | `#2E6E96` | Rider | `#0E7490` |
| Analytics | `#17807A` | | |

### Typography

Bundle the fonts in `fonts/` as assets (the POS is offline, never load fonts from the internet).

- **Inter** 400, 500, 600: all UI text.
- **Space Grotesk** 500, 600: headings, big numbers, clock, table numbers, totals.

| Style | Font | Size / weight | Use |
|---|---|---|---|
| `clock` | Space Grotesk | 112 / 500, letter spacing -3% | lock screen clock |
| `display` | Space Grotesk | 34 / 600 | launcher greeting |
| `h1` | Space Grotesk | 22 to 26 / 600 | screen titles, KPI values (26) |
| `h2` | Space Grotesk | 18 to 20 / 600 | panel titles, order numbers |
| `h3` | Space Grotesk | 15 to 16 / 600 | card titles, window title |
| `body` | Inter | 14 / 400 | default text, table cells |
| `bodyStrong` | Inter | 14 / 600 | buttons, emphasised values |
| `label` | Inter | 13 / 500 | form labels, chips, KPI labels |
| `caption` | Inter | 12 / 400 to 600 | sub lines, pills, table headers (12/600 uppercase) |

### Radius, spacing, sizes

- Radius: inputs and buttons 10, chips and pills 999, cards 16, windows 18, panels on tablet 22, launcher tiles 22, dock items 14, phone frame 44 (frame only, not needed in app).
- Spacing scale: 4, 6, 8, 10, 12, 14, 16, 18, 20, 24, 28, 32. Card padding 18. Window content padding 20 x 24.
- Controls: button height 40 (primary actions 46 to 56), input height 40, chip padding 7 x 14, table cell padding 11 x 12, touch targets at least 44 on tablets.
- Desktop window: 64 px from left and right edges, 60 px from top, height fills to 28 px from bottom, title bar 48 high.
- Launcher tile: 84 x 84, icon 38, label 13/500 white, grid of 6 columns, row gap 34.
- Dock: tiles 52 x 52, frosted pill container, 22 px from bottom, centred.
- Menu bar: 40 high, frosted, full width.

## 3. Widget kit (build these first)

Put them in `lib/presentation/shared_widgets/ui/`. Every screen must be built from these.

| Widget | What it is |
|---|---|
| `TillWallpaper` | CustomPainter: base colour, moon circle, 3 flat hill polygons. Paths are in any desktop HTML file's first `<svg>` (viewBox 1440 x 900). Scales with `BoxFit.cover`. |
| `GlassPanel` | Frosted container on the wallpaper: `glassFill`, 1 px `glassBorder`, radius 20, optional `BackdropFilter` blur 20. Blur is on by default on desktop and off on Android tablets (use plain fill) for performance. |
| `TillMenuBar` | Top 40 px frosted bar: left = brand mark + screen name + restaurant name, right = host status, user, date and time. |
| `AppTile` | Launcher icon: coloured 84 px rounded square, line icon, label under it. Hover lifts 3 px on desktop. A dashed variant for modules not in the license ("add on"). |
| `TillDock` | Bottom dock with pinned apps and a lock button. |
| `AppWindow` | Light rounded window over the wallpaper with a 48 px title bar (module icon, title, minimise, maximise, close). Minimise and close return to the launcher. Child = window body. |
| `SideNav` | 190 to 220 px left list inside a window: items with optional count, selected item uses `segmentBg`. |
| `TillButton` | Variants: `primary` (accent), `secondary` (white with `borderInput`), `dark` (`textPrimary` fill), `danger` (secondary with `danger` text). Optional leading icon. |
| `TillChip` | Filter chip, selected = dark fill with white text. |
| `SegmentedTabs` | Pill track (`segmentBg`) with a white selected segment. |
| `StatusPill` | The six pill colours above. Never wraps. |
| `KpiCard` | Card with label, big value and an optional sub line (green sub line for positive change). |
| `TillCard` | White card, border `borderCard`, radius 16, padding 18. |
| `DataTableCard` | White card holding a table: uppercase 12/600 headers, 14 px rows, `divider` lines, selected row `selectedRow`. Cells never wrap; secondary info goes on a second 12 px line inside the same cell. |
| `TillTextField`, `TillDropdown`, `TillCheckbox` | 40 px inputs with `borderInput`, radius 10, label above (13/500). |
| `QtyStepper` | minus, count, plus (28 px on desktop, 36 px on tablet). |
| `ReceiptPreview` | 80 mm thermal receipt look (monospace) used in Settings. |
| `TabletShell` | Tablet frame: wallpaper, 64 px top bar (home button, title, user pill, connection pill) and a light panel with radius 22. |

Icons: line icons, 1.8 stroke. Use the `lucide_icons` package (or the SVG paths in the HTML files). Stick to one set.

## 4. Screen inventory and where each goes in the repo

Folder per app in `screens/`. Existing Flutter files are under `client/lib/presentation/`.

### Counter desktop (`screens/desktop`, 1440 x 900)

| Screen | File to create or replace | Notes |
|---|---|---|
| Main (lock screen login) | `auth/login_screen.dart` | Clock, staff avatars, 4 digit PIN pad, host and printer status pills. Keep current auth logic. |
| Launcher | new `admin/launcher_screen.dart`, replaces `admin_shell.dart` + `admin_sidebar.dart` navigation | Tiles come from the module registry (only enabled modules). Widgets: today's sales, tables, kitchen queue, notifications. |
| OrderBooth | `admin/order_booth_screen.dart` + `shared_widgets/menu_order_builder.dart` | Dine in / Takeaway / Delivery segments, search, category chips, 4 column product grid, cart panel 340 px. Keep the existing variant picker dialog and order logic. |
| Orders | `admin/orders_screen.dart` | Side nav filters, table, order detail panel with Mark paid, Reprint bill, Reprint kitchen, Edit, Cancel. |
| Products | `admin/products_screen.dart` | Category side nav, table, edit drawer (image, name, category, price, variants, track quantity, available). |
| Tables | `admin/halls_tables_screen.dart` | Hall side nav, 4 column table grid (Free dashed, Occupied amber, Bill printed purple), selected table panel. |
| Sales | `admin/sales_screen.dart` | Range chips + date stepper, 4 KPIs, revenue bars, by source and by type. Use `fl_chart` for bars. |
| DailyReport | `admin/daily_report_screen.dart` | Day stepper, 5 KPIs (last one dark), items sold table, payments, staff on shift, Print report. |
| Analytics | `admin/analytics_screen.dart` | Period chips, 4 KPIs, revenue line (`fl_chart`), top selling bars, orders by hour, order mix bar. |
| Staff | `admin/staff_management_screen.dart` | Directory / Attendance / Salary slips tabs, staff list with status, profile header with Scan in/out, KPIs, attendance log, salary slip card. |
| Users | `admin/users_screen.dart` | Users table, edit drawer with role, PIN and allowed apps checkboxes. |
| Settings | `admin/settings_screen.dart` | Settings side nav. Branding form + live receipt preview. Other sections (currency/tax/service, printer, network and pairing, backup) reuse the same layout with their existing fields. |
| Modules | new section in `settings_screen.dart` ("License and modules") | Dark license card + module cards (active, not in license, coming soon). |

### Waiter tablet (`screens/waiter-tablet`, 1194 x 834)

| Screen | File | Notes |
|---|---|---|
| Tablet (home) | `waiter/waiter_shell.dart` | Big 120 px tiles for allowed apps only, open tables strip. |
| TabletOrder | `waiter/waiter_menu_screen.dart` | Category rail, 3 column product grid, cart panel with table and guests, Submit order to kitchen. |
| TabletOrders | `waiter/waiter_orders_screen.dart` | Open / Today chips, 2 column order cards, "Ready to serve" highlighted with accent border and Mark served. |
| TabletTables | new `waiter/waiter_tables_screen.dart` | Hall chips, 6 column table grid, confirm bar to start an order. |

### Kitchen display (`screens/kitchen-display`, 1440 x 900)

| Screen | File | Notes |
|---|---|---|
| Kitchen | new `kitchen/kitchen_display_screen.dart` | Dark. Columns New / Preparing / Ready. Ticket header colour by state, red when over 10 minutes. Big buttons: Start cooking, Mark ready, Bump. Station chips. |

### Rider app and customer app (`screens/rider-app`, `screens/customer-app`, 390 x 844)

New Flutter apps for the online modules. Build later, after the cloud relay exists. Same tokens and kit.

### Portal (`screens/portal-web`)

TillSync Control is a separate web app (React), not Flutter. Reference only.

## 5. Behaviour notes

- Window chrome: run the desktop app fullscreen without the Windows title bar (`window_manager`). Our own menu bar and windows replace it.
- Launcher tiles and Users "apps this user can open" both come from the same module registry plus the user's role.
- Accent colour and restaurant name and logo come from settings or the license, not from constants. The rest of the palette is fixed.
- Text must never wrap inside pills, buttons or table cells. If space is short, move the secondary value to a 12 px second line.
- Laptop screens (1366 x 768): window insets shrink to 24, launcher grid reflows to 5 columns, tables scroll horizontally inside their card. Do not scale text down.
- Tablets: no blur, touch targets at least 44 px.
