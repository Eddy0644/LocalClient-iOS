# App-side unit tests

What each app-side test target pins, and what it shows about running app code in a test process. Run one
with `Make.py test --target <label>` (root `CLAUDE.md`, "Running tests").

`//submodules/TelegramCore:LocalPrivacySettingsTests` covers local presentation policy without altering raw server
state or actual Premium messaging rights, including activity delivered through the real state-replay/Postbox path.
It also exercises the real account presence manager: persisted startup, live toggles, foreground/background changes,
account isolation, cancellation of online requests/refreshes, and coalesced activity-triggered offline updates.
`LocalPrivacyTrafficTests` checks a live Contacts subscription across a batch that changes mutual flags in both
directions without changing the contact list. It also covers missing peer records, edits during a refresh, partial
user updates and keeping cached relationships after a failed or unchanged response.
It uses real Network serialization with ScriptedServer to check receipt cancellation and
no replay after disabling protection, and real Postbox for local content consumption, view-once expiry, resumed
ordinary receipts, and persisted schedule rebasing after uploads. Send Now must omit the automatic schedule for
the whole batch but leave manual dates, repeat periods, paid authorization and later delayed sends intact. These are deterministic transport regressions,
including actual Account enqueue/PendingMessageManager sends with their serialized scheduled date, scripted
scheduled-message acknowledgements persisted in ScheduledCloud, unchanged manual schedules, and unsupported bot sends
failing without an immediate RPC; not authenticated Telegram-server
acceptance. Queued secret-chat receipts cover all five protocol layers: mutable layer-8 receipts are removed,
sequence-based receipts retain their allocated slot as a persistent protocol noop, and already frozen operations
remain unchanged. Disabling protection does not restore a suppressed receipt. The hosted Core target also exercises shared-defaults migration and
live Darwin notifications between store instances; it does not claim two extension processes were launched.
The shared StateSyncFixture waits for AccountManager initialization, including its atomic-state write, before any
test can remove storage; draining Postbox or MediaBox does not drain that separate queue. Traffic tests additionally
finish queued transactions and cancel remaining pending sends during teardown. Failed CI policy tests preserve raw xcresult directories as well as
the test log and outputs archive, since a native crash can prevent the archive from being finalized.
CI builds the focused targets first and exports their generated launchers and dereferenced runfiles. Separate fresh
free macOS jobs for Core acceptance, iPhone window geometry, send completion, presentation, lists, both recorded surfaces, and iPad
window geometry restore only their own launchers and runfiles and invoke them through `build-system/run_prebuilt_ios_test.py`.
No compiler or Bazel server runs on that test machine, and the retained artifact permits rerunning only the failed test
job. All independent focused checks still run after a failure; any failure blocks the separate device archive job.
Compilation, device packaging and iPhone/iPad window geometry retain `versions.json`'s Xcode 27.1 on
`xcode-27`; both window geometry jobs use the preinstalled iOS 27.0 runtime. The other execution workers use
`macos-26`, Xcode 26.6 and the preinstalled iOS 26.5 runtime; every prebuilt invocation selects its execution
toolchain explicitly.
Host search indexing is disabled and verified on `/` and `/System/Volumes/Data` before
restoring the large runfiles tree, without deleting an index or modifying mounted simulator volumes. The full hosted
local-policy target, menu/contacts/Stories decisions, the recorded controls surface, the original window and send
cases and both recorded chat backends gate the device archive. The temporary resource experiment's
50%-idle criterion is not a release requirement or a claim of CPU headroom; its failed outcome remains preserved.
This keeps compiler/server memory and post-build machine state separate from native test execution;
medium/large target deadlines remain 300/900 seconds. Send completion uses native
hostless XCTest because its state and codec tests need no application lifecycle. Hosted targets retain the runner's
default 150-second startup watchdog. No assertion failure is retried.
The expanded Core target follows [the unchanged-binary control 52163603249](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/52163603249).
The same run-43 archive on Xcode 26.6 / iOS 26.5 passed 58 hosted cases and six hostless inline cases. The Xcode 27
Core jobs in runs 42 and 43 exceeded the job limit without retaining complete test logs. This does not establish
whether those workers reached a particular assertion. The diagnostic run cannot substitute for a release run.
The earlier, smaller Core selection followed [the unchanged-binary control 49127239852](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49127239852):
all 11 hosted traffic cases and six hostless inline cases passed on Xcode 27.1 / iOS 27.0. Under Xcode 26.6 / iOS 26.5,
both the formal run 49111704702 and diagnostic run 49125185166 exhausted startup without beginning a traffic case;
the latter still passed both UI backends. This supports restoring only Core's previously successful execution
environment, not a claim identifying the internal cause of Xcode's startup stall. No application, fixture, assertion,
test selection or deadline changes accompany it; a fresh complete canonical run is still required for delivery.
The iPad cohort follows [unchanged-binary control 49159150324](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49159150324):
the exact run-38 artifact and source checkout passed all ten iPad cases on Xcode 27.1 / iOS 27.0 in 1.004 seconds.
Two fresh Xcode 26.6 / iOS 26.5 workers in formal run 49142237920 did not finish the target. The second began its
suite 151.197 seconds after the launcher's invocation, passed two cases in the native Session log, and was interrupted
by the unchanged 150-second startup watchdog. This supports selecting the successful execution cohort, not a claim
that an assertion failed, that the watchdog was extended, or that memory pressure caused the slow bootstrap.
The one-off observation changes neither the canonical release gate nor its requirement for a fresh complete run.
The iPhone window cohort follows [unchanged-binary control 49173436892](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49173436892):
the exact run-39 artifact and source checkout passed all ten phone cases on Xcode 27.1 / iOS 27.0 in 3.544 seconds.
The downloaded artifact's SHA256 was `d2cbe756b471b0a15e2c6bdf1432575ecf5205c3d7d946b28021986d49cd8f2a`.
Formal run 49160240584's Xcode 26.6 / iOS 26.5 phone worker never began a case: the stock startup watchdog interrupted
its first launch, and the 300-second outer bound ended its second attempt while the native Session log still showed
installation of `DisplayAccessibilityTestHost.app`. Its screenshot remained on SpringBoard. The control changes
only the execution cohort, not the application, test selection, launcher, or deadlines. It is functional acceptance,
not proof of a quiescent host or the bootstrap stall's internal cause; even its pre-test process snapshot reached the
existing 15-second diagnostic bound. The one-off observation workflow is retired after retaining its native evidence.
The wrapper supplies the Bazel runfiles/test-output environment and preserves native exit status.
Timeouts terminate the launcher's process group, including surviving descendants. Memory/process snapshots, bounded
simulator logs and stack samples accompany failures in `policy-failure-<suite>-<run>`, including the chat surface's
native runner diagnostics independently of its recorded `chat-lifecycle-proof-<run>` artifact.
The bounded failure log includes InputUI, keyboard/TextInput services and InputUI's RunningBoard lifecycle; collection
runs after the test, not as an in-flight observer.
Hosted Core traffic and the hostless inline-result target retain separate results. This execution
isolation follows pre-test startup failures, not a claim that memory pressure was proven to cause them. The instrumented
same-machine attempt reached only host installation before its deadline, with empty app output and timeouts even in
`ps` and simulator screenshot collection; it did not exercise the application's behavior.
The Display test host adopts the UIWindowScene lifecycle: iOS 27 otherwise traps before XCTest connects, in
`UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`. The inline-result fixture initializes the production
Postbox type registry itself, so its round-trip checks do not depend on another test class running first. Each native
host has its own machine and simulator: sequential iPhone hosts also hit the startup watchdog after Core checks,
while the independently hosted iPad geometry target passed. These startup failures contained no test assertions;
neither target deadlines nor application behavior are changed to accommodate them.
`//submodules/TelegramCore:ChatContextResultWidgetTests` contains the six unchanged inline-result model, codec and
message-construction tests. They require no application or Darwin IPC and run through the native hostless runner,
not a second launch of LocalSettingsHarness. In [run 48996174204](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48996174204),
all 11 traffic tests passed, but the subsequent hosted inline invocation exhausted its startup watchdog before any
host launch or test case. Removing that unnecessary host avoids this orchestration path; it does not establish why
Xcode was slow. Lifecycle/notification-dependent privacy tests remain in the hosted target, with unchanged assertions.
The bounded [startup diagnostic run 49010936537](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49010936537)
reused the unchanged run-31 binaries and original hosted filters: all 11 traffic and six inline tests passed. Neither
invocation reached the 120-second sampling threshold before its test suite started, so no pre-timeout stacks were
captured. This does not identify the intermittent startup failure's cause; the one-off workflow was removed afterward.
`//submodules/TelegramStringFormatting:TelegramStringFormattingTests`, filtered to `PresenceActivityTests`, covers
the resulting online window and refresh deadlines without constructing app strings.
`//submodules/SettingsUI:SettingsUITests`, filtered to
`LocalSettingsStringsTests`, covers the built-in Chinese/English language selection and peer-count forms.
These targets use the iPhone 17 / iOS 27.0 runner. They do not prove an authenticated Contacts screen or device launch.

`//Tests/LocalSettingsHarness:LocalSettingsUITests` uses an isolated loginless app with the production settings
renderers and local preference store. The CI wrapper `build-system/capture_local_settings.sh` records the owned
simulator at its native variable frame rate during the test and preserves visual evidence in the
`local-settings-proof-<run>` artifact. Evaluate the recorded frames, not just the test result: the Local Privacy entry
should be visible without scrolling, opening and closing the page should not clip or duplicate rows, and all six
privacy switches should remain visible and update independently in English/Chinese and light/dark appearances. Fixture
settings rendering is not evidence of an authenticated account or an iOS 15 device launch.
The release run selects `LocalControlsUITests`: four Chats taps must stay put, and bursts of five, eight, nine or
ten must open one Local Privacy page. Check the live story header, Send Now menu, profile rating, Money balance and mutual flags
before and after changing settings. The tab controller, menu, header and contact rows are production components;
the sample data, long-press source and action readout are fixtures. Network serialization is tested separately.
The exporter works on a writable copy of Bazel's read-only xcresult, retaining the original test failure status.
Failed runs preserve the result bundle, accessibility tap coordinates, and native touch-routing diagnostics; these
observations do not change the switch or write preferences on the test's behalf.
Switch interactions use one stationary 200ms physical press at the native switch, not retries, accessibility
activation, dragging, or direct preference writes. An isolated iOS 27 UIKit probe reproduced ignored short
synthetic taps without Telegram code; 100ms also failed once in the production-rendering host. This is an input
choice, not a longer assertion deadline or a claimed UIKit timing threshold. Touch timestamps and recognizer
states are retained for failed interactions. The plain UIKit host explicitly supplies the status-bar style for
its selected theme instead of relying on the production window's status-bar forwarding.
The workflow explicitly presents its owned device in Xcode 27's Device Hub via `devices://device/open?id=<UDID>`;
`simctl bootstatus` alone only waits for a headless boot, not a presented display.
Recorder startup is limited to five minutes; cold post-build initialization has exceeded three minutes. Shutdown
is bounded. An early exit (for example a simulator reboot before a test launches) or forced recorder termination
fails evidence capture. Phase markers and errors remain in the job log.
The expanded UI target has a 15-minute Bazel limit: six independent switches in the language/theme matrix,
persistence checks and eight member-presence variants share one target deadline. Per-control deadlines are unchanged.
The UI step has a 35-minute deadline and uploads available evidence even when cancelled; optional touch-log
collection runs only after retaining test evidence and has a 30-second deadline.
Startup failures retain native recorder/service stack samples, memory and process snapshots, booted-device state,
and screenshots where available. Each diagnostic command has a 15-second deadline; diagnostics never turn a failed
recording into a passing UI check.

`MemberPresenceUITests` additionally renders the production basic-group members pane/search and profile-header item
over a real local Postbox. Native/selected approximation and light/dark cases must show recently → online → recently
→ online in place, with matching statuses and stable bounds. Supergroup cache propagation is covered by
`LocalPresenceReplayTests`; the visual host is not an authenticated supergroup or the complete modern profile screen.
The expiry assertion covers `ContactsPeerItem` applying its timer-driven layout, not only incoming Postbox updates.
Search is submitted before the first layout, so its queued results must render without a second layout or gesture.

`//Tests/ComposerHarness:ComposerHarnessKeyboardLifetimeTests` exercises the installed panel tap callbacks,
stale deferred focus, resignation/refocus, editor replacement and custom-input preservation. This focused target
also runs `HarnessAccountContextTests`, including the configured theme/font-size signal consumed by member search.
It compiles the same test files and shared support as the full Composer harness, with no omitted cases or assertions.
The full harness currently has an unrelated compile failure in `HarnessInlinePlaceholderTests.swift:90`: its
accessory-panel closure returns the old component type instead of a candidate array; the privacy build leaves it unchanged.
The corresponding `HarnessKeyboardLifetimeUITests` requires a real software keyboard, three focus/type/dismiss/page
action cycles per backend and a leave/return/refocus cycle. CI records it separately as `keyboard-proof-<run>`;
it still runs after a settings-surface failure, while either failure continues to block IPA packaging.
Its explicit simulator destination is paired with `--define=explicitTestSimulator=true` from the initial build.
The harness's BUILD selects an empty environment in that mode; local runs retain `REUSE_GLOBAL_SIMULATOR=1`.
`--test_env` cannot override the rule's environment, and any nonempty reuse value (including `0`) conflicts with a destination.
`UI_TEST_LOGS` selects its xcresult path in the existing capture wrapper. Review frame-labelled keyboard/composer
motion and the formerly obscured page action, not just final screenshots. This host uses production panels/editors
but not ChatControllerNode's complete layout driver, so it does not establish real-chat inset or iOS 15 device behavior.

`//submodules/Display:WindowKeyboardLayoutTests` and `:WindowKeyboardLayoutIPadTests` instead drive the actual
`nativeWindowHostView → Window1 → containerLayoutUpdated` path. Nil-object notifications exercise the iOS 15
notification shape, including a 375×812 viewport, stale or missing private keyboard surfaces, show/hide, moving
windows, floating keyboards, hardware/accessory policy and interactive cancellation. A private keyboard view's
start frame must never replace UIKit's notified end frame, and an input-mode timer must not resurrect a hidden inset.
The fixture attaches its native window to the test host's foreground UIWindowScene before installing the root,
matching the lifecycle UI host; a detached window cannot exercise UIKit's screen-to-window coordinate conversion.
These deterministic cases do not claim an iOS 15 runtime or a physical iPhone 12 mini.

`//Tests/ChatLifecycleHarness:ChatSendCompletionTests` exercises the production per-send acceptance/history
coordinator and preservation of newer input. Scheduled enqueue on an ordinary chat completes locally without waiting
for a normal-history insertion; ordinary sends still wait for their own correlated insertion. Completion runs once,
regardless of event order, and cannot clear a subsequently edited or identically retyped draft. Core traffic tests
cover real local enqueue and accepted inline-result IDs. No test turns local acceptance into a server acknowledgement.
These coordinator tests run in native hostless XCTest, not the recorded chat app: they require neither UIApplication
nor Darwin notifications. The pinned runner selects its logic-test path when `test_host` is absent and invokes the
simulator's native `xctest` tool without `xcodebuild`. A pre-launch sample of the previous hosted path recorded a
4.1 GB physical footprint and 5.8 GB peak in `xcodebuild`; that is evidence of startup overhead, not proof of the
underlying timeout cause. [The unchanged prebuilt bundle passed all 13 tests through the hostless path](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48945593933)
within the existing 300-second deadline. The test bundle still links the production coordinator and state codecs;
the separate UI target retains its real account and composer, and tests needing application lifecycle or Darwin IPC
remain hosted.

`//Tests/ChatLifecycleHarness:ChatLifecycleUITests` uses the production native window and navigation containers,
real composer/editor, real offline Account/Postbox, enqueue, shared send coordinator and draft persistence codec.
Unlike the earlier composer host it has no keyboard-notification observer or independently assigned keyboard height.
Before capture, the expected frames are: composer rises above the software keyboard, returns on dismissal, and the
formerly covered page button accepts a touch; three cycles and a navigation round trip must leave no persistent
occlusion/inset. Sending queues a ScheduledLocal message without a server, clears the accepted draft and exposes the
native scheduled-message accessory. A new draft after returning remains intact. Review frame-labelled recordings
in `chat-lifecycle-proof-<run>` for timing, separation and clipping, not only these settled assertions. The small
screen consumes production container layouts and shared completion, but is not the full authenticated ChatControllerNode
or actual photo/voice picker; caller integration remains covered by source paths and focused regressions.
Two iOS 27 runs lost the engine keyboard after its first correct rise, before the next test action.
[Both unchanged prebuilt UI cases subsequently passed](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48964443803)
with post-test-only diagnostics. That pass does not establish the earlier failures' cause or verify a physical iOS 15 device.
In [run 48966449534](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48966449534), the legacy destination
absence assertion instead timed out during accessibility evaluation: InputUI reported the keyboard off-screen at
12:55:59.411, and a complete destination snapshot at 12:56:01.409 contained no keyboard. The subsequent `firstMatch`
query traversed accessibility nodes incrementally for about 19 seconds before returning no match, after the outer
five-second waiter had interrupted it. Recorded frame 2500 (PTS 374.442 s) independently shows the keyboard-free
destination. Keyboard queries therefore use an indexed result rather than `firstMatch`; gestures, absence assertions
and their five-second deadlines are unchanged. This observation failure does not diagnose the earlier first-focus losses.
In [the isolated runtime run 48993125676](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48993125676), the engine
launched and lifted its editor from y811 to y503, but the next `editor.frame` read also exceeded XCTest's query deadline.
The app received the `firstMatch` request at 15:52:47.491 and returned the correct TextView at 15:53:19.777, after the
runner's 15:53:17.517 timeout. The successful and late lookups performed the same 335 AX fetches, not an infinite loop;
the indexed keyboard lookup instead captured a hierarchy in 0.04 seconds. The editor now uses the same indexed query
strategy. No production responder code, gestures, geometry assertions or deadlines change for this observation fix.

The free runner's offline surface simulator disables and unloads only its own `com.apple.apsd` service before testing.
This bounds unrelated push-service activity observed in the failed launch runs; it does not disable host services,
keyboard services or diagnostic logging, and is not applied to the other native test suites or shipped app. In the
isolated run, simulator/host diagnosticd CPU snapshots fell from 27.8%/13.3% before removal to 1.1%/0.7% before testing;
APNs was absent and launch succeeded, but the TextView query still failed as described above. These snapshots do not
prove APNs caused the previous launch failures or the AX latency. Setup verifies both disabled and unloaded state,
retains its evidence under `chat-lifecycle-proof-<run>/runtime`, and deletes the owned simulator afterward. This offline
host is not push-delivery acceptance evidence.

Run 49063644856 still failed two first-dismissal observers on iOS 27.2. Native logs place the delay in the initial
application-root query inside `app.snapshot()`, before the full testmanagerd snapshot request: replies took 5.311 and
19.087 seconds, despite the main thread entering capture promptly. Video frame 1088 (original PTS 261.203333) shows
the keyboard absent and composer at rest at least 4.739 seconds before the first nominal deadline. No new frame was
encoded between PTS 264.040000 and 309.413333, so this does not establish continuous rendering during those waits.
The one-off `TG6 host readiness observation` workflow reuses the unchanged run-35 bundles and assertion deadlines.
Its current execution-only control uses the free `macos-26` image, preinstalled iOS 26.5 (23F77), iPhone 17 and Xcode 26.6,
with host indexing disabled before restoring the native runfiles. This combines the previously observed stable
26.5 registration with the subsequent host-pressure control; it does not add a new runtime installation or import.
The bundles were compiled with Xcode 27.1; `run_prebuilt_ios_test.py --xcode-version` explicitly selects the execution
toolchain without rewriting `versions.json` or build provenance. The complete two-backend flow on this combination
remains unverified until native execution succeeds. Omitting the option retains the repository's build version,
including every canonical job.
It measures host CPU with deltas of macOS `HOST_CPU_LOAD_INFO` counters, requiring three consecutive samples with at least 50%
idle CPU within a separate 180-second setup deadline. Missing measurements or persistent load fail setup; no test is
retried or marked passed. Raw tick snapshots and derived idle fractions remain in the evidence artifact. This isolates a cold-boot load hypothesis;
neither the earlier process snapshots nor a subsequent pass can by themselves establish load as the AX delay's cause.
The experiment does not build or release an IPA and does not bypass the canonical workflow's native gates.
Its first execution, [49074795199](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49074795199), failed setup:
53 completed interval samples over 180 seconds had at most 0.45% idle CPU, and no UI test ran. The next control keeps
Xcode 27.1 and the same test artifact but installs Apple's iOS 26.5 runtime through `xcodebuild -downloadPlatform`.
This tests runtime resource demand without disabling more system services. [Independent measurements on Xcode 27.1](https://draftvm.com/blog/ios-27-simulator-memory/)
report 12.9 GB physical footprint for a stock iOS 27.0 simulator versus 3.8 GB for iOS 26.5; those measurements do not
establish this runner's footprint or the cause of an earlier AX timeout. The new runtime's actual availability,
CPU samples and native outcome must be observed; results are not relabelled as iOS 27 or physical iOS 15 acceptance.
The iOS 26.5 control [49076047759](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49076047759) installed runtime
23F73 and created the owned device, but setup exceeded its ten-minute deadline without reaching bootstatus output.
No CPU admission sample or UI test ran. Installation now explicitly completes runtime caching before the first boot,
using Apple's documented `simctl runtime dyld_shared_cache update --all` command; output is preserved separately.
An available installed runtime does not establish completed caches. This admission ordering is not evidence that
caching caused the original boot or accessibility delays; native completion and the unchanged test still need proof.
The cache-completed control [49077564017](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49077564017) reported
usable caches, booted iOS 26.5/23F77 and read its running APNs service, then the next spawn failed with an unknown
simulator session because the device was no longer booted. No UI assertion ran. The diagnostic retains runtime-image
inventory before boot and, on failure before simulator teardown, bounded host runtime logs, mount/device/process
state and relevant native crash reports. These distinguish a runtime mount/lifecycle failure from CPU saturation;
the existing data does not establish why the device shut down. No automatic reboot or application retry is added.
The lifecycle diagnostic [49078919937](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49078919937) captured the
active iOS 26.5 image's unmount request at 07:04:31, `liblaunch_sim` unload at 07:04:34 and unknown session at 07:04:37,
before any application test. Following the plain-disk-image registration used by
[runner-images#15416](https://github.com/actions/runner-images/pull/15416), the next control exports Apple's pinned
23F77 DMG and registers it with `simctl runtime add`, checking that exactly one ready `Disk Image` registration exists
before cache preparation and boot. It retains the download checksum and registration inventory. It does not remove
or repair existing runtimes, reboot a failed device, retry the app, or change UI assertions or the release gate.
Xcode 27 exports this runtime as `iphonesimulator_26.5_23F77.exportedBundle`, not a top-level DMG, as observed in
[49080222301](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49080222301). Registration discovers exactly one
runtime-sized DMG inside that export and retains its file inventory; the failed top-level discovery never booted a device.
In [49080726086](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49080726086), native registration succeeded:
the plain DMG was `Ready` with a verified signature, alongside the download's `Unusable` Cryptex registration. The
initial guard incorrectly counted both. Admission now requires exactly one **ready** registration for build 23F77,
and that registration must be `Disk Image`, checked again after cache preparation. Unusable registrations are retained;
two ready registrations or a sole ready Cryptex still fail admission. No device or application test ran in that control.
In [49081525899](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49081525899), that image guard passed, but
`simctl list runtimes` and the running processes still selected the Cryptex bundle. The device booted; the unchanged
180-second CPU admission failed before UI tests ran. A ready image alone therefore does not prove which runtime is
used. The observation requires the available runtime's actual `bundlePath` to equal the sole ready DMG's
`runtimeBundlePath`; [49083505746](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49083505746) confirmed that
restarting CoreSimulatorService alone does not change its Cryptex preference, and stopped before creating a device.
The next control applies the runner image's [duplicate-registration repair](https://github.com/actions/runner-images/pull/15416)
only to the iOS 26.5 Cryptex registration created by this job's download, before any device is created. It first proves
that build 23F77 was absent from the initial inventory and that the duplicate UUID is new; it retains the exported DMG
and inventories, unregisters that duplicate, restarts the disk-image daemon and CoreSimulatorService, prepares the
cache, then checks the actual selected path. Pre-existing runtimes are untouched. This is runtime installation repair,
not disk-space cleanup; local files, old IPAs, evidence, CPU admission and application assertions remain unchanged.
In [49084424152](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49084424152), `simctl` removed the duplicate
registration but exited 30 because it could not reclaim the MobileAsset files; the captured native inventory confirms
the UUID is gone and the plain DMG remains ready. The installer now distinguishes that partial-success result from
other failures: only exits 0 and 30 proceed, and admission requires both the removed UUID and every non-DMG 23F77
registration to remain absent after restart, in addition to the unchanged selected-path checks. Reclaiming those files
is not required; no scan/re-delete loop is used. That control never created a device or ran UI tests.
In [49085335744](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49085335744), removal and both restarts
completed, and the iOS 26.5 cache was usable, but `update --all` failed on the image's unrelated unavailable watchOS
27.0 runtime before admission. Cache preparation now names only `com.apple.CoreSimulator.SimRuntime.iOS-26-5`;
the pre-existing watchOS installation is not repaired, removed or treated as an iOS test dependency.
In [49086558667](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49086558667), the scoped cache operation
passed, but the selected-path guard rejected the still-mounted Cryptex runtime. Native inventories contained only
the ready DMG; `mount` still showed a separate Cryptex volume, and host logs recorded failed Cryptex teardown before
CoreSimulator loaded it again. The control now requires that mount path to be absent before installation and,
after unregistering the job-owned duplicate, normally unmounts its exact recorded path if still mounted. It does not
force unmount, remove asset files or touch pre-existing mounts; all selected-path and UI admission checks remain.
In [49087827356](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49087827356), normal unmount succeeded,
but the daemon restart registered new Cryptex UUIDs from the downloaded MobileAsset and displaced the ready DMG
again. No simulator or UI test ran. A separate metadata-only control queries Apple's exact-build asset catalog to
investigate downloading the image without registering a MobileAsset; it is not an IPA acceptance gate.
The metadata-only control is now retired. A direct query verified with Apple's official root certificate returned
the exact `23F77` arm64 asset, including its SHA-256 and archive key. The runtime control now downloads that asset
directly, checks its size and SHA-256, extracts it with native `aa patch`, and imports the sole DMG with `simctl runtime add`.
It no longer invokes `xcodebuild -downloadPlatform`, deletes registrations, unmounts volumes or restarts services.
The unchanged sole-ready-DMG/selected-path guard must still pass before simulator creation or UI testing.
In [run 49089875742](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49089875742), all 8,522,825,728 downloaded
bytes passed SHA-256 verification, but `aa extract` returned no DMG. Authentication and decryption of the first AEA
segment showed a `TYP=M` metadata-operation wrapper (`YOP`, `main`, `pbzx`), not ordinary file entries. The control now
uses the native asset extractor (`aa patch`) with an empty source directory and preserves its log and extracted-file
inventory; this path still requires native execution proof before any canonical environment change.
The earlier direct-import control invoked `build-system/install_ios_simulator_runtime.sh`. If that provisioning path
is adopted, iPhone/iPad jobs must share it rather than duplicate download, extraction and runtime-selection checks.
In [run 49090880673](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49090880673), native `aa patch`, import,
scoped caching and strict sole-ready-DMG/path selection all passed. The device booted and no `23F77` Cryptex returned.
Setup instead failed when `top` itself exceeded 15 seconds after seven completed samples showed only 0–6.94% idle CPU;
the 180-second window had not expired. Sampling now uses direct kernel counters rather than enumerating processes,
with the same interval, 50% threshold, three-sample requirement and 180-second limit. No UI test ran in that control.
In [run 49092571154](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49092571154), direct import and the
sole-ready-DMG/path guard passed again, but the runtime was unmounted during first boot. At 09:37:34–09:37:40 the
same `simdiskimaged` thread failed to unmount the baseline watchOS runtime. At 09:37:40.143 SimLaunchHost received
an unmount request for `/Library/Developer/CoreSimulator/Volumes/iOS_23F77`. CoreSimulator shut down the owned iPhone
because its runtime paths were on that volume, and `simctl spawn` failed with SimError 405. The Mach CPU sampler
and both UI cases never ran. The artifact contains no recreated target-build Cryptex registration. Thus avoiding
the target's MobileAsset registration does not isolate it from this host's other runtime lifecycle operations.
[Runner image issue 14946](https://github.com/actions/runner-images/issues/14946) reports cross-runtime unmounts
on the same image version; the precise BSD-device mistake is not established by this artifact. The new macOS 26
control avoids this image without deleting assets, disabling host services, retrying tests or changing IPA gates.
In [run 49094531385](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49094531385), macOS 26 with Xcode 26.6
and preinstalled iOS 26.5 kept the owned simulator booted through evidence capture. Native Mach sampling worked:
85 measurements covered the full 180-second window, with only one at least 50% idle (52.26%). Admission correctly
failed without starting either UI case. Process snapshots show mixed simulator and host startup activity, but do not
establish one process as the cause of the full interval's load. Cross-Xcode test execution remains unverified.
The next control uses the officially preinstalled macOS 15/iOS 18.5 combination to test a lower-resource-footprint
hypothesis; no admission threshold, sampling interval, setup/test deadline or UI assertion is changed. Both backends
must execute in full; neither a skipped case nor successful boot alone establishes compatibility or acceptance.
Run 49095865814 stopped at the preinstalled-runtime guard: the device build number 22F76 had incorrectly been used
for the simulator. Its native inventory identifies the available iOS 18.5 simulator as 22F77, backed by one Ready
image with the same runtime bundle path. Only those two pinned build comparisons were corrected; no simulator was
created and no CPU admission or UI case ran in this failed attempt.
Run 49096269133 passed that guard and booted the owned iOS 18.5 simulator in 71 seconds. APNs was disabled and
unloaded, but all 86 CPU samples across the unchanged 180-second admission window had at most 0.17% idle CPU.
No UI case ran. The owned device remained Booted and the retained lifecycle log contains no unmount/shutdown
event. Guest/host `diagnosticd` used 57.1%/32.4% in the ending process snapshot, alongside guest `triald` at 39.6%;
these endpoint snapshots do not identify the cause of the full interval. The 303 device-identity failures ended
before the CPU sampling window, so they likewise do not establish its cause.
The next control adds only post-rejection evidence: a three-second native sample of `diagnosticd`, selected by
the owned device's `launchd_sim` ancestry and runtime executable path before broader collection, plus recent
crash reports from this job and diagnostic/ReportCrash/trial logs. Logging and keyboard services stay enabled;
the CPU gate, cold test application, two UI cases, assertion deadlines and canonical IPA gate remain unchanged.
Run 49098022941 again rejected admission (86 samples, at most 0.47% idle) without starting the test application.
The native three-second sample succeeded for guest `diagnosticd` PID 4123, parent `launchd_sim` 4047: its main
thread was suspended in all 248 observations, and worker stacks were predominantly waiting. This does not show
a sustained logger busy loop during those three seconds. The sole retained recent crash was a Siri widget
extension's launch-time SIGTRAP; one crash does not explain the entire CPU window. The next post-rejection probe
therefore adds a three-second whole-system runnable-thread spindump, including kernel stacks, with a twelve-second
tool limit inside the existing bounded collector. No admission or test execution limit is extended.
Run 49099557184 rejected admission (87 samples, at most 1.16% idle). Whole-system sampling completed, but report
processing stalled and the tool exited on its time limit, leaving an empty text report. Its own diagnostic
recommends `-noIPC`; the following control used that non-IPC reporting mode and preserved any raw fallback stackshot
whose exact path is emitted by this invocation and whose modification time belongs to this job. The previous
empty report is not system-wide CPU evidence; the sampling and collector limits remain unchanged.
Run 49100619817 also completed sampling but timed out producing its non-IPC report, without emitting a raw fallback.
Its post-admission process snapshot instead shows Safari, Reminders and People widget extensions at 77.5%, 38.2%
and 24.0% CPU respectively; this is a point observation, not proof of sustained causation. Failure capture now
samples the three highest-CPU runtime processes parented by this job's UDID-matched `launchd_sim`, for three seconds
each using the already working native `sample` command and its existing fifteen-second collector limit. This
replaces the unsuccessful whole-system reporter; no service, admission, test assertion or execution limit changes.
Run 49101763742 captured three native guest profiles successfully. Its top guest process was only 0.6% CPU and
SpringBoard's main thread was waiting in Mach messages for 158 of 168 samples; the other profiles were likewise
predominantly waiting. This rejects a sustained guest hot-loop claim for those samples, not host saturation.
The same host snapshot instead shows multiple Spotlight metadata importers (the largest at 32% CPU), alongside
runner processes. The next control disables indexing only on the ephemeral runner's startup and Data volumes,
before restoring the large native runfiles tree, with status captured and required to say disabled. It neither
erases indexes nor changes simulator services, logging, keyboard behavior, admission or test deadlines. Failure
profiles now follow the three largest host CPU observations, excluding the collector itself, with the same bounds.
This setup follows the [idb CI indexing control](https://github.com/meta/idb/blob/main/.github/workflows/ci.yml),
but scopes it to the two host volumes and treats an unsuccessful transition as a failure rather than suppressing it.
Run 49103160729 verified both host volumes changed from indexing enabled to disabled, then passed the original
admission check with final idle samples of 94.33%, 96.89% and 85.62%. The unchanged prebuilt XCTest bundle executed
both cases under Xcode 16.4; neither reached the UI assertions because the target app aborted at launch. Both native
crash reports identify the missing `/usr/lib/swift/libswiftWebKit.dylib`, matching
[WebKit 293831](https://bugs.webkit.org/show_bug.cgi?ctype=xml&id=293831): iOS 18.5's simulator search path misses its
own Swift overlay for applications deploying to iOS 18.3 or earlier. That control resolved the overlay directory
from the already verified 22F77 runtime, required its actual library to exist, and set and read back
`DYLD_FALLBACK_LIBRARY_PATH` in the owned simulator's launch environment before launching the target. This uses
WebKit's documented runtime path without copying libraries, changing deployment targets, or modifying any prebuilt
application or test binary. Run 49105164209 then launched both unchanged applications and passed the complete legacy
case in 49.763 seconds, establishing that the launch failure was resolved rather than relying on environment read-back.
The engine application instead aborted before its first UI assertion: its mandatory private-UIKit compatibility
preflight reported `UITextInputController -_rangesForBackwardsDelete` missing on iOS 18.5. This selector is used for
both construction preflight and actual backward-delete ranges; it is not an optional diagnostic. The Swift 18.4
availability floor does not establish private-ABI support on 18.5. Neither that guard nor the engine case is relaxed.
The control therefore returns to the already observed macOS 26/Xcode 26.6/iOS 26.5 environment, now with the host
indexing setup that was absent from run 49094531385. The unchanged CPU admission, complete engine and legacy cases,
recording, deadlines and canonical release gate remain required. No application or test source changes are made.

Run 49106738352 verified indexing disabled on both host volumes and retained the owned 26.5 simulator, but failed
the CPU observation: only three of 84 samples reached 50% idle, never consecutively. The captured VM statistics
show 2.08 GiB occupied by the compressor and cumulative swap activity; these observations do not establish which
process caused the pressure. The native UI cases were not run. CPU observation is now a separate step: its failure
does not prevent collecting the unchanged UI cases, but is reasserted afterward so the experimental workflow still
fails. This distinguishes a resource hypothesis from actual UI behavior without weakening either the diagnostic
outcome or the canonical all-native-tests dependency. No additional simulator services are disabled.

In [run 49108190450](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49108190450), the unchanged prebuilt
engine and legacy cases both passed on the preinstalled 26.5 runtime, in 126.678 and 60.119 seconds. The resource
observation still failed: only three of 79 samples reached 50% idle, never consecutively. The experimental workflow
therefore remains failed; this is functional UI evidence, not proof of a settled or idle host. Both backends' complete
recorded paths were reviewed using original `ffprobe` PTS: original frames 336–1275 for engine and 1374–2201 for
legacy. Engine frames 969–970 (215.987–216.055 s) and legacy 1889–1890 (280.440–280.487 s) clear the accepted input
and expose the scheduled accessory. The destinations are keyboard-free and returned NewDraft remains intact.
The first engine focus shows the OS swipe-typing introduction, not three ordinary letter-keyboard cycles. Sampling
is sparse, and engine return-focus frames 1124–1153 (227.847–228.473 s) show the composer rising before the keyboard
is drawn: the paperclip reaches within 1 pt of rest at 228.155 s, while the first matched Q key is at 228.473 s.
That separation and the failed resource observation preclude a uniform-smoothness, CPU-readiness or physical-iOS-15
claim. The compatible environment is used for the original complete release checks, not to declare that experiment
successful. Application sources, test assertions and deadlines, build SDK and minimum iOS version are unchanged.

In [run 48996174204](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/48996174204), both recorded backends completed
all three cycles, scheduled-send clearing, navigation and NewDraft entry. The engine case nevertheless failed its
first keyboard-absence waiter: the app captured the hierarchy in 0.39 seconds, computed an empty keyboard match at
18:09:56.484, and replied at 18:10:00.894 after the five-second waiter had interrupted the query. Global video frame
508 (PTS 175.400) shows the keyboard fully absent and all three composer tracks at rest, at least 0.743 seconds before
the waiter began under the recording's request/ready clock bracket. The remaining engine assertions and the legacy
case passed; this was not a fully passing UI target or physical-device acceptance.
Keyboard-absence checks inspect the complete descendant hierarchy returned by a fresh public
[`app.snapshot()`](https://developer.apple.com/documentation/xcuiautomation/xcuielementsnapshotproviding/snapshot%28%29)
on each predicate evaluation, rather than performing additional remote descendant queries. Snapshot errors fail the
test, not count as keyboard absence. State checks resolve only the identified `lifecycle.state` static text's live
`value`, require a string, and evaluate the same content conditions directly against that string (`SELF` rather than
the former snapshot's `value` key). A missing element/value cannot satisfy a negative condition. All state and absence
checks retain their five-second deadlines, physical gestures, geometry checks and draft assertions, on the main actor.

This narrower state observation follows [formal run 49128991440](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49128991440):
all 50 non-UI cases passed, but the engine case failed its initial backend-state observation before the first touch;
its subsequent interaction assertions completed and the legacy case passed in 47.929 seconds. The identified state
query completed in 0.134 seconds at 17:30:30.183. The ensuing full-application snapshot requested additional attributes
from `testmanagerd` at 17:30:30.270; its capture took 9.37 seconds, with the response at 17:30:39.656 after the five-second
waiter interrupted it at 17:30:35.444. Reading one status value must not require that unrelated full-tree capture.
The device archive remained gated off. These timings do not establish the cause of earlier keyboard-service failures
or physical iOS 15 behavior.

[Formal run 49142237920](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49142237920) compiled the narrowed
observation and passed both recorded backend cases: engine 122.636 seconds and legacy 67.189 seconds, with no UI
assertion failures. Its initial engine backend-value query completed between test-clock 50.32 and 50.39 seconds;
the earlier full-tree state-observation failure did not recur. All 40 non-iPad native cases passed, but the iPad
startup failures still blocked the device archive. Passing endpoints do not establish clean animation co-motion:
original engine frames #875–#876 (PTS 245.956667–246.016667) show the raised composer above an absent keyboard;
the first keyboard pixels appear at #877 (246.060000). Legacy frames #1895–#1896, #2104–#2106 and #2274–#2278 show
the same class of lead before their keyboard surfaces appear. These are observed rendering boundaries, not proof
of an application-versus-host cause, and do not justify inserting an application delay or claiming physical iOS 15
acceptance.

[Formal run 49160240584](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49160240584) retained the same
application and UI-test source and again passed both recorded backend cases: engine 84.569 seconds and legacy
74.565 seconds. All 40 non-iPhone native cases passed, including the migrated iPad cohort; the phone bootstrap
timeout still blocked the device archive. These passing interaction endpoints do not supersede the run-38 frame
findings or establish physical iOS 15 acceptance. A complete canonical run remains required before IPA delivery.

In [run 49011679905](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49011679905), all 50 focused model/window
tests and the engine UI case passed. The legacy case failed its first nonzero-input-height state waiter: the app
captured its hierarchy in 0.24 seconds and logged `inputHeight=328` at 20:39:58.629, before the waiter expired at
20:40:01.853, but the remote descendant query replied only at 20:40:14.111. This motivates applying the same local
snapshot observation to all seven state predicates; it is not evidence of a production layout failure. All eight
snapshot-based absence checks passed, but do not prove state-query performance at the earlier failed instant.
The runner's startup retry rebooted the simulator before either UI case; recording contains only 12 SpringBoard
frames (PTS 0–224.633 seconds) and ends before the tests. The 20 native screenshots corroborate later endpoints only,
not the failed wait's deadline or any animation. This run supplies no new visual acceptance.

In [run 49024881179](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49024881179), all six targets compiled
and all 50 focused model/window tests passed; the UI launcher exhausted its startup watchdog before executing cases.
The unchanged prebuilt UI bundle subsequently passed both complete cases, including explicit application termination,
in [run 49041480487](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49041480487): engine 97.725 seconds,
legacy 71.954 seconds, with all 20 phase captures. Assertions, gestures and native deadlines were unchanged.
This is not evidence that the intermittent host-service delays were fixed. In the preceding
[diagnostic run 49038888819](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49038888819), all 30 state/absence
predicate waits completed, but engine cleanup failed: Xcode received a SIGTERM death notice at 23:26:46.500,
XCTest timed out at 23:26:58.897 while still reporting foreground state, and its not-running update arrived at
23:27:00.657. The death-notice receipt is not the exact process-exit time. Legacy termination completed in 1.026 seconds.
The later independent exit observer failed before arming because Python's `select.kqueue` does not support the
context-manager protocol; it supplies no kernel-exit evidence. The temporary diagnostic workflow was removed.

The earlier diagnostic recording contains both complete flows (3,878 frames, PTS 0–534.458 seconds). Across 16
focus/dismiss windows the composer travels 308pt, with attachment/right-icon tracks aligned and the field edge
within 1pt. Engine frames 933–939 (PTS 207.513–207.648) and legacy frames 3552–3558 (PTS 465.262–465.462) show
accepted text clearing and the clock shortcut appearing without vertical displacement. Navigation destinations
clear the keyboard, and NewDraft survives returning. Coverage remains bounded: engine's first cycle includes the
OS swipe-typing introduction (frame 307, PTS 159.928), not three ordinary letter-keyboard cycles; the 243.334ms gap
before engine return-focus frame 1116 (PTS 246.917), and sparse legacy first-focus frames, preclude an unconditional
smoothness or native-spring claim. Keyboard loss with a retained composer at engine frame 1910 (PTS 309.983) is
inside teardown, not an ordinary dismissal observation or proof the process remained alive. This remains simulator
geometry/state evidence, not physical iOS 15 acceptance.

Attempt 2 of run 49024881179 passed the engine case but failed the legacy case's first nonzero-height waiter.
The waiter started at 00:07:13.687; its first predicate evaluation began 1.091 seconds later. Resolving the application
and receiving the fresh snapshot consumed the remaining budget: the snapshot response arrived at 00:07:18.600,
but predicate evaluation finished at 00:07:18.691 and the waiter reported a 5.004-second timeout. The predicate's
returned value was not logged. Video frame 1374 (original PTS 182.922) already shows `inputHeight=328` and the
composer above the keyboard, at least 6.9 seconds before that wait under the recording's request/ready clock bracket.
Use `ffprobe`'s original `pts_time`, not its `best_effort_timestamp_time`: the latter falls behind by about 13 seconds
in this recording. Subsequent sampled frames through frame 1857 (PTS 237.923) retain the positive height and lifted
composer; this is state/geometry evidence, not a frame-pacing acceptance claim.
The shared state/absence observer now schedules its first snapshot immediately on the main run loop, inside the
existing `XCTWaiter` deadline, instead of spending the first second waiting to poll. Subsequent observations retain
the one-second cadence; the timer is invalidated on completion or timeout. No observation runs as an unbounded
preflight outside the waiter. The five-second timeout, predicates, error handling, gestures, geometry checks and
explicit application termination remain unchanged. This does not establish a fix for other host-service delays.

Run 49045685858 compiled that observer and passed all 50 non-UI native cases. Its UI launcher exhausted all three
existing 150-second startup attempts before any test case ran. In the last attempt, installing the test runner took
51.720 seconds (02:21:43.806–02:22:35.526); the runner process was launched immediately before the startup deadline.
This run therefore did not exercise the observer. The device build remained gated off.

Diagnostic run 49056949476 reused the same compiled bundle. The legacy case passed all assertions in 61.794 seconds;
the engine case failed on its first keyboard appearance. This time the keyboard really disappeared: video frame 303
(original PTS 325.998) shows the keyboard and lifted composer with `inputHeight=328`; frame 409 (PTS 331.883) has no
keyboard, and frame 413 (PTS 333.047) shows the composer back at rest with `inputHeight=0`. The simulator log at
02:46:12.182 reports the active KeyboardArbiter client `timed out with 1 assertions remaining, disconnecting`, followed
by connection invalidation and client deactivation. The application remained alive until the next case terminated it.
This is not merely an accessibility observation false negative; the reason that system assertion expired is still
unresolved. The diagnostic observer's global process-list queries repeatedly timed out and produced no pre-launch
stack samples, so they supply neither a stack-based cause nor proof that observation overhead was harmless. The
one-off diagnostic workflow has been removed; native deadlines and the canonical release gate remain unchanged.

Attempt 2 of run 49045685858 passed the legacy case in 67.481 seconds and reached every engine interaction assertion,
but failed its explicit application termination. The app was already dead: Xcode received PID 10250's SIGTERM death
notice at 03:18:58.421, at least 46.534 seconds before XCTest timed out at 03:19:44.955. `testmanagerd` published the
not-running state at 03:19:53.402; the runner received it 0.174 seconds later. This localizes the dominant delay before
state publication, not to a living application or a callback blocked on the runner's main thread. In-flight service
stacks were not captured, so the reason for that delay remains unknown. Official Runner diagnostics contain no
resource measurements at the failure boundary. Both before/after memory snapshots show zero swap usage.

The first launcher startup timeout also rebooted the simulator, breaking the recorder connection before either UI
case began. Its 66 decoded video frames show SpringBoard only; the later native screenshots cannot establish motion.
Runtime comparison [49062089568](https://github.com/Eddy0644/LocalClient-iOS/actions/runs/49062089568) ran the identical
native-tests-34 bundle and Xcode 27.1 toolchain on the runner's preinstalled iOS 27.2 runtime. Both unchanged cases
passed, including explicit application termination: engine 67.290 seconds, legacy 67.444 seconds. The launcher reached
the tests without a startup retry. This establishes compatibility of the existing toolchain and compiled tests with
that runtime, not the cause or a guaranteed fix for the earlier service delays. Its complete original recording is
retained for separate frame-based acceptance; native test success alone does not establish animation quality.

The canonical workflow now pins both owned iPhone and iPad simulators to iOS 27.2. Xcode, application/test source,
assertions, startup and test deadlines, and the device-build dependency on every native test job remain unchanged.
The one-off comparison workflow has been removed. A release still requires the canonical workflow's newly built
native tests and gated device build; the diagnostic comparison does not itself produce or authorize an IPA.

`//submodules/TextFormat:TextFormatTests` covers the mention/date link codecs.

`//submodules/Postbox:PostboxTests` covers `SqliteValueBox` and individual Postbox tables directly against an in-memory
value box, using `@testable import Postbox`; add new Postbox regression tests under `submodules/Postbox/Tests/`.

`//submodules/TelegramCallsUI:TelegramCallsUITests` drives `SharedCallAudioContext` through a fake
`ManagedAudioSession` (implementable from outside through `ManagedAudioSessionControl`'s public closure initializer).
Creating the context builds a real tgcalls audio device, which is fine in the simulator test process. It also pins
where the group call header puts its "speaking" line (`VideoChatTitleComponent.View.layoutActivityStatusNode`, with a
real `ChatTitleActivityNode`; the component itself needs `PresentationStrings`).

`//submodules/TelegramAudio:TelegramAudioTests` covers pure `ManagedAudioSessionType` helpers such as
`voiceMessageRecording(beginWithTone:pauseMusicOnRecording:)` (the mapping for the Data & Storage "Pause Music While
Recording" toggle), and the **holder-precedence policy of the real `ManagedAudioSessionImpl`**: it is constructible in
the test process; push with `manualActivate` and never touch the control, so the process's `AVAudioSession` is left
alone. The rule pinned there: a `.voiceCall` holder is never displaced, not even temporarily, by a recording that mixes
with other audio, because deactivating it makes `PresentationCall` drop its audio-session control. The recorder
(`ManagedAudioRecorder`) needs a live `MediaManager` and real audio units, so keep session-policy decisions in testable
helpers rather than in it. It also pins how a call classifies the audio route into the outputs of its audio menu
(`audioSessionOutputs(route:hasLoudspeaker:)` and the Headphones selection `audioSessionWiredHeadsetInput(route:)`,
over `AudioSessionRoute` snapshots, since `AVAudioSessionPortDescription` cannot be constructed): a wired headset's
microphone is part of "Headphones", except while a Bluetooth device is the output or the built-in microphone is in use
over wired headphones, where it stays an item of its own.

`//submodules/TelegramUI/Components/Chat/ChatTextInputPanelNode:ChatTextInputPanelNodeTests` covers the legacy
composer's Text Size metrics (`ChatTextInputFontMetrics.swift`) against a real `ChatInputTextView` measurement. The
panel links into a test bundle only because `LegacyComponents` declares `MediaPlayer`.

`//submodules/TelegramUI/Components/PeerInfo/PeerInfoPaneNode:PeerInfoPaneNodeTests` covers
`peerInfoMessageChatDestination`, the chat that shared-media "View in Chat" opens. It is the chat the media tab
*lists* — neither the peer the profile describes (a secret chat's profile describes the user, so use `data.chatPeer`)
nor the chat the message is stored in (a supergroup's tab lists its pre-migration basic group's messages, which open in
the supergroup). A user's profile opened from a channel's direct messages lists that channel's thread, which is opened
directly: `navigateToForumThread` addresses a topic by an Int32 message id and cannot reach a monoforum thread keyed by
a user id.

`//Telegram/NotificationService:NotificationServiceTests` covers the notification service extension's naming of the
recipient account when several are signed in (`NotificationRecipientAccount.swift`); with "Show Notifications From All
Accounts" off only the current account notifies, so its notifications are not named. On iOS 15+ the system draws a
communication notification's title from the sender `INPerson`'s `displayName` and hides `content.subtitle`, so anything
the title must show goes into the sender's name. `NotificationContent` is private, so keep such decisions in testable
helpers.

`//submodules/TelegramUI/Components/Chat/EditableTokenListNode:EditableTokenListNodeTests` covers
`EditableTokenListPeerAlias`, the one decision a chat picker's token (e.g. Add Chats for a folder) uses for both its
title and its avatar, so a Saved Messages token draws the Saved Messages icon rather than the account's photo.
`PresentationStrings` cannot be built in a test process (it asserts without the app bundle's
`PresentationStrings.data`), so the alias is strings-free and the title stays in `ContactMultiselectionController`.

`//submodules/TranslateUI:TranslateUITests` covers how a chat's translation state is keyed. Whether to translate and
into which language (`ChatTranslationPeerChoice`) is the peer's, shared by its own chat and every thread (forum topics,
comment threads), so enabling or disabling it in one topic applies to all; the detected source language stays each
location's own. A monoforum's threads keep their own choice, being conversations with different users. Topics translated
before the choice was shared enable the peer the first time one of them is shown (no API lists a peer's stored topics,
so this is lazy). A topic already in the target language is shown untranslated, offering the base language, so its bar
never disappears; "Do not translate" in one topic keeps the others translating, while in a chat without topics it turns
the chat's translation off as it always did.

`//submodules/TelegramUI/Components/ChatTitleView:ChatTitleViewTests` covers `chatTitleLeadingIconsLayout`, the
placement of the icons before a chat header's title: a secret chat's lock next to the name, and a third-party
verification icon to the left of the lock, never on top of it.

`//submodules/TelegramUI/Components/InteractiveTextComponent:InteractiveTextComponentTests` covers
`InteractiveTextNode`'s layout of a truncated line (a story caption's "Show more", a collapsed quote): custom emoji
past the cut are not laid out, the last one before it keeps its own place, and a link's highlight across the cut starts
at the link. CoreText reports offset 0 for all of them, which put an emoji over the line's first word.

`//submodules/TelegramUI/Components/VideoMessageCameraScreen:VideoMessageCameraScreenTests` covers the round video
message camera's placement helpers (`VideoMessageCameraLayout.swift`): on iPhone Duo the preview kept above the chat's
input panel and the trailing buttons clear of the status corner, and on every phone the touches that reach the panel
above a bot keyboard, which the window does not report as input.

`//submodules/PeerAvatarGalleryUI:PeerAvatarGalleryUITests` covers `avatarGalleryUserEntries`, the one builder both
user-gallery paths use. Slot 0 is the peer record's current photo, but `photos.getUserPhotos` keeps its order when an
older photo is made the main one again (the server swaps a copy under a **new photo id** into that photo's place), so
the builder looks the current photo up in the list and moves it to the front (a personal photo moves the contact's
current public photo instead; a current photo the list does not contain gets its own slot). Drawing it over whatever
the list starts with shows it twice and hides that photo. Because of the new id, `_internal_updatePeerPhotoExisting`
copies the chosen photo's downloaded sizes to the returned photo's files (the returned photo's sizes and its
`photo_small`/`photo_big` ("a"/"c") are byte-identical to the chosen photo's), and the same transaction sets
`TelegramUser.photo` from the returned photo, because the result's user list does not carry it for the account itself;
otherwise every avatar downloads the photo again.

`//submodules/TelegramUI/Components/Chat/ChatSendStarsScreen:ChatSendStarsScreenTests` covers
`chatSendStarsShownTopPeers`, the paid-reaction sheet's "Top Senders": the message's top reactors, most Stars first, cut
to three only after dropping a sender whose peer is not stored locally (it has no name or avatar to draw); an anonymous
sender needs no stored peer. The server sends only the top three plus the account's own entry, so a dropped sender
leaves the sheet with two: what keeps three is the reactions poll (`AccountViewTracker.updateReactionsForMessageIds`)
storing the users and chats it returns, since a sender who reached the leaderboard after the message was stored is known
only from that response. No test covers that networked path.

`//submodules/MediaPlayer:UniversalMediaPlayerTests` drives a real `ChunkMediaPlayerV2` (wait for
`MediaPlayerNode.videoLayer`, which the node creates asynchronously, before constructing it) from an `.externalParts`
promise. With no parts the player stays buffering, so the clock only moves on a seek; a part backed by an empty
`TempBox` file lets it run, because buffering is decided from part times alone. It pins the end of playback: the player
keeps a 0.1 s end tolerance for HLS chunks that do not line up with the declared duration
(`ChunkMediaPlayerV2.endTolerance`; do not remove it), so a video no longer than that is at its end from position 0 and
is not played — its clock never moves, even on a later `play()`. Looping one would seek to where the clock already is,
and that no-op `seek` re-runs the end check synchronously until the stack overflows.

`//submodules/UndoUI:UndoUITests` covers `undoOverlayHorizontalLayout`, the undo toast's panel and text widths. A
chat's presentation context carries its history list's side insets (the safe insets, left and right swapped), so the
context's left inset widens the toast's margin less the Duo's side strip; with equal side insets the metrics are the
previous ones.

`//submodules/TelegramUI/Components/ChatControllerInteraction:ChatControllerInteractionTests` covers
`chatIsOpeningMedia`, the window in which a chat ignores further taps on its media (`isOpeningMedia`) after one opened
it. A gallery appears only once its first item is ready (up to 2 s), so it stays blocked until the gallery reports it
is on screen (at most 4 s); an open that reports nothing is released after 1 s, as before. It also covers
`chatHistoryMaxVisibleReadIndex`, the newest message a chat reads from the rows on screen: a row under the top inset
does not count, one starting up to 100 points above it does, and in a thread (a forum topic, a reply or monoforum
thread) a row holding a non-cloud message is left out.

`//submodules/ReactionSelectionNode:ReactionContextGeometryTests` covers the reaction bar's pure geometry (`Geometry/`,
linked without AccountContext), among it `reactionContextBackgroundContentBounds`, what the reaction panel's background
(the glass) covers. Its tail's circles widen it only when the tail is shown: a hidden tail can point well past the panel
(a story's input row, wider than iPhone Duo's landscape card), and the glass reached out to it. Circles under the panel
give the same bounds as before.

`//submodules/ContactsPeerItem:ContactsPeerItemTests` covers `ContactItemHighlighting`, the Contacts list's highlight of
the chat a split view's detail pane shows. When the split goes away (folding iPhone Duo) it clears the selection with no
chat and progress 0; a progress without a chat must count as no selection in progress, or every row on screen takes
`1 - 0` as its highlight and stays gray, and a pressed row shows none.

`//submodules/TelegramUI/Components/EntityKeyboard:EntityKeyboardTests` covers `EntityKeyboardSideInsets.swift`, the
emoji / stickers / GIFs keyboard's placement beside the Duo's side strip: the grid and the centred controls (group
headers, the GIFs / Stickers / Emoji switcher) centre on the band between the side insets, and the side strips the pack
rows are clipped by; with equal side insets the old expressions come out exactly. The clipping itself is checked on
the Duo simulator.

`//submodules/PasswordSetupUI:PasswordSetupUITests` covers `twoFactorDataInputHorizontalLayout`, the bands of the
2FA data input screen per Duo posture: content, bottom button, and the text actions that take the hidden button's place
(in the fields' row in Settings, in the button's frame in the login flow); with equal side insets all are the previous
ones.

`//submodules/ItemListUI:ItemListUITests` covers `itemListDisclosureLabelConstrainedWidth`, the room an
`ItemListDisclosureItem` row leaves its trailing value after the title: the legacy reserve by default, or the
`minimumLabelSpacing` a row names (Data and Storage's usage rows use 6pt, so «Использование трафика» and a compact
size share a 390pt line; on 375pt and narrower the value truncates). Titles are never shortened for the value.

`//submodules/LegacyMediaPickerUI:LegacyMediaPickerUITests` covers `DocumentPickerPresentation`, which tells when the
system document picker of `legacyICloudFilePicker` ("Select from Files") is gone without a word to its delegate. The
picker is presented over an invisible full-screen host that leaves only through the picker's callbacks. UIKit holds the
picker's presentation back for up to 3 s, and a dismissal on the root controller meanwhile cancels it silently: the app
lock does that when the app goes inactive with passcode auto-lock on, as for the Face ID prompt of a Files app locked with
Face ID (#40, read from the code, not reproduced). The host then stayed and took every touch. A picker not on screen
counts as lost only past that limit (or at once when UIKit released it), so one still held back is never cancelled. A
`UIWindow` cannot be used in this hostless test process: it traps at exit, when UIKit invalidates its screen-based scene,
so the picker-on-screen case has no test.

`//submodules/TelegramUI/Components/RichTextEditorMediaView:RichTextEditorMediaViewTests` covers
`MediaChromeLayout`, where the article editor's glass media buttons go: a tile's "…" keeps clear of the
container's "+" and layout toggle (#28), checked over the real album layouts (`MosaicCellFrames`).

`//submodules/TelegramPresentationData:TelegramPresentationDataTests` covers the theme settings' storage and the
bubble-free mode's themes. With bubbles on, the stored bytes are master's (captured before the bubble-free fields
existed). No builtin raw value an older build does not know reaches `"t"` or `"theme_v2"`, which older builds and both
extensions force-unwrap at launch. The bubble-free theme is built and recoloured as the app does. Building a
`PresentationTheme` works in the test process (`makePresentationTheme` takes a `MediaBox` on a temporary directory);
`PresentationStrings` does not, so no `PresentationData` and no theme names in these tests.
It also covers `dataSizeString`'s `compact` format ("48 МБ", "131 МБ", "27,2 ГБ", "1 ГБ" for 1000 MB), with a
`DataSizeStringFormatting` built from plain `FormattedString`s instead of the app's strings.

The RichTextEditor SwiftPM package keeps its own suite (`swift test` / `Scripts/iostest.sh`). MtProtoKit's suite
(`//submodules/MtProtoKit:MtProtoKitTests`) also runs on macOS: `swift test` in `submodules/MtProtoKit` (the package's
test target puts the module's private headers on its search path).

Most modules still have no tests.
