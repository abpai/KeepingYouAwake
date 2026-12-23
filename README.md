# KeepingYouAwake Lid

A personal fork of [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) for running local jobs with a MacBook closed. The existing coffee cup and durations stay the same. **Keep Awake With Lid Closed** is off by default.

## Setup

1. With Xcode installed, run `./Lid/build.sh` from the repository root. This builds a sandboxed Mac app and its helper for the current architecture. The fork has its own settings and no upstream updater.
2. Quit any other closed-lid utilities. Open `build/Lid/Install.command` and approve the administrator prompt. This installs a system launch daemon for this user and the exact locally signed app build. Repeat after rebuilding.
3. Open `build/Lid/KeepingYouAwake Lid.app`. Right-click the cup and select **Settings → Advanced → Keep Awake With Lid Closed**. Click the cup or pick a duration, including **Indefinitely**. Wait for the active icon before closing the lid.

Only manual sessions request closed-lid operation. Automatic activation and the fork’s `keepingyouawake-lid` URL scheme use ordinary idle-sleep prevention. With the lid open, the display stays awake unless you select **Allow the display to sleep** before starting the session. The app does not unlock the Mac or answer permission prompts.

**Check display sleep.** With the lid open and closed-lid protection enabled, start a manual session. Run `pmset -g assertions` and find the app’s `caffeinate` process. It should hold both `PreventUserIdleDisplaySleep` and `PreventUserIdleSystemSleep`. Stop the session, select **Allow the display to sleep**, and start again. The new process should hold only `PreventUserIdleSystemSleep`.

## How it stops

The helper changes the system-wide `pmset disablesleep` setting only if sleep is currently enabled and verifies the result in IOKit. Avoid running another utility that changes this setting at the same time. The app checks battery and temperature on activation and every 10 seconds. It ends the session at critical thermal pressure, unavailable battery capacity, or 10% charge or less while not charging. A higher enabled battery cutoff takes precedence.

Clicking the cup again, disabling the option, quitting, or reaching the deadline releases the hold. The helper also restores normal sleep on disconnect, after 30 seconds without renewal, or on restart if it finds its recovery marker. Normal macOS sleep rules apply, including when docked.

**Test before relying on it.** Use a [hard, ventilated surface](https://support.apple.com/en-us/102336). Never put an awake MacBook in a bag. With no external display, check a timestamped job continues with the lid shut on both AC and battery. Verify the screen goes dark, locking works as expected and the Mac sleeps again after a short timer. Force-quit the fork during a separate session and confirm `pmset -g` returns to `SleepDisabled 0` and `pmset -g log` shows actual sleep.

To remove the helper, turn off the cup, quit the fork and run `./build/Lid/Install.command --uninstall`. If the helper cannot restore sleep, stop all lid utilities and check `pmset -g`. If the fork left sleep disabled, restore it with `sudo pmset -a disablesleep 0`.

## Tests

Run the **KeepingYouAwake** test plan in Xcode. To exercise helper recovery using anonymous XPC and a simulated power setting, run as your normal user:

```sh
mkdir -p build
xcrun clang -fobjc-arc -fblocks -O2 Lid/LeaseTests.m -framework Foundation -o build/lease-tests
build/lease-tests "$PWD/build/test-marker"
```

## Inspired by Caffeine

*KeepingYouAwake* is inspired by *[Caffeine](https://web.archive.org/web/20240625031548/https://www.lightheadsw.com/caffeine/)* from *Lighthead Software*. I used it for many years, but sadly it hasn't been updated in a while. Eventually in 2014 I decided to build a replacement for myself that was optimized for macOS Yosemite and used the [`caffeinate`](https://web.archive.org/web/20140604153141/https://developer.apple.com/library/mac/documentation/Darwin/Reference/ManPages/man8/caffeinate.8.html) command line tool under the hood.

## License

Everything in this project is licensed under the [MIT license](http://opensource.org/licenses/MIT). Provided image assets are also covered by this license.

*Although it's not required please do not redistribute forked versions of the app with the same name and icon. Thanks!*
