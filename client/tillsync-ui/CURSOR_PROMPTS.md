# Cursor prompts: build the TillSync UI step by step

Run these in order, one per Cursor chat (Agent mode). For every screen prompt, also drag the screen's PNG from `design/tillsync-ui/screens/` into the chat, so Cursor sees the target.

After each step: run the app, compare it with the PNG, then commit yourself before the next step.

---

## Step 1. Fonts and tokens

```
Read design/tillsync-ui/DESIGN_SPEC.md sections 2 and 5.

1. Copy the 5 TTF files from design/tillsync-ui/fonts/ to client/fonts/ and register them in client/pubspec.yaml as families "Inter" (400, 500, 600) and "SpaceGrotesk" (500, 600).
2. Create client/lib/theme/tillsync_tokens.dart with every colour, pill colour pair, module colour, text style, radius and spacing value from the spec, as const values in small classes (TsColors, TsText, TsRadius, TsSpace).
3. Update client/lib/theme/app_theme.dart so ThemeData uses these tokens (Inter as default font, surface colours, input decoration theme, no elevation, no shadows). The accent colour must be a parameter so it can come from settings later.
Do not touch any screen yet. Run flutter analyze.
```

## Step 2. Widget kit

```
Read design/tillsync-ui/DESIGN_SPEC.md section 3. Look at design/tillsync-ui/screens/desktop/Launcher.png, Orders.png and Products.png, and read their HTML twins for exact values.

Create the widget kit in client/lib/presentation/shared_widgets/ui/, one file per widget: TillWallpaper (CustomPainter using the SVG paths from Launcher.html), GlassPanel, TillMenuBar, AppTile, TillDock, AppWindow, SideNav, TillButton, TillChip, SegmentedTabs, StatusPill, KpiCard, TillCard, DataTableCard, TillTextField, TillDropdown, TillCheckbox, QtyStepper, TabletShell. Plus a ui.dart barrel export.

Use only tillsync_tokens.dart. Add lucide_icons for icons. GlassPanel takes a blur flag: on for Windows, off on Android.
Then create client/lib/presentation/dev/ui_kit_preview_screen.dart that shows every widget in its states, so I can check them. Do not change existing screens.
```

## Step 3. Desktop shell: lock screen, launcher, windows

```
Screens: design/tillsync-ui/screens/desktop/Main.png and Launcher.png (plus their HTML).

1. Add window_manager and make the Windows desktop app start fullscreen without the native title bar.
2. Restyle auth/login_screen.dart as the lock screen in Main.png. Keep the existing login and PIN logic exactly.
3. Create admin/launcher_screen.dart as in Launcher.png: wallpaper, TillMenuBar, greeting, AppTile grid, widgets column (today's sales, tables, kitchen queue, notifications from existing providers) and TillDock.
4. Replace the sidebar navigation in admin_shell.dart: tapping a tile opens that module inside AppWindow over the wallpaper; minimise or close returns to the launcher. Keep all existing admin screens reachable.
5. Drive the tiles from one list of modules (id, label, icon, colour, screen builder) so it can later read enabled modules from the license.
```

## Step 4. Desktop modules, one prompt per screen

Use this template for each row below. Do one screen per chat.

```
Restyle client/lib/presentation/<FILE> to match design/tillsync-ui/screens/desktop/<SCREEN>.png. Read <SCREEN>.html for exact values.
It opens inside AppWindow. Build it only from the ui kit and tokens.
Keep every existing feature, action, provider and API call of this screen. Wire real data instead of the sample data.
<EXTRA>
Run flutter analyze when done and list anything from the old screen you had to move.
```

| Order | SCREEN | FILE | EXTRA |
|---|---|---|---|
| 4.1 | OrderBooth | admin/order_booth_screen.dart and shared_widgets/menu_order_builder.dart | Keep the variant picker dialog. Cart panel is 340 px on the right. |
| 4.2 | Orders | admin/orders_screen.dart | Side nav filters map to the existing live/all/unpaid filters. Detail panel actions keep their current behaviour. |
| 4.3 | Tables | admin/halls_tables_screen.dart | 4 column grid. Free tables dashed, Occupied amber, Bill printed purple. |
| 4.4 | Products | admin/products_screen.dart | Edit form becomes the right drawer. Keep image upload size limit and variants. |
| 4.5 | Sales | admin/sales_screen.dart | Bars with fl_chart, styled flat as in the PNG. |
| 4.6 | DailyReport | admin/daily_report_screen.dart | Keep Print report through the existing print service. |
| 4.7 | Analytics | admin/analytics_screen.dart | Line and bar charts with fl_chart. |
| 4.8 | Staff | admin/staff_management_screen.dart | Keep fingerprint scan in/out and salary slip generation. |
| 4.9 | Users | admin/users_screen.dart | Add the "apps this user can open" checkboxes, saved per user. |
| 4.10 | Settings | admin/settings_screen.dart | Settings side nav. Branding section with ReceiptPreview. Other existing sections keep their fields in the same layout. |
| 4.11 | Modules | admin/settings_screen.dart (License and modules section) | Static for now: show modules from the module list with Active / Not in license / Coming soon. |

## Step 5. Waiter tablet

Same template, with `screens/waiter-tablet/` and TabletShell instead of AppWindow.

| Order | SCREEN | FILE | EXTRA |
|---|---|---|---|
| 5.1 | Tablet | waiter/waiter_shell.dart | Home with big tiles for the apps this user may open, plus open tables strip. No blur. |
| 5.2 | TabletOrder | waiter/waiter_menu_screen.dart | Touch sizes: steppers 36 px, buttons 52 to 56 px. |
| 5.3 | TabletOrders | waiter/waiter_orders_screen.dart | "Ready to serve" cards get the accent border and Mark served. |
| 5.4 | TabletTables | new waiter/waiter_tables_screen.dart | Tap a free table, confirm bar, then open TabletOrder for it. |

## Step 6. Kitchen display

```
Create client/lib/presentation/kitchen/kitchen_display_screen.dart matching design/tillsync-ui/screens/kitchen-display/Kitchen.png (read Kitchen.html).
Dark kdsBg background. Three columns New, Preparing, Ready from live orders over the existing WebSocket. Ticket header colour by state, red after 10 minutes. Buttons Start cooking, Mark ready, Bump update order status through the API.
Add a "kitchen" role that opens straight into this screen on a tablet. Use large touch targets and no blur.
```

## Later

- Rider app and customer app (`screens/rider-app`, `screens/customer-app`): new Flutter apps once the cloud relay exists. Same tokens and kit, copied into a shared package.
- Portal (`screens/portal-web`): React web app, separate repo.
