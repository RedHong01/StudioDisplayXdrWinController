# Changelog

## 0.2.0 - 2026-12-31

- There is a setup program now, a single file. It installs and updates the
  controller and says with every step what it does. Windows lists the controller
  among its installed apps, and `Uninstall` there removes all of it: the files,
  the settings, the task, its entries in Windows, and, if you want, the monitor
  driver that a repair has installed. It needs Windows 11, version 24H2 or later.
- After the installation, a small sheet above the taskbar points at the `^` behind
  which Windows puts the icon, or at the icon itself if it stands on the taskbar.
  It also comes when an account starts the tray for the first time. Where it would
  cover the setup window, it waits until that is closed.
- If you refuse the permission for the automatic repair at an update, the task of
  the earlier version is not used any more.
- Every window can be seen coming and going, unless Windows is set to show no
  animations.
- A new panel replaces the tray's long menu and its message boxes. It shows computer,
  cable, picture, HDR, and brightness keys as one line, where that line is broken,
  what to do about it, and whose turn it is. Click the icon to open it. It follows
  the colours, the contrast, the text size, and the motion settings of Windows.
  Everything works with the keyboard and can be read aloud.
- Panel, menu, window, and notices speak eight languages: German, English, Spanish,
  French, Korean, Japanese, and simplified and traditional Chinese.
- Both displays have a brightness slider of their own in the panel. While only the
  XDR is lit, a brightness key brings up a hint with its level.
- A repair has a window that shows its five steps. It can be ended at any moment
  and then writes back what it has changed. With a dark screen, hold the space bar
  for two seconds. A repair whose display was unplugged ends at once, an automatic
  one that leaves the screen black for three minutes does, too, and a second
  process ends one that hangs. The window can be minimised, and a notice then
  tells how the repair ended.
- After a repair with the lid closed, the panel does not ask you to open it.
- While the displays change, nothing moves in the windows, so a picture that
  Windows does not draw any further is a whole one.
- Some laptops come with a program, `OSDTpDetect.exe`, that recommends its colour
  correction after every brightness key. Its notifications are switched off once,
  with the switch in Settings; switched on again there, they stay on.
- A tray that gets stuck starts again by itself and says so. It notices when it no
  longer answers for 45 seconds, when its windows are no longer drawn, and when it
  does not get to its end. The next one goes on where that one was: a repair that
  you have ended stays ended, and a check that was under way is finished. The
  services of the brightness keys and of the screenshots start a tray that has
  disappeared. An icon that the taskbar has lost comes back.
- The tray asks once whether only the XDR should be lit or both displays. Until
  then it switches nothing off. A built-in panel that you light yourself stays lit.
- Automatic repair, the brightness keys, and the screenshot guard have switches
  that are remembered. So are HDR that you switched off, a resolution that you
  chose, and a trouble that you put up with. They used to be forgotten after a new
  connection or a restart.
- After a repair, the built-in panel is lit again if it was before.
- After the installation, the tray no longer asks for the permission of the
  automatic repair by itself. You give it in the panel when you want to.
- Notices carry the name of the tool and can be clicked. One comes before an
  automatic repair turns the screen black. The one at every start is gone.
- In the panel you choose how much one press of a brightness key changes the XDR:
  1, 2, 5 or 10%.
- A right click on the desktop offers `Studio Display`, too. In Windows 11 it is
  under `Show more options`, or appears at once with Shift.
- `Studio Display` in the Start menu opens the panel and starts the tray if it does
  not run. So does starting the tray a second time.
- The panel can have Windows look for a display that it does not find.
- Slow work, such as reading the brightness over USB, no longer holds up the tray.
- The reason why a brightness service did not start is in the log.
- Gone from the menu: refreshing only the display target, the two diagnostic
  tools, and the text about HDR and brightness. The scripts are still there.

- Separated the brightness of the built-in panel and the XDR. The mirror no
  longer writes the panel's level to the XDR on start, reconnect, or every two
  seconds while the XDR is away. Brightness keys set the built-in panel whenever
  it is lit, and the XDR by 5% per press while only the XDR is lit.
- Brightness keys no longer stop working on the XDR when the dark built-in panel
  is at 0% or 100%. The panel gets its own level back when it is lit again.
- A slider or a short power plan switch on the built-in panel no longer changes
  the XDR.
- The tray's external-display slider now also works while HDR is off.
- If an older Studio Display is connected next to the XDR, the brightness of the
  XDR is set, not that of the other one.
- When Windows' management service (WMI) hangs, the brightness keys and the tray
  wait for five seconds at most. A call used to block them for 20 minutes.
- A brightness key of an external keyboard is no longer lost when both brightness
  services use their common marker file at the same moment. A press that the
  keyboard reports twice within milliseconds counts once.
- A log that another program has open no longer ends the brightness services or
  a repair step, and no longer loses lines.
- `BrightnessKeyBridge.ps1` lost its option `-VerboseConsumerLog`, which wrote
  every key that was typed to a log.
- Added `Test-StudioDisplayBrightness.ps1`, which checks these rules on a
  simulated PC.
- Rewrote the screenshot guard. It reacts to keys and clipboard changes instead
  of a timer, no longer starts a PowerShell process every 20 seconds, and uses
  no processor time while it waits.
- `Win+Shift+S`, and `PrintScreen` when it opens the snipping overlay, lower the
  SDR white level at once instead of up to a second later. A picture taken that
  way is no longer altered. A selection of more than 2.5 seconds used to come
  out too dark.
- Pictures from `Alt+PrintScreen` are now corrected, also while the key is held
  down; they used to stay overexposed. Correcting a 5K picture takes less than
  0.1 seconds instead of about a second.
- A picture that is copied after a screenshot is no longer altered.
- A brightness key or the tray's slider counts during a capture, too. Each display
  gets its own SDR white level back, also after two quick captures, when another
  display refuses, when the guard was ended during a capture, and when the
  display was gone or came back at another port.
- The passive observer ends two minutes after the last repair, repair log line or
  display change. Almost half of its runs used to last 20 minutes, because the
  tray's own log was never quiet. Late and repeated repairs are still recorded
  to their end.
- One look of the observer takes about 40 ms instead of two seconds. It no longer
  starts a PowerShell and lists all devices every ten seconds, and its report has
  a snapshot only when something changed.
- The observer's report also has the tray's decisions and the steps of the native
  HDR recovery. It keeps Chinese text, no longer loses lines while a virus
  scanner reads it, and knows the idle time after 25 days without a restart.
- The brightness key trace no longer records normal typing. It used to write the
  code of every key to a file that stays on disk, so a password typed meanwhile
  could be read from it. The window now says what is recorded. Old files named
  `StudioDisplayBrightnessInputTrace-*.log` in the `reports` folder can still
  hold typed keys and should be deleted.
- When another program has the trace's log open, the trace no longer ends and
  still passes every key on.
- Added `Test-StudioDisplayScreenshotGuard.ps1` and
  `Test-StudioDisplayDiagnostics.ps1`.
- Fixed the installer deleting the auto-start entries of all other programs.
  Every installation until now emptied the user's Windows `Run` key first.
- The installer checks all files before it stops the old version, never
  interrupts a running repair, and changes nothing when the old version cannot be
  stopped. It leaves one auto-start entry of its own instead of two, and a repair
  task that the user disabled stays disabled.
- The controller no longer mistakes another program for its tray or a worker
  after Windows reused a process id, and never ends such a program.
- Stopping also works while the tray runs with administrator rights, includes
  the screenshot guard, and says so when something is still running.
- All scripts now start from a user folder with spaces or square brackets, and
  repair tools also from one with non-ASCII characters.
- A repair step that times out is ended together with the programs it started.
  Before, the Apple USB step went on in the background during the next steps.
- Stopping brightness control or the screenshot guard in the tray menu lasts
  until it is started again. The tray used to restart them after three seconds.
- The tray starts its workers together and without freezing its menu. It also
  restarts them after a repair, so that they keep the tray's own rights.
- A tray with administrator rights that starts before the taskbar gets its icon,
  too.
- An error that ends the tray is shown and logged. Before, the icon was missing
  without a word.
- The HDR identity rollback tool is no longer installed or released.
- Registering the repair task removes `StudioDisplayHotPlugHdrRecovery`, a task
  of an earlier version whose script no longer exists.
- The tray, its workers and the repair no longer run with the low priority of a
  scheduled task. After a sign-in task had started them, a brightness key could
  take more than half a minute on a busy PC.
- Added `Test-StudioDisplayLifecycle.ps1`.
- HDR recovery also works with the laptop lid closed. Before, it ended at once
  with an error because it could not use the built-in panel.
- The repair changes only what does not work. It no longer reinstalls the monitor
  driver in every run, and it restarts the display's Apple USB interfaces only if
  the brightness cannot be read. That step took 96 seconds on average and never
  brought HDR back.
- The repair waits for the display instead of for fixed times, and reads its
  state within milliseconds.
- The tray's menu no longer freezes every six seconds, and the tray no longer
  starts a new process for every check of the display. While it can only wait for
  a new connection, it looks at the display ever more rarely.
- A state that Windows does not report clearly no longer starts a repair.
- Automatic repair pauses while the screen is off, runs at most 8 times within an
  hour, and waits after Windows went down during a repair. A repair that could
  not do anything no longer uses up a try.
- While the PIN page or a UAC prompt is open, Windows refuses to change the
  layout, the resolution, and HDR. The tray now waits until it is gone instead of
  using up its tries.
- HDR recovery also works with a Turkish or Azerbaijani regional format.
- A resolution or HDR setting that the user or a game changes stays as it is.
- One notice tells how an automatic repair with a black screen ended.
- The repair of HDR from the menu also works while the built-in panel is lit. It
  used to end at once.
- If the screen stays black after the first restart of the display link, the
  repair restarts it a second time.
- The simple mode that `Space` chooses in the progress window waits up to a minute
  for the XDR and never changes the resolution of the built-in panel. The tray
  leaves it alone until the display is connected again.
- Windows no longer skips the monitor driver when it is installed twice on the
  same day.
- A repair task that the user disabled stays disabled.
- The one-click repair no longer starts a second repair if the automatic one
  began while its question was open.
- `Refresh-StudioDisplayXdrLink.ps1` never sends the graphics reset hotkey and
  never opens the Windows projection window. Its options `-SkipGraphicsHotkey`,
  `-AllowGraphicsHotkey` and `-AllowDisplaySwitchRefresh` are gone, and so is
  `-IncludeDxDiag` of `Set-StudioDisplayHdrState.ps1`.
- The controller's log starts a new file at 8 MB and keeps one old one. Of the
  automatic repair reports, the newest 50 of each kind stay.
- `Test-StudioDisplayHotplugAutomation.ps1` tells what you have switched off in the
  panel, or a second lit display that you want, as information and not as a fault.
- `Test-StudioDisplayHotplugAutomation.ps1` checks the installed controller and
  the display in two seconds and tells the result in plain words. It replaces
  `Test-StudioDisplayOfflineMaintenanceGuards.ps1`, which is gone.
- Added `Test-StudioDisplayRepairFlow.ps1`, `Test-StudioDisplayAutomation.ps1`
  and `Test-StudioDisplayTray.ps1`. They run the repair, the automatic part and
  the tray menu on a simulated PC.

The entries below are from August 2026, while the repair was being developed.
Where they differ from the ones above, the ones above apply.

- Merged the local Studio Display manager worktree with the historical
  `StudioDisplayXdrWinController` GitHub repository without force-pushing or
  discarding release assets, so the cloud repository can carry the latest repair
  logic plus README/docs/release tooling in one history.
- Made HDR monitor-identity rollback opt-in. When the controller is already in
  the Apple USB reboot-required gate, automatic repair now preserves the current
  monitor identity and skips driver delete/reinstall churn instead of attempting
  aggressive HDR rollback.
- Cleared stale `StudioDisplayLastFailureState.json` after a real Studio Display
  disconnect/reconnect or sleep-time physical re-enumeration, allowing the next
  automatic pass to perform one fresh conservative repair instead of immediately
  reusing an old Apple USB reboot-required failure as a blocker.
- Added a shared `StudioDisplayPhysicalReenumerationState.json` marker. The tray
  records true disconnect/reconnect/resume evidence, and offline auto-repair
  workers use that newer marker to clear stale HDR physical gates before running
  one fresh conservative pass.
- Extended the Apple USB/HID repair wait and added repair-log quiet settling
  before failure-state classification. This prevents a timed-out USB helper from
  saving `AppleUsbRebootRequired=false` moments before late `pnputil 3010`
  evidence arrives.
- Preserved existing last-failure evidence while the HDR physical re-enumeration
  gate is active, so a preflight-only skip cannot erase the repair log that
  explains why the controller is waiting.
- Blocked deep repair directly from a persisted Apple USB reboot-required gate
  even when a transient probe is partially degraded, preventing direct launcher
  calls from surfacing UAC/elevation prompts while the controller is waiting.
- Installed `HdrScreenshotGuard.ps1` through the release installer so fresh
  GitHub clones match the local running controller component set.
- Recovered brightness worker lifecycle management from stale/no-pid mutex
  states. The tray and integrated repair can now adopt uniquely identifiable
  `SystemBrightnessMirror`/`BrightnessKeyBridge` workers, avoid duplicate
  launches when only a mutex is visible, and reclaim orphaned workers during a
  brightness restart or full 5K/HDR repair transaction.
- Added a hot-plug automation verification tool. `Test-StudioDisplayHotplugAutomation.ps1`
  audits the tray workers, scheduled elevated repair task, Boot Camp-style
  `code=0` recipe, HDR/5K/brightness gates, and can optionally run the scheduled
  task after the launcher preflights and skips disruptive repair when already
  healthy.
- Added a passive hot-plug observer. The tray now starts
  `Watch-StudioDisplayHotplugAutomation.ps1` on reconnect, startup, resume, and
  topology-change events; it records stage/decision snapshots, 5K mode-table
  state, HDR gate state, Apple `VID_05AC&PID_1116` `MI_08`/`MI_09` failed-start
  evidence, brightness worker state, and user-input overlap as correlation-only
  data without intervening in the display pipeline.
- Clamped the HDR-gate retry counter when persisting/restoring backoff state, so
  logs no longer report impossible counts such as `3/2` after a transient 5K
  mode-table repair re-enters the same HDR capability-gate failure.
- Added a post-link Boot Camp-style mode-table rebind. If hot-plug starts before
  active `MS_0001` exists, the integrated repair no longer misses the monitor-INF
  refresh opportunity; once `MS_0001` becomes active and is bound to the custom
  Boot Camp-style INF but Windows still exposes only a low-resolution mode table,
  the repair performs one controlled INF rebind and USB4/monitor refresh before
  giving up on 5K60 enumeration.
- When the manual progress window's `Space` fallback is used, the tray now treats
  that as an explicit temporary-visible state. The main repair entry is relabeled
  to rebuild from fallback back into the Boot Camp-style `5120x2880@60` HDR
  pipeline, and the fallback marker is cleared only after final 5K60/HDR/brightness
  probes pass.
- Retargeted XDR link refresh and external-only repair to the stable
  Boot Camp-style `5120x2880@60` HDR pipeline. `5120x2880@120` remains a
  diagnostic probe, but its absence no longer becomes the deciding target for the
  public repair transaction.
- The integrated repair now rebuilds the Boot Camp-style monitor-INF transaction
  when active `MS_0001` is already bound to the custom INF but Windows still
  exposes no enumerated 5K60 mode table. This targets the "desktop is 5K but
  games still see 1080p/3K" half-restored state directly.
- Collapsed the default hot-plug HDR strategy onto a single Boot Camp-style
  `MS_0001` pipeline. Generic/Digital Flat Panel fallback is now treated as
  diagnostic-only for HDR, while active `MS_0001` sessions must bind to this
  project's Boot Camp-style `oem*.inf` with HDR EDID metadata before HDR packets
  are sent.
- Added a Boot Camp-style identity settle gate before HDR repair. This prevents
  the faster Microsoft `monitor.inf` fallback from winning the hot-plug race and
  leaving Windows at stable 5K60 but `HighDynamicRangeSupported=False`.
- Removed the HDR identity rollback experiment from the installed controller
  and release package. It remains source-tree diagnostic material only, so the
  shipped tool exposes one working recovery pipeline instead of two competing
  monitor-identity strategies.
- Added manual repair audio feedback and a Space-key escape hatch. While the
  Boot Camp-style identity is being rebuilt, the progress window plays periodic
  system sounds; pressing Space stops the full HDR wait and applies a quick
  visible external fallback that can later be replaced by the tray's
  Boot Camp-style 5K60 HDR rebuild.
- Persisted the known-good `code=0` recovery baseline from the auto-repair
  launcher. When final independent probes confirm current 5K, enumerated 5K60,
  HDR supported/active, and readable Studio Display HID brightness, the
  installed controller now writes `StudioDisplayKnownGoodState.json` with the
  exact recovery recipe so future hot-plug debugging and automation use the same
  success gates instead of relying only on transient logs.
- Persisted `StudioDisplayLastFailureState.json` when automatic repair does not
  reach `code=0`. Stable 5K60 plus `HighDynamicRangeSupported=False` is now
  classified separately, and logs that still show Apple `VID_05AC&PID_1116`
  `MI_08`/`MI_09` failed-start interfaces are tagged as a reference-mode USB
  gate instead of causing blind repeated HDR packet attempts.
- Fixed the Boot Camp-style fallback preflight so `monitor.inf` entries under
  `pnputil`'s `Matching Drivers` list no longer count as the active binding when
  the current `Driver Name` is this project's installed `oem*.inf`. This
  prevents a stable 5K `MS_0001` session with full HDR EDID metadata from
  re-running the monitor-INF transaction.
- Stopped default integrated repair from automatically enabling WCG fallback
  when the HDR gate is closed. WCG remains available only through explicit
  `-AllowWcgFallback` diagnostics, so a failed HDR recovery cannot silently
  convert the session into WCG and then be mistaken for HDR.
- Reconnected the Boot Camp-style monitor fallback to the unified repair
  pipeline. If the active `MS_0001` display falls back to Microsoft
  `monitor.inf`, loses the generated monitor driver package, or exposes only a
  128-byte EDID without HDR static metadata, the integrated repair now
  automatically reinstalls the signed monitor INF before USB4 retraining,
  5K60 validation, HDR activation, and brightness validation. The tray also
  bypasses the 5K mode-table backoff for this specific missing-driver state so
  hot-plug automation can recover instead of waiting forever on a stale
  1080p/HDR-gate failure.
- Kept the Boot Camp-style monitor installer from reporting failure when its
  post-install native-mode guard runs before USB4 retraining has refreshed the
  Windows mode table. The installer now logs that transient guard failure as a
  warning and leaves final 5K/HDR validation to the integrated pipeline.
- Added controlled HDR identity rollback tooling for the `MS_0001` monitor path.
  The new script removes only this project's Boot Camp-style monitor INF
  packages, lets Windows rebind through `monitor.inf`, verifies 5K60/HDR, and
  restores the 5K60 fallback if resolution regresses.
- Tightened auto-repair success semantics: the launcher now refuses `code=0`
  unless final independent probes confirm 5K60 current/enumerated, HDR supported
  and active, and Studio Display HID brightness readable. WCG fallback is logged
  as WCG, not HDR. The launcher also has a `-ValidateOnly` mode for
  non-disruptive final-state checks.
- Hardened resolution/HDR output parsing to single-line anchored matches so
  multi-line PowerShell output cannot accidentally satisfy the HDR gate.
- Stopped the default HDR-gate recovery path from switching strategies after a
  Boot Camp-style failure. Historical logs now show Generic/Digital Flat Panel
  can preserve 5K60 while still leaving `HighDynamicRangeSupported=False`; the
  default path therefore keeps the Boot Camp-style `MS_0001` identity as the
  single HDR pipeline and records/backoffs gate failures instead of alternating
  between competing monitor identities.
- Fixed automatic hot-plug repair getting stuck in repeated HDR-gate retries
  after 5K60 was already restored. The tray now classifies stable 5K60 plus
  `HighDynamicRangeSupported=False` as an HDR capability-gate block, backs off
  instead of looping deep USB4/HDR repair, and clears that block on fresh
  Thunderbolt reconnect, power resume, or a successful HDR probe. The backoff
  is persisted locally so restarting/reinstalling the tray does not immediately
  repeat the same failed HDR-gate transaction.
- Coalesced topology/lid-state events that arrive while the elevated integrated
  auto-repair task is already running. The controller now attaches to the
  current transaction instead of resetting `integratedRepairInFlight`, launching
  another topology pass, or submitting another scheduled-task run.
- Removed the remaining split-pipeline tray and hot-plug paths. Direct
  external-only/link-refresh tray buttons are gone, and reconnect/resume/topology
  events now queue the integrated topology/5K/HDR/brightness transaction instead
  of running a standalone topology repair first.
- Removed the Discord microphone helper from the public controller, installer,
  and release list. App-specific helpers stay out of the open-source package;
  game/display issues are documented through generic diagnostics instead.
- Simplified the tray menu information architecture. The primary menu now keeps
  the daily one-click repair visible while grouping brightness service controls,
  HDR/brightness context, permission repair, logs, and diagnostics into focused
  submenus.
- Fixed installer handling for the elevated hot-plug auto-repair task. The
  installer now verifies an existing task before registering, automatically
  launches a UAC registrar when a non-elevated install needs to create or repair
  the task, waits for completion, and validates success through Task Scheduler
  or the registrar log instead of emitting a misleading warning every install.
- Added one-click repair preflight and skip logic. The tray now skips the full
  repair when 5K60, HDR active, brightness workers, and hardware brightness HID
  are already healthy; it only restarts brightness workers when that is the sole
  missing piece; and it asks for UAC immediately before a deep USB4/HDR/HID
  repair is required.
- Extended the same stable-5K60 skip guard to tray startup and hot-plug
  topology repair, so reconnect/startup does not bounce through the 2K safety
  stage when the Studio Display is already the only active 5K60 screen.
- Hardened the progress and integrated repair scripts. The progress window now
  follows the actual repair child process instead of waiting forever for a
  missing final log line, and the integrated repair skips already-satisfied
  external-only/5K/HDR stages to avoid unnecessary black screens.
- Fixed brightness worker false positives caused by orphan mutex holders. The
  brightness mirror and key bridge now return a non-zero duplicate-instance
  exit code, and the tray logs worker startup failures with exit code, pid-file,
  and mutex state so stale hidden workers can be diagnosed instead of silently
  blocking mouse brightness keys.
- Added a 5K mode-table backoff for degraded Thunderbolt sessions. If the
  elevated repair finishes while Windows still exposes only a non-5K/1080p mode
  table, the tray now records a local block state and waits for a fresh
  reconnect, power resume, or successful 5K probe instead of repeatedly
  restarting the Apple USB4 router every repair cycle.
- Hardened brightness worker adoption and installer cleanup. The tray now
  treats an existing mutex owner as an already-running brightness worker instead
  of spawning duplicates, and the installer attempts to stop orphaned
  controller-owned PowerShell workers even when their pid files are missing.

## 0.1.12 - 2026-08-07

- Renamed the public app/package branding to `Studio Display XDR Win
  Controller` while keeping existing internal install paths and mutex names for
  upgrade compatibility.
- Added `Publish-GitHubRelease.ps1` for authenticated GitHub Release uploads.
- Tightened `.gitignore` so local signing certificates and related private key
  material cannot enter the public repository.
- Moved per-game resolution repairers out of the public integrated repair and
  release bundle. The public package now ships a generic game-resolution
  troubleshooting method instead of hard-coded game config writers.
- Collapsed runtime automation into one installed controller. The brightness
  mirror and brightness-key bridge now run only as `Studio Display XDR Win
  Controller` workers, and the standalone bridge/system-mirror/studio-brightness
  startup paths are treated as legacy cleanup targets.
- Added a progress-window host for the unified repair flow so topology, USB4,
  5K ladder, HDR, and brightness recovery show stage feedback before expected
  display flashes or temporary black screens.
- Added an on-demand elevated auto-repair task for Thunderbolt hot-plug
  recovery. The tray watcher now starts that task for background 5K/HDR
  restoration and keeps HDR pending until live probes verify 5K60 plus HDR,
  instead of clearing cooldown as soon as a repair process is launched.
- Added a one-time UAC permission bootstrap for the auto-repair task. If the
  elevated task is missing, the tray can launch the task registrar through UAC
  and then retry automatic hot-plug repair after registration.
- Changed automatic topology/link repair to avoid `DisplaySwitch.exe` and the
  graphics reset hotkey by default. Background repair now prefers SetDisplayConfig,
  PnP rescan, monitor restart, and Apple USB4 router retraining so Windows'
  projection UI is not pulled over the foreground app.
- Added SDR white-level reporting to the Advanced Color probe so HDR-on
  brightness diagnostics can distinguish Apple HID hardware brightness from
  Windows' external-display SDR content brightness/paper-white setting.
- Added `Trace-StudioDisplayBrightnessInput.ps1` and a tray menu entry for
  tracing mouse/keyboard brightness input. This confirmed Logitech-style
  brightness buttons can bypass Raw Input and low-level hooks while still
  changing Windows' internal brightness through WMI, so the WMI mirror path is
  treated as the supported route for those devices.
- Added lid-state topology guidance: Thunderbolt attach while the laptop lid is
  closed can enumerate differently from attach-then-close, so repairs must
  target Apple USB4/HID/EDID evidence instead of trusting display ordinals.
- Added external-only topology enforcement for Studio Display XDR connect,
  startup, sleep/resume, and lid-close topology changes before any HDR repair.
- Added Studio Display XDR detection for PID `1116`, USB4 router evidence, and
  the expected `5120x2880@120` native mode.
- Fixed Studio Display XDR brightness control by binding HID device interfaces
  to the matching Apple display device instead of mixing SetupAPI enumeration
  indexes, and by using the display's advertised brightness logical range.
- Removed the non-brightness Studio Display XDR HID fallback so brightness
  changes only write the advertised luminance usage and do not disturb
  HDR/reference-mode state.
- Fixed brightness-key bridge updates so installing a new helper stops the old
  bridge process before copying the XDR-capable HID helper and restarting.
- Improved brightness-key bridge install diagnostics so a missing PID file no
  longer hides an already-running bridge instance held by the named mutex.
- Fixed the brightness-key bridge stop script so it no longer collides with
  PowerShell's read-only `$PID` variable, and added raw keyboard fallback
  support for F14/F15 brightness keys with optional F1/F2 capture.
- Changed brightness-key handling to use press/release state tracking so one
  physical brightness-key press applies exactly one 10% step instead of
  repeating while the same key is held down.
- Added `Refresh-StudioDisplayXdrLink.ps1` plus tray menu entries for normal
  and elevated Studio Display XDR link refresh.
- Added `Apply-StudioDisplayEdidOverride.ps1` for the `DISPLAY\MS_0001`
  fallback path, including optional HDR10 metadata patching, effective EDID
  cache synchronization, and rollback.
- Added `Install-StudioDisplayBootCampStyleMonitorDriver.ps1` to generate and
  optionally install a Boot Camp-style Monitor INF for `MONITOR\MS_0001`, with
  5K60 plus HDR metadata embedded through `EDID_OVERRIDE`; the installer can
  now create and trust a local signing certificate when Windows rejects an
  unsigned monitor INF.
- Fixed the Boot Camp-style monitor INF generator to prefer the Apple
  `APPAE3A` source EDID instead of re-packaging the `MS_0001` target-effective
  fallback EDID by default.
- Added `Get-StudioDisplayAdvancedColorState.ps1` for read-only Windows
  DisplayConfig Advanced Color/HDR state probing, with dxdiag fallback for
  Windows 11 DDisplay paths that return Win32 error `31` despite active HDR.
- Fixed the Advanced Color probe structure/header layout for Windows 11
  DisplayConfig calls and added `Set-StudioDisplayHdrState.ps1` for explicit
  HDR/WCG state attempts.
- Retired the Zenless Zone Zero and The Alters public repair scripts in favor
  of the generic game-resolution troubleshooting method.
- Added `Repair-StudioDisplayIntegrated.ps1` plus a tray entry for the safe
  5K/HDR/brightness/game repair order.
- Added `docs/Integrated-Repair-Rules.md` to lock in the repair ordering rules
  for HDR, USB4 re-enumeration, brightness, and game-cache fixes.
- Hardened the integrated and XDR link refresh paths so non-elevated repairs
  do not run DisplaySwitch-only fallback when the Studio Display mode table is
  missing, and so external-mode repair refuses to target the internal panel
  when Apple display evidence is absent.
- Hardened integrated HDR repair so it requires an enumerated Studio Display
  5K60 mode table before writing HDR state, avoiding WCG-only fallback when the
  desktop is 5K but Windows still exposes only a low-resolution mode list.
- Replaced the earlier "do not refresh Boot Camp-style by default" experiment
  with the current single-pipeline rule: active `MS_0001` repair must converge
  on the Boot Camp-style monitor identity before HDR, while Generic/Digital
  Flat Panel fallback remains diagnostic-only.
- Changed external-mode repair so `CDS_TEST`-accepted 5K modes are diagnostic
  only by default. `5120x2880@60` must be in the enumerated mode table before
  HDR and game-mode-list repair can be treated as successful.
- Fixed lid-closed/external-only brightness startup by treating internal WMI
  brightness `0%` as an internal-panel-off sentinel. The mirror now preserves
  the current Studio Display HID brightness, or falls back to a visible `70%`,
  instead of dimming the external display to black.
- Updated HDR probing and setting to include dxdiag `Active Color Mode`
  verification and to report rejected HDR packets as failures instead of
  silently treating WCG as HDR.
- Hardened integrated brightness validation so missing Apple HID devices do not
  trigger bridge recovery while the Studio Display itself is not enumerated.
- Fixed integrated brightness recovery so it no longer passes an unsupported
  `-StepPercent` parameter to the brightness-key bridge installer.
- Updated the integrated repair order so brightness mirror/key bridge services
  are paused before Boot Camp-style EDID/HDR/USB4 repair and restored only
  after display re-enumeration and HDR attempts complete.
- Added `Remove-StudioDisplayLocalSigningCertificate.ps1` to remove the local
  driver-signing certificate created by the monitor INF fallback.
- Added an optional `-RestartAppleUsb4Router` deep refresh step so Windows can
  retrain the Studio Display XDR USB4 link after monitor INF/EDID changes.
- Added a native-mode guard so the resolution repair tool refuses to treat
  `1920x1080` fallback modes as a successful repair.
- Removed direct tray buttons for applying/rolling back HDR EDID fallback and
  Boot Camp-style monitor-driver installation. Those scripts remain explicit
  advanced CLI fallbacks, but the tray keeps one transaction-safe repair path.
- Retired Overwatch-specific fullscreen profile automation in favor of the
  generic game-resolution troubleshooting method.
- Expanded gaming diagnostics with monitor identity, EDID cache, maximum
  enumerated display mode, HDR EDID metadata decoding, and Apple display USB4
  evidence.
- Added Discord + Studio Display + Overwatch stability diagnostics.
- Added a dry-run-first Discord settings helper for gaming stability testing.
- Added troubleshooting documentation for Discord voice, 5K fullscreen, and
  Studio Display Thunderbolt/USB audio interactions.

## 0.1.0 - 2026-06-19

- First open-source packaging of the Studio Display Windows toolset
- Added `Install-StudioDisplayTools.ps1` as a one-shot installer
- Added `Build-Release.ps1` for GitHub release ZIP creation
- Converted Overwatch helper scripts to auto-detect the current user SID
- Converted Overwatch helpers to auto-detect common `Overwatch.exe` install paths
- Updated repository docs, license, and ignore rules for public distribution
