<picture>
  <source media="(prefers-color-scheme: dark)" srcset="design/portfolio/export/github/readme-dark.svg">
  <img src="design/portfolio/export/github/readme-light.svg" alt="Dropline, a free, open-source tray app for Windows 11 and the Apple Studio Display XDR. HDR not back? A repair starts by itself.">
</picture>

# Studio Display XDR Win Controller

Open-source PowerShell utilities for using Apple Studio Display and Studio
Display XDR on Windows PCs. The repository folder may still be named
`StudioDIsplayWithWindows` for compatibility with existing local installs, but
the public app name is `Studio Display XDR Win Controller`, in short Dropline.

So far it has been tested on one computer, with a Studio Display XDR. Studio
Display and Studio Display XDR are Apple products. This tool is not affiliated
with Apple.

This project packages the setup work in this folder into a reusable toolset:

- a tray app for external-display brightness and hot-plug display repair
- a panel that shows computer, cable, picture, HDR and brightness keys as one
  line, and where it is broken
- the XDR as the only lit display whenever it is connected, if you want that
- a brightness-key bridge for external keyboards
- direct HID helpers for Studio Display brightness
- Studio Display XDR native-mode guards for 5120x2880@120 troubleshooting
- generic game-resolution troubleshooting guidance for stale fullscreen mode
  lists
- integrated topology/5K ladder/HDR/brightness repair orchestration with a
  window that shows every step and can end the repair
- packaging scripts so the tool can be shipped as a GitHub release ZIP

## Features

- `Studio Display XDR Win Controller`
  A tray app that gives Studio Display its own brightness control and repairs the
  external-display topology after boot or Thunderbolt reconnect.
- `BrightnessKeyBridge`
  Internal controller worker that listens for HID brightness keys and maps them
  to Studio Display brightness.
- `StudioDisplayHid`
  Direct read and write access to Studio Display brightness over HID.
- `Open-StudioDisplayColorTools`
  Opens built-in Windows color-management tools.

## Requirements

- Windows 11, version 24H2 or later; older ones do not tell whether HDR is on
- Apple Studio Display XDR connected over Thunderbolt, USB4, or Thunderbolt 5.
  The panel does not find an older Studio Display; only `F14`, `F15`, and the
  scripts set its brightness
- For Studio Display XDR 5K 120Hz, the Windows host, cable, GPU routing, and
  drivers must expose `5120x2880@120` as an available display mode
- PowerShell 5.1 or later
- An account with administrator rights for the automatic repair and for some
  diagnostics; the controller itself runs without them

## Quick Start

Download `Dropline-Setup-<version>.exe` from the
[latest release](https://github.com/RedHong01/StudioDisplayXdrWinController/releases/latest)
and open it. Do not use `Run as administrator`: the controller would then keep
these rights until you sign out. Dropline is the short name of this controller. A
window shows the five steps of the installation. Windows asks for permission for
the automatic repair; the program is then called `Windows PowerShell`. Without the
permission everything else is installed, and the panel offers to give it later.

The file is not signed, so Windows may say that it protected your PC. Choose
`More info`, then `Run anyway`. If the message comes from Smart App Control
instead, there is no such button: Windows makes no exception for a single
program, so this file cannot be opened while Smart App Control is on.
`Dropline-Setup-<version>.exe.sha256` holds its
checksum; `Get-FileHash` in PowerShell shows the one of your download.

An update works the same way and keeps your settings. The installer first checks
that all files are complete and that no repair is running. Then it stops the old
version and replaces it. If the old version runs with administrator rights,
Windows asks for approval to stop it. Auto-start entries of other programs stay
as they are.

Everything is installed for you alone, in `%LOCALAPPDATA%\StudioDisplayTools`,
with one auto-start entry. The brightness mirror and brightness-key bridge run
only as workers owned by the controller. The task of the automatic repair exists
once per PC: only the account that gave the permission last has automatic repair,
and that account must be an administrator itself.

Click the icon to open the panel. At first it is behind the `^` at the right end of
the taskbar, and after the installation a small sheet points at that place; you can
drag the icon out. Or choose `Studio Display` in the Start menu, which also starts
the controller if it does not run. A right click on the desktop offers the same;
Windows 11 shows it under `Show more options`, or at once if you hold Shift. From
the folder of the release ZIP, `Start-StudioDisplayManager.bat` does the same, and
`Stop-StudioDisplayManager.bat` stops it.

It speaks the language of Windows: German, English, Spanish, French, Korean,
Japanese, or simplified or traditional Chinese. To choose another one, click the
icon with the right mouse button and open `More`.

### Removing It

In Settings, open `Apps` > `Installed apps`, find Dropline (`悬线` or `懸線` on a
Chinese Windows), and choose `Uninstall`. That stops the controller and deletes
its files, its settings, the reports of its repairs, its task, and its entries in
Windows. Windows asks for permission to delete the task; as long as the task is
there, nothing is removed. Notifications of `OSDTpDetect.exe` that it has switched off come back.
Should Dropline be missing in the list, for example after an installation from the
scripts, open PowerShell and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\StudioDisplayTools\StudioDisplayManager\Uninstall-StudioDisplayTools.ps1"
```

If a repair has installed the monitor driver, you are asked whether that should
go, too, together with its certificate; without it, Windows may no longer offer
5K60. Driver, certificate, and task exist once per PC, so other accounts lose them
as well. If the display was unplugged during a repair, connect it again and let
the panel finish before you remove the controller. An `EDID_OVERRIDE` that you
have written yourself with `Apply-StudioDisplayEdidOverride.ps1` stays; run that
script with `-Rollback -RollbackElevate` before you uninstall.

### Installing From The Scripts

The release ZIP and this repository hold the scripts, and more than the setup
program installs: the diagnostic scripts, the `.bat` files, the documents, and the
tests. Commands below that begin with `.\` are meant for this folder. Extract it
to a normal place, open PowerShell there, and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-StudioDisplayTools.ps1
```

With `-SkipAutoStart` the controller does not start at sign-in. An auto-start
entry of an earlier installation then stays as it is; you can switch it off in
Task Manager under Startup apps. The command under `Removing It` removes what the
scripts have installed. With `-RemoveDriver` the monitor driver and its certificate
go, too; without it, they stay.

## Repository Layout

- `Install-StudioDisplayTools.ps1`
  One-shot installer for the full toolset.
- `Install-StudioDisplayManager.ps1`
  Installs the tray controller and external-display repair worker.
- `Uninstall-StudioDisplayTools.ps1`
  Stops the controller and removes everything that belongs to it.
- `StudioDisplaySetup.ps1`, `StudioDisplaySetup.strings.json`,
  `StudioDisplaySetup.cs`
  The window of the setup program with its words, and the small program that
  carries all files, unpacks them, and opens that window. The same program
  without the files is `Uninstall.exe`.
- `StudioDisplayManager.ps1`
  The tray. It hands facts to the panel and clicks to the automatic part.
- `StudioDisplayAutomation.ps1`
  The automatic part of the tray. It watches the connection, keeps the displays
  lit that you want, switches HDR on, starts a repair where one can help, and does
  what you ask for in the panel.
- `StudioDisplayPanelState.ps1`, `StudioDisplayPanel.strings*.json`
  What the panel, the menu, the repair window, the icon, and the notices say, in
  eight languages. The script only works things out: it reads nothing but the
  words and changes nothing.
- `StudioDisplayTheme`, `StudioDisplayPanel`, `StudioDisplayRepairWindow`
  How that looks. Each is a `.ps1` with a `.xaml`.
- `fonts`
  Their typefaces: EB Garamond and Courier Prime for Latin letters, Noto Serif KR
  for Korean, with only the characters that the texts use. Without them the
  windows use typefaces that are part of Windows.
- `StudioDisplayShell.ps1`, `StudioDisplay.ico`
  Where the tray meets Windows: scaling, icon, notices, Start menu, the menu of
  the desktop, and the watch over a tray that is stuck.
- `StudioDisplayPanelData.ps1`, `StudioDisplayBackground.ps1`
  The brightness of both displays for the panel, and the lanes in which slow work
  runs, so that the panel never stands still.
- `StudioDisplaySettings.ps1`
  What you have chosen.
- `StudioDisplayProcess.ps1`
  Starting, finding and stopping the controller's processes. The tray, the
  installer, the start and stop scripts, and the repair share it.
- `StudioDisplayState.ps1`, `StudioDisplayRepairStatus.ps1`
  The state files and logs that the tray and the repair share, and the texts
  that tell what is going on.
- `SystemBrightnessMirror.ps1`
  Internal controller worker that lets the laptop's brightness keys set Studio
  Display while it is the only lit display.
- `BrightnessKeyBridge.ps1`
  Internal controller worker for external keyboard brightness keys.
- `Repair-StudioDisplayExternalMode.ps1`
  External display topology and mode repair helper.
- `Refresh-StudioDisplayXdrLink.ps1`
  Makes Windows detect the XDR again: device scan, and optionally a restart of
  the generic monitor device and of the XDR's USB4 router.
- `StudioDisplayXdrNativeRecovery.ps1`, `StudioDisplayXdrLinkCycle.ps1`,
  `StudioDisplayXdrFallbackMonitor.ps1`
  The part of the repair that rebuilds the display link until Windows reports
  HDR again.
- `Apply-StudioDisplayEdidOverride.ps1`
  Dry-run-first EDID override helper for the `DISPLAY\MS_0001` fallback path.
  It can make Windows enumerate the older Studio Display 5K60 EDID and can add
  HDR10 metadata as an explicit fallback.
- `Install-StudioDisplayBootCampStyleMonitorDriver.ps1`
  Generates a Boot Camp-style Monitor INF for `MONITOR\MS_0001`, embedding the
  5K60 EDID plus HDR metadata as `EDID_OVERRIDE` so Windows can consume it
  during monitor-driver initialization.
- `Remove-StudioDisplayLocalSigningCertificate.ps1`
  Removes the local driver-signing certificate created for the signed monitor
  INF fallback.
- `Get-StudioDisplayAdvancedColorState.ps1`
  Read-only Advanced Color/HDR probe with dxdiag fallback for Windows 11
  DDisplay paths.
- `Set-StudioDisplayHdrState.ps1`
  Attempts the Win11 DisplayConfig HDR state API and reports when Windows
  refuses HDR on the current target path. WCG fallback is explicit so existing
  HDR is not silently downgraded.
- `HdrScreenshotGuard.ps1`
  Controller worker that keeps screenshots from being overexposed while HDR is
  active. For `Win+Shift+S` it lowers the SDR white level to 240 nits until the
  capture is over; a picture from `Alt+PrintScreen` is corrected on the
  clipboard.
- `Repair-StudioDisplayIntegrated.ps1`
  The repair. It restores the layout, 5K60, HDR, and brightness in this order
  and changes only what does not work.
- `Watch-StudioDisplayRepair.ps1`
  Ends a repair that no longer reacts, and writes back what it has changed.
- `Find-StudioDisplayXdr.ps1`
  Has Windows look for the display again and changes nothing else.
- `Show-StudioDisplayRepairProgress.ps1`
  A plain window for a repair that is started from the command line. Its words are
  Chinese only.
- `Invoke-StudioDisplayAutoRepair.ps1`
  Runs that repair for the elevated scheduled task and records the result. With
  `-ValidateOnly` it only checks the display. It returns `0` only when the XDR is
  the only lit display, 5K60 is current and listed, HDR is active or you have
  switched it off, and the brightness can be read.
- `Test-StudioDisplayHotplugAutomation.ps1`
  Checks on this PC whether the controller can do its work: tray, workers,
  repair task, script files, and the display itself. It changes nothing and
  writes a report to the `reports` folder. Add `-RunScheduledTask` to run the
  repair task as well; on a healthy display that ends without touching anything.
  Its answers are Chinese only.
- `Test-StudioDisplayRepairFlow.ps1`, `Test-StudioDisplayAutomation.ps1`,
  `Test-StudioDisplayTray.ps1`, `Test-StudioDisplayBrightness.ps1`,
  `Test-StudioDisplayScreenshotGuard.ps1`, `Test-StudioDisplayDiagnostics.ps1`,
  `Test-StudioDisplayRepairGuard.ps1`, `Test-StudioDisplayPanelState.ps1`,
  `Test-StudioDisplayPanelData.ps1`, `Test-StudioDisplayPanelView.ps1`,
  `Test-StudioDisplayShell.ps1`, `Test-StudioDisplayQuiet.ps1`
  Check the repair, the automatic part, the tray, the brightness rules, the
  screenshot guard, the observer and key trace, the process beside a repair, and
  the panel on a simulated PC. They need no display, show nothing on your desktop,
  and change nothing. `StudioDisplayTestPc.ps1` and
  `StudioDisplayTestRepair.ps1` are the simulated PC of the first two.
- `Test-StudioDisplayLifecycle.ps1`
  Checks installing, updating, starting and stopping in a temporary folder. It
  does not touch the installed controller.
- `Test-StudioDisplaySetup.ps1`
  Builds the setup program, starts it on an invisible desktop, and clicks through
  installing, updating and removing with a profile in a temporary folder.
- `Watch-StudioDisplayHotplugAutomation.ps1`
  Passive observer. The tray starts it when it checks the display after a start,
  a reconnect, a wake-up, or a new layout. It records what a repair does, the
  tray's decisions, and every change of the display, its USB interfaces, and the
  brightness workers, and with it how long nobody has used the PC and the name of
  the program in front. The report stays in the `reports` folder on this PC. It
  changes nothing itself and ends when nothing has happened for two minutes, after
  20 minutes at the latest.
- `StudioDisplayHid.ps1`
  Direct HID helper for Studio Display brightness.
- `Check-StudioDisplayGaming.ps1`
  Diagnostic bundle for GPU, monitor identity, HDR, EDID, USB4, and game-mode
  symptoms.
- `Remove-StudioDisplayLegacyTools.ps1`
  Upgrade cleanup helper that removes retired standalone bridge, mirror,
  studio-brightness, and per-game experiment installs from the current machine.
- `docs/Studio-Display-XDR-1080p-Resolution.md`
  Native 5K 120Hz enumeration and 1080p fallback troubleshooting guide.
- `docs/Game-Resolution-Troubleshooting.md`
  Generic method for games that cache stale 1080p/3K/4K mode lists.
- `docs/Integrated-Repair-Rules.md`
  The repair-order contract that keeps HDR, USB4 re-enumeration, brightness,
  and display-mode fixes from fighting each other.
- `Build-Release.ps1`
  Builds the setup program and a clean ZIP with the scripts under `dist\`.
- `Build-Setup.ps1`
  Builds only the setup program, with the C# compiler that Windows brings along.
- `design`
  The specification and the translations of the interface, and the poster, ads,
  and icons under its short name Dropline. It is not in the release ZIP.

## Installation Notes

### Separate Brightness For Each Display

The built-in panel and Studio Display each keep their own brightness. The
controller never copies one to the other, and it leaves Studio Display's level
alone when it starts and when Studio Display reconnects.

- **Built-in panel lit**, alone or next to Studio Display: the brightness keys
  set the built-in panel, as Windows does on its own. Set Studio Display with the
  slider in the panel.
- **Only Studio Display lit**, for example with the lid closed: each key press
  moves Studio Display by `5%`, and a hint on Studio Display shows the level. The
  one of Windows shows the built-in panel's. In the row `Brightness keys` of the
  panel you can choose `1%`, `2%`, `5%` or `10%` for a press.

Windows reports the laptop's own brightness keys only as a change of the
built-in panel's level (`WmiMonitorBrightnessEvent`). While only Studio Display
is lit, `SystemBrightnessMirror` takes the direction of that change, puts the
panel's level back, and steps Studio Display. Changes that are not key presses,
such as a slider or a power plan switch, never reach Studio Display.

A dark panel at `0%` or `100%` would leave a key nothing to change, so the
worker rests it 15 points away from that end. The panel returns to its own
level when it is lit again, when Studio Display disconnects, or when brightness
control stops.

The tray controller starts and stops the worker, so display repair can pause
brightness writes before topology, USB4, EDID, or HDR changes and resume them
afterward. `Test-StudioDisplayBrightness.ps1` checks these rules on a simulated
PC without changing any real brightness.

### External Keyboard Brightness Keys

The bridge listens for HID brightness usages `0x006F` and `0x0070` and moves
Studio Display by the same step per press while it is the only lit display. While the
built-in panel is lit, Windows applies these keys to the panel and the bridge
leaves them alone. Windows ignores `F14` and `F15`, so those always set Studio
Display. This works best with keyboards that expose standard HID brightness
events directly to Windows.

The brightness-key bridge is also an internal worker. It no longer creates its
own Startup shortcut, which avoids duplicate Apple HID writes after reconnect.

Some mouse or keyboard utilities do not expose brightness buttons as normal
Raw Input, F14/F15, or Consumer Control brightness usages. They can instead ask
Windows to change the internal panel brightness directly. The controller treats
such a change like the laptop's own brightness keys.

Run `Trace-StudioDisplayBrightnessInput.ps1` when adding a new device. It
records the codes of `F1`, `F2`, `F14`, `F15`, media keys, special keys that
Windows has no name for, and the side buttons of a mouse, but no normal typing.
If the trace sees no raw brightness key but `SystemBrightnessMirror.log` shows a
line that ends in `by a brightness key`, that device is using the
driver-internal WMI path and does not need a separate raw input mapping.

### HDR And Brightness

When Windows HDR is active on an external display, the Settings slider named
`SDR content brightness` controls SDR paper-white relative to HDR content. It
does not directly change the Studio Display XDR hardware backlight.

The controller therefore treats brightness as two related but separate states:

- Apple HID brightness is the hardware brightness value written to the display.
- Windows SDR content brightness is the HDR desktop paper-white value reported
  by `DISPLAYCONFIG_SDR_WHITE_LEVEL`.

The brightness keys and the slider in the panel set the SDR content brightness
while HDR is on, and the hardware brightness otherwise. These are two levels. The
panel names the one that the slider sets now. Apple reference modes can also
intentionally limit brightness controls.

### Thunderbolt Hot-Plug Repair

On some systems, boot, hot-plug, or waking up can leave Studio Display XDR next
to a lit built-in panel, in a low resolution, or without HDR. The controller
notices this and tries to bring back:

- the XDR as the only lit display, if you have chosen that
- `5120x2880` with `60 Hz` in the mode table, so that games find it too
- HDR
- a readable brightness, but only along with a repair of 5K60 or HDR

If both displays are lit, the panel asks once whether only the XDR should stay lit
or both. With only the XDR, HDR and the resolutions that games find are tied to
it, instead of to whichever display happened to be primary while the lid was
closed or the PC slept. A built-in panel that you light later stays lit until the
XDR is connected again, the PC has slept, or a repair has run.

**Automatic repair.** The tray checks the display after it starts, after the XDR
was connected again, after the PC woke up, and after the layout changed.
Switching the layout and switching HDR on take a few seconds; the screen flickers
or goes black for a moment. If 5K60 is missing or Windows reports no HDR support,
a scheduled task with administrator rights repairs the connection. The screen then
turns black a few times. A notice says so before, and another one tells how it
ended. Devices at the USB ports of the display are disconnected for that time,
too, so do not copy files to a drive there while 5K60 or HDR is missing.

The tray limits itself. It repairs nothing while the screen is off, waits when
Windows gives no clear answer, stops after a few tries on the same connection,
and runs at most 8 repairs within an hour. While another external display is
connected, it does not rebuild the connection for HDR. While both displays are
lit, it repairs nothing by itself. If you change the resolution or switch HDR off
yourself, it stays that way until you change it back. The fallback picture that
you can choose during a repair stays until you connect the display again or
restart Windows. The switch in the first row of the panel turns automatic repair off.
`docs/Integrated-Repair-Rules.md` lists the exact rules.

**Repair by hand.** `Repair` in the panel or in the menu asks first and says what
will happen. If nothing is missing, it says so. Windows then asks for
administrator rights, unless the tray already has them. A window shows the
current step and the completed ones, and opens the log. It can be minimised or
closed: the repair goes on, and a notice tells how it ended. It can also end the
repair, which writes back what was changed; with a dark screen, hold the space bar
for two seconds. The reports are in the `reports` folder of the installation. They
can hold the serial number of your display and your Windows account name, so look
through them before you show them to anybody.

**If a repair does not help,** the panel says what to do next: connect the cable
again, restart Windows, or unplug another display. You are never asked to do the
same thing twice. `Keep as is` ends the reminders.

**How HDR comes back.** Windows reports HDR for the XDR only when it knows the
display by its own identity `APPAE3A`. If it uses the generic identity `MS_0001`
instead, 5K60 can work, but HDR cannot. The repair then restarts the display's
USB4 router, so that Windows identifies the display again. This took one round
on November 29, 2026 and two rounds on August 5. A repair allows two. It checks
after each step, stops once HDR is back, and never restarts Windows or the Apple
USB hub.

The second round also uses the built-in panel for a moment. With the lid closed,
that step is left out. HDR has come back without it as well, so you need not open
the lid; the panel only mentions that a repair has one more way with the lid open.

If the Apple USB repair has returned code `3010`, the panel asks you to connect
the cable again, and if that does not help, to restart Windows.

**If the tray itself gets stuck,** it notices and starts again by itself; a notice
tells you, and your settings stay. That covers a tray that does not
answer, one whose windows Windows no longer draws, for example after a crash of
its own `dwm.exe`, and one that has disappeared. A repair that is under way goes
on meanwhile. The reason is in the log.

**HDR in Windows Settings.** Settings shows HDR for the display that is selected
on the page. In the November test, that was the inactive laptop panel, although
only the external display was active. Select `StudioDisplay` on the HDR page to
see the right switch. Go by the name, because Windows can number the displays
differently after a reconnect.

**Permission.** Windows does not let a program give itself administrator rights.
The installer therefore registers the repair task once, for which Windows asks
you. If the task is missing later, the first row of the panel says so, and you can
give the permission there. A task that you disabled stays disabled.

The task runs a script from your own profile folder with administrator rights. A
program that runs under your account could change that script and so gain these
rights. If you do not want that, do not give the permission and start repairs by
hand; Windows then asks for each one. To take the permission back, delete the task
`Studio Display XDR Win Controller Auto Repair` in Task Scheduler.

Automatic repair uses no projection window (`DisplaySwitch.exe`, Win+P) and no
graphics reset hotkey, so it does not take the focus from games, calls, or work.

Discord- and game-specific repair helpers are not part of the public controller.
Handle game resolutions with the method in
`docs/Game-Resolution-Troubleshooting.md`.

### Studio Display XDR 1080p Fallback

If Windows sees the Studio Display XDR USB4/audio/camera devices but the active
monitor identity is a generic Microsoft fallback such as `DISPLAY\MS_0001`, the
available mode list may stop at `1920x1080@60`. The repair tool cannot force
`5120x2880@120` when Windows has not enumerated that mode.

Use the diagnostic script first:

```powershell
powershell -ExecutionPolicy Bypass -File .\Check-StudioDisplayGaming.ps1
```

Look for:

- `Detected profile: StudioDisplayXDR`
- `Expected native mode: Studio Display XDR native 5K 120Hz`
- `MaximumEnumerated` showing whether Windows exposes `5120x2880@120`
- `Monitor Identity` showing whether the active display is an Apple identity or
  a Microsoft fallback identity

If the expected mode is missing, check the direct Thunderbolt 5/USB4 connection,
avoid docks and passive adapters, use the Apple Thunderbolt 5 Pro cable or an
equivalent certified cable, and update BIOS, USB4/Thunderbolt, Intel graphics,
and NVIDIA drivers.

For the complete repair, use the panel or run:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\StudioDisplayTools\StudioDisplayManager\Repair-StudioDisplayIntegrated.ps1" -Apply -Elevate -RestartAppleUsb4Router
```

Without `-Apply` it only checks and tells what it would do. It works in this
order and changes only what does not work: XDR as the only lit display, 5K60,
HDR, brightness. The rule that matters most is stricter than "the desktop is
currently 5K": `5120x2880@60` must also appear in the enumerated mode table.
Without it, games see only low resolutions, and HDR is not touched.

- `-RecoverXdrNativeHdr` also rebuilds the display link if Windows reports no HDR
  support. The tray adds this if HDR is missing.
- `-EnsureBootCampMonitorDriver` installs the monitor driver again, even if
  Windows already uses it. Without it, the driver is installed only when Windows
  uses the generic identity `MS_0001` without this project's driver.
- `-AllowWcgFallback` accepts a wide-gamut picture without HDR. The repair never
  does that by itself.

To only make Windows detect the display again, run the link refresh. It stops as
soon as Windows lists 5K60:

```powershell
powershell -ExecutionPolicy Bypass -File .\Refresh-StudioDisplayXdrLink.ps1 -Elevate
```

If that is not enough, let it also restart the generic monitor device and the
display's USB4 router. Its picture, sound, and camera then drop out for some
seconds:

```powershell
powershell -ExecutionPolicy Bypass -File .\Refresh-StudioDisplayXdrLink.ps1 -Elevate -RestartFallbackMonitor -RestartAppleUsb4Router
```

When the picture is back, the tray checks the display as after a new connection
and may repair what is still missing.

See `docs/Integrated-Repair-Rules.md` for the rules this pipeline must preserve
when new HDR, USB4, display-mode, or brightness fixes are added.

If Windows still keeps the active monitor as `DISPLAY\MS_0001` and refuses
`5120x2880`, the last software fallback is an EDID override. This is Windows
registry-only; it does not change the display firmware and will not affect the
same monitor when it is later plugged into macOS.

Dry-run first:

```powershell
powershell -ExecutionPolicy Bypass -File .\Apply-StudioDisplayEdidOverride.ps1 -EnableHdrMetadata -PatchEffectiveEdidCache
```

Apply the 5K60 plus HDR metadata fallback:

```powershell
powershell -ExecutionPolicy Bypass -File .\Apply-StudioDisplayEdidOverride.ps1 -Apply -Elevate -EnableHdrMetadata -PatchEffectiveEdidCache
```

Rollback:

```powershell
powershell -ExecutionPolicy Bypass -File .\Apply-StudioDisplayEdidOverride.ps1 -Rollback -RollbackElevate
```

This fallback has limits. On the tested Windows path it restores
`5120x2880@60`; `5120x2880@120` is still rejected by the graphics stack. HDR
metadata can be written into the registry and verified by
`Check-StudioDisplayGaming.ps1`. If DisplayConfig returns Win32 error `31` on a
DDisplay path, use `dxdiag` or `Get-StudioDisplayAdvancedColorState.ps1`; the
helper falls back to dxdiag and reports the real `AdvancedColorEnabled` and HDR
mode.

If `pnputil` rejects the Boot Camp-style monitor INF as unsigned, build and
trust a local driver-signing certificate for this Windows install:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-StudioDisplayBootCampStyleMonitorDriver.ps1 -EnableHdrMetadata -SignWithLocalCertificate -TrustLocalSigningCertificate -Apply -Elevate
```

The certificate is local to Windows and does not touch the Studio Display XDR
firmware or macOS behavior. To remove the local certificate later:

```powershell
powershell -ExecutionPolicy Bypass -File .\Remove-StudioDisplayLocalSigningCertificate.ps1 -Elevate
```

### Boot Camp-Style HDR Identity

Apple's Boot Camp path is broader than a simple HDR toggle. It combines current
Apple Windows support software, a monitor driver/INF layer, Apple display
USB/HID control for brightness and reference presets, and a display preset that
advertises HDR/PQ capability to Windows. This repo does not redistribute Apple
Boot Camp binaries, but it can mirror the safest Windows-native part of that
stack: a Monitor INF that binds to `MONITOR\MS_0001` and writes the corrected
EDID through the standard `EDID_OVERRIDE` mechanism.

Dry-run and generate the INF:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-StudioDisplayBootCampStyleMonitorDriver.ps1 -EnableHdrMetadata
```

Attempt installation with administrator elevation:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-StudioDisplayBootCampStyleMonitorDriver.ps1 -EnableHdrMetadata -Apply -Elevate
```

The integrated repair installs this driver when Windows uses `MS_0001` without
it. It keeps 5K60 available there. HDR itself has so far come back only with the
display's own identity `APPAE3A`, see "How HDR comes back" above. The driver is
Windows-local and does not alter the display EEPROM, firmware, or macOS
behavior. Windows only takes a signed driver, so the repair makes a certificate
on this PC, signs the driver with it, and has Windows trust it (`LocalMachine\My`,
`Root` and `TrustedPublisher`). When you remove the controller, you are asked
whether both should go. If Windows still
rejects the driver, the package and the log are under
`drivers\StudioDisplayXdrBootCampStyleMonitor\`.

## Game Resolution Method

The public release does not ship per-game resolution fixers. If a game only
shows `1920x1080`, 3K, or 4K while the desktop appears to be 5K, first repair
the Windows display mode table, then reset that game's cached display settings
using a backup-first workflow.

The key rule is that games often read the enumerated Windows mode table rather
than the current desktop mode. A desktop that is already `5120x2880@60` is not
enough if `EnumDisplaySettings` still exposes only `1920x1080@60`.

Use:

```powershell
powershell -ExecutionPolicy Bypass -File .\Check-StudioDisplayGaming.ps1
```

Then follow [`docs/Game-Resolution-Troubleshooting.md`](docs/Game-Resolution-Troubleshooting.md)
for the generic Unity, Unreal, registry, and config-file method.

For Resident Evil 2, 3, 4, and other RE Engine titles, treat the in-game HDR
menu as a native HDR capability probe performed at game launch. Windows HDR can
be active while a game still greys out its own HDR option if the game/driver
does not see the current primary output as an HDR flip-model target. Keep Studio
Display XDR as the only active display, launch after HDR is already active,
test borderless fullscreen first, and disable Windows Auto HDR for that game
while debugging native HDR. Intel documents Resident Evil 2 native HDR being
greyed out on some Arc GPUs as a known driver issue, so if Windows reports true
HDR but the menu remains disabled, update/test the GPU driver path before
treating it as an EDID failure.

## Build a Release

```powershell
powershell -ExecutionPolicy Bypass -File .\Build-Release.ps1
```

The script builds what can be uploaded to GitHub Releases, for the version that
is written in `VERSION`: `dist\Dropline-Setup-<version>.exe` with its checksum,
and `dist\StudioDisplayXdrWinController-v<version>.zip` with the scripts.

Runtime artifacts such as logs, backups, and build output are intentionally
excluded from version control and the release bundle.

## Privacy and Scope

- This repository does not ship Apple Boot Camp binaries.
- The program is PowerShell automation, small helper launchers, a small setup
  program whose source is here, and three open typefaces.
- Machine-specific items such as local logs, generated backups, and the
  current user's SID are not meant to be committed.

## License

This project is released under the MIT License. See [LICENSE](LICENSE). The fonts
are under the SIL Open Font License. See [OFL.txt](fonts/OFL.txt).

The poster, the ads, and the videos in `design/portfolio`, and the website and GitHub
pictures made from them, are not under the MIT License; all rights are reserved. The
icons are under it, because the program uses them.

## Sources

- Apple Support: [Use Apple Studio Display or Pro Display XDR with Boot Camp](https://support.apple.com/102086)
- Apple Support: [Change display settings in Windows with Boot Camp on Mac](https://support.apple.com/guide/bootcamp-control-panel/bcmp63a95ede/mac)
- Apple Support: [Use reference modes with your Apple display](https://support.apple.com/108321)
- Apple: [Studio Display Technical Specifications](https://www.apple.com/studio-display/specs/)
- Apple: [Studio Display XDR Technical Specifications](https://www.apple.com/studio-display-xdr/specs/)
- Apple Support: [Studio Display XDR Tech Specs](https://support.apple.com/en-us/126323)
- Microsoft Support: [HDR settings in Windows](https://support.microsoft.com/en-us/windows/hdr-settings-in-windows-2d767185-38ec-7fdc-6f97-bbc6c5ef24e6)
- Microsoft Support: [Change display brightness and color in Windows](https://support.microsoft.com/windows/auto-color-management-in-windows-11-64a4de7f-9c93-43ec-bdf1-3b12ffa0870b)
- Microsoft Learn: [Display brightness control](https://learn.microsoft.com/windows-hardware/drivers/hid/display-brightness-control)
- Microsoft Learn: [Supporting brightness controls for external display connectors](https://learn.microsoft.com/windows-hardware/drivers/display/supporting-brightness-controls-for-external-display-connectors)
- Microsoft Learn: [Use DirectX with Advanced Color on high/standard dynamic range displays](https://learn.microsoft.com/windows/win32/direct3darticles/high-dynamic-range)
- Microsoft Learn: [DISPLAYCONFIG_SDR_WHITE_LEVEL](https://learn.microsoft.com/windows/win32/api/wingdi/ns-wingdi-displayconfig_sdr_white_level)
- Microsoft Learn: [Using Device Profiles with WCS](https://learn.microsoft.com/windows/win32/wcs/using-device-profiles-with-wcs)
- Intel Support: [HDR Option Is Grayed Out in Resident Evil 2 with Intel Arc A770](https://www.intel.com/content/www/us/en/support/articles/000097556/graphics.html)
- GitHub: [timsutton/brigadier](https://github.com/timsutton/brigadier)
