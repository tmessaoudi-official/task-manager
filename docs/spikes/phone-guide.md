# Phone test guide

Nagdone Lab is a small test app. It answers one question: does your phone let Nagdone ring on time? It is not Nagdone itself, and you delete it afterwards.

You need about three and a half hours on one day, most of it waiting, then one night, then three days in which you leave the app alone.

**Did you install an earlier Nagdone Lab?** Uninstall it first. This guide belongs to version 0.2.0; the app shows its version at the very end, next to **Phone**.

**Good to know**

- The lab has no internet access. Nothing leaves your phone until you send the report yourself.
- The report holds:
  - the phone's model, its exact Android version and its time zone;
  - when the lab was started and ended, when its alarms and taps happened, and when it wrote its test files;
  - at most of those times, the state of the phone: screen on or off, locked, charging, asleep, saving power, Bluetooth on, and how much Android limits the lab in the background;
  - during the Bluetooth test, when a device connected or disconnected. Devices appear as numbers, never by name.

  Over the three days this shows roughly when you used the phone. It says nothing about your other apps.
- **Do not update Android** between the first test and the end of the three days: an update restarts the phone and changes what is being tested.
- Run one test at a time. The app warns you before it ends a running one.
- "Close the app" always means: open the recent apps and **swipe Nagdone Lab away**. Pressing Home is not enough.
- While a test runs, do not open the app to look. The result is there afterwards.
- What the marks mean:
  - a **check mark**: passed. Some tests only record what your phone does; they show a check mark and the word "recorded".
  - **"please repeat"**: the test did not work out, and the text says why. Start it again; the last run counts.
  - **an empty circle** after you have finished the test and answered: the result is open, and the report tells the rest. Go on, unless the text says "please repeat". If it still says so after a second try, go on too.
  - **red**: a real result, not a mistake of yours. Go on with the next test.

## 1. Install (5 minutes)

1. Open the file `nagdone-lab.apk` on your phone and allow the installation when Android asks.
2. Open **Nagdone Lab**. Under **Prepare**, tap the three **Allow** buttons one after the other and switch each permission on.
3. Wait until **Packages** shows a check mark. It starts by itself.

## 2. Short tests (one day)

**Unplug the phone** for all of them: while it charges, Android lifts the limits that some tests are about.

The order below differs from the order in the app; the second column says in which section of the app you find the test.

| | Section | Test | What you do | Wait |
|---|---|---|---|---|
| 1 | 3 | 200 presses in a row | **Start**, keep the app open. | 1 min |
| 2 | 3 | Both databases under load | **Start**, keep the app open. | 3 min |
| 3 | 3 | Press Done yourself | **Start**, close the app, tap **Done** on the notification. | |
| 4 | 2 | Screen off | **Start**, turn the screen off. This one makes a sound. | 8 min |
| 5 | 2 | App closed | **Start**, close the app. | 8 min |
| 6 | 2 | Restart | **Start**, restart the phone at once and unlock it. | 17 min |
| 7 | 2 | Restart, left locked | Only if your phone asks for a PIN, pattern or password after a restart; otherwise skip this test. **Start**, restart the phone at once and leave it locked for **12 minutes**. Then unlock it. | 17 min |
| 8 | 2 | Force stop | **Start**. Under **Prepare**, tap **Settings** next to **Battery use**: this opens the lab's page in the phone's settings. Tap **Force stop** there. Open the app after the wait. | 8 min |
| 9 | 2 | Permission withdrawn | **Start**. Open the phone's settings yourself and search for **Alarms & reminders** (usually under Apps, Special app access). Switch it off for Nagdone Lab, then press **Home, not Back**. After the wait, open the app and switch it on again. | 14 min |
| 10 | 2 | Restricted battery use | Under **Prepare**, tap **Settings** next to **Battery use**, then open the battery page there. Choose **Restricted**; on newer phones, switch off **Allow background usage**. Return to the lab, then **Start**, close the app. | 22 min |
| 11 | 2 | Restart with restricted battery use | Leave battery use restricted. **Start**, restart the phone at once and unlock it. Leave the lab closed for 17 minutes, then open it. Now **set battery use back as it was**. | 17 min |
| 12 | 3 | App closed | **Start**, close the app. Use your phone for other things meanwhile. | 35 min |
| 13 | 4 | Connect and disconnect | **Start**, close the app. Switch headphones, a speaker or a watch **off and on again twelve times**, about 20 seconds apart, and count. Watch the lab's silent notification: it is always the same one, and its text changes. Does it follow within about two seconds of the phone showing the device as connected or disconnected? Then open the app, tap **Stop** and answer. | 10 min |
| 14 | 5 | Put the widget on the home screen | **Add**, then confirm. **Go to the home screen and see the widget there**: a phone that restarts before that can lose it. **Leave it there** until the end of the three days. | |
| 15 | 5 | Tick and page turn | **Start**, close the app, tick two rows on the widget and watch whether each is struck through within about a second. Wait until it shows "Next day". Open the app and tap **Answer** next to **What you saw**. | 5 min |
| 16 | 2 | Restricted bucket | **Only if you have a computer with `adb`**; otherwise skip it. See below. | 24 min |

**Test 16, with a computer.** Android can also limit an app that is hardly used. Only a computer can switch that on for a test. Connect the phone with its cable, tap **Start**, close the app, and type within five minutes:

```bash
adb shell am set-standby-bucket app.nagdone.lab restricted
```

```bash
adb shell am get-standby-bucket app.nagdone.lab
```

The second command must answer `45`. If it does not, your phone refuses this state: skip the test. Then **pull the cable out** and wait. Opening the lab afterwards ends the state by itself.

If **Packages** or one of the tests 1 to 3 is red, send the report now instead of going on: then the lab itself is probably wrong.

## 3. One night

At bedtime, with the battery above half: **unplug** the phone, tap **Start** next to **Night** in section 2, turn the screen off and leave the phone lying still. The test makes no sound and ends after 6½ hours. In the morning, look at the result.

## 4. Three days alone

The widget must be on the home screen (test 14).

1. In section 6, tap **Choose** next to **Folder** and pick a folder, for example **Documents**.
2. Tap **Start** next to **Three days alone**.
3. **Restart the phone**, unlock it, and use it as you always do. Keep it switched on, also at night. Charge it when you need to, but leave it **unplugged for at least one of the nights**.
4. Do not open the lab, and do not tick its widget. After a little more than three days a silent notification tells you: **"Lab: the three days are done"**. If none has come four days after the start, open the lab anyway and go on.

The lab rings silently once a day, writes a small file every day and turns the page of its widget at 4 in the morning.

If you open the lab by accident, restart the phone at once and carry on. The notification still tells you when it is over.

## 5. Send the report

1. Tap **Save** next to **Save as a file** and save it in **Downloads** on the phone itself. That button is a test of its own: wait for the check mark.
2. Tap **Share** next to **Send it**, send yourself the file, and add it to our conversation.
3. Uninstall the app and delete the files named `nagdone-lab-…` in Downloads and in the folder you chose.

## If something goes wrong

- **The app does not install over an older version.** Send the report first, then uninstall the old version. Uninstalling deletes the results.
- **You want to stop.** Uninstall the app. Nothing remains except the test files in your folder.
