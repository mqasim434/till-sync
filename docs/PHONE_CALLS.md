# Phone calls on the counter PC

Calls to the restaurant's SIM ring in the admin app. The SIM stays in an ordinary
phone, paired with the counter PC over Bluetooth; the PC acts as its hands-free kit.
No internet, telephony service or extra hardware is involved.

| | Windows 11 | Windows 10 (2004+) |
|---|---|---|
| Popup when the phone rings | Yes | Best effort |
| Caller's number or saved name | Yes | No, Windows does not provide it |
| Answer, decline, mute, hang up on the PC | Yes | No, use the phone |
| Talk through the PC | Yes | May work for calls answered on the phone |
| Save the caller after the call | Yes | Yes, the number is typed in |

## Set up a counter

1. Pair the phone in Windows **Settings → Bluetooth & devices**. Accept contacts/call access on the phone.
2. If Microsoft Phone Link uses this phone, remove it there. Only one app can own a phone's calls.
3. In TillSync open **Customers → Phone setup → Install phone calls** and approve the Windows prompt.
4. Wait for **Connected**. Calls use the default Windows speaker and microphone.

Calls reach the counter while an admin is signed in. The phone keeps ringing too and can always answer.

## How it works

```
phone --Bluetooth hands-free--> TillSyncCalls.exe --JSON lines on stdout--> admin app --REST--> host
                                                 <--JSON lines on stdin---
```

- `apps/admin/call_helper/` is a small .NET program. Windows only lets an *installed package* be a
  hands-free device, so it ships as its own MSIX and the admin app stays a plain folder.
- The admin app starts it through the alias `tillsync-calls.exe`. It exits when its stdin closes.
- `build.ps1` signs each build with a new self-signed certificate and deletes the key afterwards.
  `install.ps1` trusts that certificate on the till, which needs administrator approval once per build.
- Customers and call history live on the host: `/api/customers`, `/api/calls` (admin only).
  Numbers are compared without country code or leading zero, so `+92300…` and `0300…` match.

## Development

`flutter run -d windows` works with an installed helper. Build and install it once:

```powershell
cd apps\admin\call_helper
powershell -ExecutionPolicy Bypass -File build.ps1 -Out $env:TEMP\call-helper
powershell -ExecutionPolicy Bypass -File $env:TEMP\call-helper\install.ps1
```

This needs the .NET 10 SDK and the Windows 11 SDK.
