# Google Play Console answers

Drafts for the forms of the Play build, `com.niceledlamps`. Read each answer before you submit it: you confirm to Google that it is true. Menu names can change.

## 1. Create the app

| Field | Answer |
| --- | --- |
| App name | Nice LED Lamps |
| Default language | English (United States) |
| App or game | App |
| Free or paid | Free. A free app cannot become paid later |

Accept Play App Signing when the console offers it. Google then keeps the final signing key.

Before you choose anything other than a free app without ads, read [Bluetooth library license](#bluetooth-library-license).

## 2. Store listing

| Field | File |
| --- | --- |
| Texts | [en-US](en-US) |
| App icon | [graphics/icon-512.png](graphics/icon-512.png) |
| Feature graphic | [graphics/feature-1024x500.png](graphics/feature-1024x500.png) |
| Phone screenshots | The 4 files in `store/graphics/screenshots/`, 1080x1920. 4 or more at this size can also be shown in recommendations |

If you replace the screenshots, leave out the Devices tab: it shows the names of devices nearby.

- Category: House & Home
- Contact email: yours. Google shows it publicly
- Feature graphic alt text: Three strings of glowing lights in rainbow colors on a night-blue background

## 3. App content

| Form | Answer |
| --- | --- |
| Privacy policy | `https://github.com/Wanderer13/NiceLedLamps/blob/master/docs/privacy.md`. Push it first, then open it in a private window to check |
| Ads | No ads |
| App access | All functionality is available without special access. See the reviewer note |
| Target audience | 18 and over, or 13 and over. Do not include children under 13 |
| Content rating | Category: utility or other app. Answer No to violence, sexual content, language, drugs, gambling, user communication, location sharing, and purchases |
| Data safety | See below |
| Government, financial, health, and news forms | None of these |
| Advertising ID | Not used |

### Reviewer note

> The app needs no login. It controls LED lamps over Bluetooth Low Energy, Wi-Fi, or infrared. Without a lamp nearby, the Garlands tab says that no garlands were found. The Devices tab still lists nearby devices, and Add an IR garland still opens the list of remotes. The video in the foreground service declaration shows the app with a real garland.

### Data safety

- Does your app collect or share any of the required user data types? **No**

Why: Google counts data as collected when the app sends it off the phone, and data that is only processed on the phone does not have to be declared. The app sends nothing to the developer or to an analytics service. It talks only to lamps and devices on the local network and to that network's name server.

## 4. Foreground service

The Play build uses one type, `connectedDevice` (`FOREGROUND_SERVICE_CONNECTED_DEVICE`).

**Use case:** Continuous Data Transfer to an External Device. If the list has nothing that fits, choose Other and use the description.

**Description**

> The user connects to a Bluetooth LED garland and turns on "Show status icon". The service keeps the Bluetooth connection to that garland while the user is in another app, and reconnects it when it comes back in range, restoring its light and mode. A notification is shown the whole time. The service is off by default and stops when the user turns the switch off or disconnects the garlands.

**If the task is deferred**

> The garland disconnects when the user leaves the app, so it cannot be controlled right away when they return.

**If the task is interrupted**

> The Bluetooth link drops. A garland that was switched off and on, or carried out of range, does not get its light and mode back until the user opens the app again.

**Video (52 seconds):** `store/video/foreground-service-demo.mp4`. Upload it to YouTube as unlisted, then paste the link here. It shows:

1. Open the app and tap a garland to connect it.
2. Tap a mode, so the garland visibly changes.
3. Turn on **Show status icon** and allow notifications.
4. Go to the home screen and pull down the notification shade to show the notification.
5. Return to the app and change the mode again.

## 5. Tests and release

1. **Internal testing:** upload `app-play-release.aab` and install it from the test link on your own phone. Uninstall the older app with the same id first.
2. **Closed testing:** finish the forms above, create an email list of testers, and send them the opt-in link. At least 12 people must stay opted in for 14 days in a row, so invite 15 to 20.
3. **Production:** use the button on the Dashboard after the 14 days. The questions and draft answers are in [production-access.md](production-access.md).

Message for testers:

> Hi! I made an Android app that controls LED garlands and lamps. Google asks for 12 testers for 14 days before I can publish it. Please open the link, join the test, install the app, and keep it installed for at least 14 days. Open it a few times and tell me what does not work. If you have an LED garland with Bluetooth, Wi-Fi, or an infrared remote, please try it. Thank you!

## Bluetooth library license

The app uses `flutter_blue_plus`. Its license is free for personal use and nonprofits. It requires a paid license for use by or for a for-profit company, and for commercial use by individuals. The code currently declares `License.nonprofit` in `lib/ble/lamp_connection.dart`.

If you publish for a company, sell the app, or earn money from it, buy the license first and change that line to `License.commercial`. If you are not sure, ask the author of the library.
