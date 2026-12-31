# Integrated Repair Rules

These rules are the project contract for Studio Display XDR repair. They are
intended to keep HDR, brightness, resolution, and topology fixes working
together instead of letting one successful path disable another.

## What Counts As Working

All four must be true, read back from the live display:

- the XDR is the only lit display, unless the user wants both lit or has lit the
  built-in panel by hand
- `5120x2880` is the current mode, and `5120x2880@60` is in the mode table
- Windows reports HDR as supported and active for the XDR, or the user has
  switched HDR off
- the XDR's brightness can be read over HID

Only a final, independent probe of these four may end a repair with code `0`.
A repair that was started, WCG, or Advanced Color alone is never success.

## Order Of The Repair

`Repair-StudioDisplayIntegrated.ps1` works in this order and changes only what
does not work:

1. **State.** Read layout, modes, HDR, and brightness. A healthy display is left
   alone, without a flash.
2. **Layout.** A repair that the user starts makes the XDR the only lit display.
   An automatic repair expects that the tray has already done so and otherwise
   puts itself off with code `8`.
3. **5K60.** `5120x2880@60` must be enumerated, not merely active or accepted by
   `CDS_TEST`. If it is missing, Windows scans for devices, restarts the generic
   monitor device, and restarts the XDR's USB4 router, and stops as soon as 5K60
   is listed. The monitor driver comes first only if Windows uses the generic
   identity `MS_0001` without it. If the link alone does not help a generic
   monitor, a second attempt installs the driver again. If the screen stays
   black after the first attempt, the second one restarts the link once more
   without the driver.
4. **HDR.** Only with 5K60 and only while the XDR is the only lit display. If HDR
   is supported but off, one request switches it on. If Windows reports no HDR
   support, the display link is rebuilt, but only in a run that is allowed to
   (`-RecoverXdrNativeHdr`).
5. **Brightness.** Read it. Only if that fails, restart the XDR's USB control
   interfaces.
6. **Result.** Probe again and judge by that alone.

Before its first change, a repair writes a record to disk and pauses
`SystemBrightnessMirror` and `BrightnessKeyBridge`. They start again last, unless
the user has ended the tray meanwhile. Brightness keys that Windows applied to
the dark built-in panel during the repair are undone first. That includes a level
that the user gave the panel while it was lit in between. Windows keeps such a
level in the power plan and gives it back as soon as the panel is lit.

A repair can be ended at any moment. The tray writes a request next to the
record, and the repair looks for it wherever it waits. It then writes back what
it has changed and ends with code `8`. A small second process,
`Watch-StudioDisplayRepair.ps1`, ends a repair that no longer reacts and writes
its changes back.

If an earlier repair could not write the monitor settings back, the next one
begins with that. If it fails again, 5K60 and an HDR that is only switched off are
repaired all the same, but the link is not rebuilt.

A repair ends with `Unplugged` (code `8`) when three things are true: the
picture and the USB devices of the display have been away for three seconds, the
repair has not restarted a device within the last 30 seconds, and Windows no
longer shows the USB4 router of the display. No answer from Windows is no proof.

The tray shows a repair that the user starts in its own window. The screen turns
black during some steps, so the window must show the step before it begins, and
how to get out of it: holding the space bar for two seconds.

## When The Tray Acts By Itself

The tray checks the display after it starts, after the XDR was connected again,
after the PC woke up, and after the display layout changed. It records a
decision before every action.

What the user has chosen in the panel comes first, and it is remembered: whether
the tray repairs by itself, which displays stay lit (`LitDisplays`: `One`,
`Both`, or empty as long as nobody was asked), HDR that was switched off, a
resolution that was chosen, and what the user puts up with for now (`Accepted`).
Looking and telling go on in any case.

| What it finds | What it does |
| --- | --- |
| Everything works | Nothing |
| The state cannot be read | Wait. Unknown is never treated as broken. |
| The built-in panel is lit too, and `LitDisplays` is `One` | Switch to the XDR only, at most 4 times. Not if the user has lit the panel: then it stays lit until the XDR was away, the PC slept, or a repair ran. |
| The built-in panel is lit too, and `LitDisplays` is not `One` | Switch nothing and repair nothing. Ask in the panel once. HDR that is only off is still switched on. |
| Another external display is connected and the XDR is not the only lit one | Nothing |
| The user chose the simple mode during a repair | Leave the mode alone until the display is connected again, Windows is switched on again, or everything works |
| HDR is supported but off | Switch it on, at most 4 requests 45 seconds apart. Not if the user has switched it off, which holds until somebody switches it on again, nor without automatic repair. |
| 5K60 is missing | Repair at most 3 times. Once, if Windows lists no 5K at all and the driver is in place. Not without automatic repair, nor while the user puts up with it. |
| 5K60 has worked since the last event or repair, Windows still lists it, and another mode is set | Nothing. The user or a game chose that mode, and it stays after a new connection, too. |
| Windows reports no HDR support | Rebuild the display link once per permission, see below. Not while another external display is connected, even a dark one. |
| Only the brightness cannot be read | Show it |

- A missing 5K60 or HDR must last 15 seconds before it counts, or 30 seconds if
  5K60 is missing while HDR is supported. If the screen goes off meanwhile, that
  time begins again when it is lit. After a repair that did not bring back 5K60,
  the next one waits 90 seconds.
- **The rebuild for HDR needs a permission**, because it turns the screen black
  for a while. A new connection gives one. So does waking up, unless
  two rebuilds have already failed on this connection. So does the start of the
  tray, if no repair has run since Windows was switched on. If the built-in panel
  was not available during a failed rebuild, it gives one more when it is.
- At most 8 automatic repairs run within an hour.
- After Apple USB repair returned `3010`, also in a repair by the user, only the
  layout, 5K60, and an HDR that Windows supports are still repaired, until
  Windows has restarted or the display was connected again.
- If Windows went down during a repair, the next automatic one waits for a new
  connection or for the user.
- Nothing is checked or repaired while the screen is off. A display that is
  missing while the screen is off, or within a minute after waking up or after a
  repair, does not count as unplugged. Once the display was back after a repair,
  it counts at once when it goes away.
- While the PIN page or a UAC prompt is open, Windows refuses to change the
  layout, the resolution, and HDR. Until it is gone, the tray begins nothing and
  uses up no try. Behind the lock screen it goes on.
- If the display comes back only minutes after a repair, or drops out again within
  90 seconds after it, that gives new tries once, but not again after the next
  repair. A slow link or a loose plug would otherwise lead to repairs without end.
- A repair that found nothing to do, or could not begin, does not use up a try.
- What changes without such an event was changed by the user or a program, and
  stays.
- A repair that the user has ended is not followed by another one. Neither is one
  that ended itself because the screen had stayed black for three minutes.
- A repair lights the built-in panel again if both displays were lit before and
  the user has not chosen `One`.
- If the settings cannot be read, nothing is repaired or switched by itself until
  the user makes a choice or the tray starts again.
- While one repair works, no second one starts. Every repair and the target
  refresh hold the mutex `StudioDisplayXdrTargetRefresh`.
- One notice tells that an automatic repair begins, before the screen turns black,
  and one how it ended. Nothing is told while the panel or the window shows it.

## Guardrails

### Identity And Layout

- Never trust display ordinals such as `DISPLAY1`. They change with the lid, the
  order of connecting, and the GPU in use. Identify the XDR by its monitor device
  and its Apple USB devices, and check again after every step that can move it.
- If Apple display evidence is absent, external-mode repair must not target the
  current primary display. That prevents the internal panel from being repaired
  as if it were the Studio Display. The simple mode of the progress window
  therefore names the XDR as its target and waits up to a minute for it.
- If external-only topology cannot be verified, HDR repair must be skipped.
- If HDR is already active and the current Studio Display path is already
  external-only 5K, topology repair must preserve it instead of staging a safety
  mode first.
- Restarting the USB4 router again and again creates no new link bandwidth. Each
  try needs a reason of its own, as the table above lists them.
- If `5120x2880@60` is in the mode table, the game resolution gate may pass even
  when `CDS_TEST` rejects the same mode on an active HDR path. `CDS_TEST` is
  diagnostic evidence, not the source of truth.

### HDR

- HDR support has come back only when Windows replaced the generic monitor
  `MS_0001` with the XDR's own identity `APPAE3A`, right after the XDR's USB4
  router was restarted. The rebuild therefore has two rounds. The second one also
  extends the desktop to the built-in panel if it is available. With the lid
  closed that step is left out.
- The rebuild takes the EDID override away from `MS_0001` for that time. It is
  backed up first and must be restored if HDR does not come back.
- This project's monitor driver keeps 5K60 working while Windows uses `MS_0001`.
  It has never opened HDR by itself.
- `MI_08` and `MI_09` of `VID_05AC&PID_1116` do not block HDR. They show
  `CM_PROB_FAILED_START` also while HDR works. Restarting the Apple USB
  interfaces has never opened HDR either, so it belongs to the brightness only.
- While `HighDynamicRangeSupported` is false, never send HDR packets. If
  `DisplayConfigSetDeviceInfo` rejects one, report it.
- Never silently downgrade HDR to WCG. WCG fallback is allowed only when the
  caller explicitly passes the fallback flag.
- `Repair-StudioDisplayHdrIdentityRollback.ps1` is a diagnostic of the source
  tree. It must not be installed, shipped, or invoked by default, and it must
  restore the 5K60 fallback if the mode table regresses.

### Brightness

- Brightness HID writes must remain isolated from HDR/reference-mode state.
  Brightness repair does not write color state.
- The named mutex alone decides whether a worker runs. The pid file and the
  command line only serve to find the process that has to be stopped. Never
  launch duplicates against a held mutex. While the tray runs, only the tray
  starts workers, so that they keep the tray's own rights.
- The built-in panel and the XDR keep separate brightness. No worker may copy
  one display's level to the other. Starting, reconnecting, and recovering must
  not write the XDR's brightness.
- Brightness keys belong to the built-in panel whenever it is lit, and to the
  XDR only while the XDR is lit without it. In that state a WMI level change of
  one key step is only a direction, and the panel's level must be put back. Any
  other change, including `0%` from a panel that goes dark, must not reach the
  XDR.
- The mirror may rest a dark panel away from `0%` or `100%` so that the keys
  keep working. The panel's own level is saved per power plan in
  `StudioDisplayTools\Shared\InternalPanelBrightness.json`. It must be restored
  when the panel is lit, the XDR is gone, or brightness control stops, unless
  the level was changed in the meantime. A dark panel that the mirror finds at
  `0%` has no known level. It rests at a guess, which must never be written to
  the lit panel, because Windows gives it the level that belongs to it.
- When HDR is active on an external display, Windows' `SDR content brightness`
  controls SDR paper-white relative to HDR content. It is not a replacement for
  Apple HID hardware brightness, and changing HID brightness must not imply
  that the Windows SDR white level changed.
- The screenshot guard may lower the SDR white level only while a snipping
  capture runs and must put it back afterwards, at its next start or at another
  port if need be. A level that the user sets meanwhile, with the brightness keys
  or the tray's slider, counts. The guard may change only the picture of a
  screenshot key, and only one that was taken above the safe level.

### Interface And Rights

- Automatic repair must be quiet. It must not launch `DisplaySwitch.exe`, the
  Win+P projection UI, or the graphics reset hotkey.
- The panel offers one repair, not separate EDID, driver,
  layout, and link buttons. Those scripts remain command-line tools, because they
  are not safe transactions by themselves.
- A repair that the user has started must be audible while the screen is dark.
  Holding the space bar for two seconds ends it. If 5K60 was missing, the tray
  then shows a simple display mode. That mode is an escape hatch and must not be
  recorded as success. The panel shows it and offers the complete repair until a
  probe confirms that everything works.
- The panel says what is so, not what was. A trouble that is over disappears by
  itself. Every trouble can be put off, and every one says whose turn it is.
- Nobody is asked to do the same thing twice. Connecting the cable again comes
  before restarting Windows, because it takes seconds.
- External is external, internal is internal. No value, name, or control ever
  stands for both displays.
- Nothing on the tray's thread may wait: not for a device, for a program, or for
  the user's answer to Windows.
- The tray's icon must appear as soon as there is a taskbar, also after Explorer
  has restarted and when the tray runs with administrator rights. An error that
  ends the tray must be shown and logged.
- Administrator rights come from a normal UAC prompt or from the scheduled task
  that was registered through one. The tool must not attempt to bypass UAC. If
  the task is missing, the panel says so, and Windows asks only when the user
  wants to give the permission. A task that the user disabled stays disabled.
- The passive observer never repairs. It may read logs, task state, modes, HDR,
  device state, the time since the last input, and the name of the program in
  front, and keeps all of it on this PC. It must not call anything
  that writes topology, USB4, HDR, EDID, brightness, or drivers. User activity
  during a repair is only correlation evidence.

### Scope

- Do not ship Discord, game, or app-specific repair helpers. The public tool may
  diagnose stale game mode lists, but it must not hard-code game-specific paths
  or settings.
- Any local game helper kept outside the public release must stay dry-run-first
  and backup-before-write.

## State Files

All of them are in the installed controller's folder.

| File | Content |
| --- | --- |
| `StudioDisplayRepairRun.json` | The running or last repair: step, result, and whether it changed the display |
| `StudioDisplayHotplugPipelineDecision.json` | The tray's last decision |
| `StudioDisplayAutomationState.json` | The tries used on this connection |
| `StudioDisplayPhysicalReenumerationState.json` | When the XDR was last connected again |
| `StudioDisplayNativeHdrRequest.json` | The permission for the next rebuild for HDR |
| `StudioDisplayLastFailureState.json` | The last failed automatic repair and its log, or a restart that Windows asked for in a repair by the user |
| `StudioDisplayKnownGoodState.json` | The last time everything worked, and what the last successful repair did |
| `StudioDisplaySettings.json` | What the user has chosen, and what is known about the present trouble: since when, what was tried, how often a repair has failed. An update leaves it alone. |
| `StudioDisplayRepairStop.json` | The request to end the running repair |
| `StudioDisplayPanelRequest.json` | The request of a second start to open the panel |
| `StudioDisplayTrayMemory.xml` | What the next tray has to know if this one gets stuck |

## Evidence Rules

- `HighDynamicRangeSupported` from `GET_ADVANCED_COLOR_INFO_2` is the gate for
  Win11 HDR state packets. If it is false while dxdiag still says monitor
  capabilities include HDR metadata, Windows sees HDR metadata in the EDID but
  has not accepted the active display path as HDR-capable.
- `AdvancedColorSupported` means Windows believes the display path supports
  HDR10-capable advanced color.
- `AdvancedColorEnabled` means advanced color is currently enabled. That can be
  WCG.
- `Active Color Mode` from dxdiag is the practical cross-check for whether the
  path is actually in HDR or only WCG.
- Microsoft documents `DISPLAYCONFIG_SDR_WHITE_LEVEL` as a read path for the
  current SDR white level in nits on an HDR monitor.
- Microsoft documents that `DisplayConfigSetDeviceInfo` can reject packets; the
  tool must surface those Win32 results.

The tests `Test-StudioDisplayRepairFlow.ps1`,
`Test-StudioDisplayRepairGuard.ps1`, `Test-StudioDisplayAutomation.ps1`,
`Test-StudioDisplayPanelState.ps1`, `Test-StudioDisplayTray.ps1`, and
`Test-StudioDisplayBrightness.ps1` check these rules on a simulated PC. Change
a rule and its test together.

Sources:

- Microsoft Support: [HDR settings in Windows](https://support.microsoft.com/en-us/windows/hdr-settings-in-windows-2d767185-38ec-7fdc-6f97-bbc6c5ef24e6)
- Microsoft Learn: [DISPLAYCONFIG_SDR_WHITE_LEVEL](https://learn.microsoft.com/windows/win32/api/wingdi/ns-wingdi-displayconfig_sdr_white_level)
- Microsoft Learn: [DisplayConfigSetDeviceInfo](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-displayconfigsetdeviceinfo)
