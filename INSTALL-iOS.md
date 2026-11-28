# Install GameLog on iPhone

GameLog isn't on the App Store yet. On iPhone you install it with **SideStore**, a free app that installs apps using your own Apple ID and keeps them working from your phone.

You need:

- An iPhone or iPad on iOS 14 or later
- A free Apple ID (a spare one is fine)
- A Windows PC, Mac or Linux computer, **once**, for setting up SideStore

Setup takes about 20–30 minutes the first time. After that you never need the computer again.

## 1. Install SideStore

Follow the official guide at **https://docs.sidestore.io**. It walks you through:

1. Installing SideStore on your phone from the computer
2. Creating a pairing file, which lets SideStore sign apps without the computer
3. Turning on Developer Mode (iOS 16 and later), in Settings › Privacy & Security
4. Installing the small VPN helper app SideStore uses to talk to your phone

When SideStore opens on your phone and shows your Apple ID, you're done with the computer.

## 2. Add the GameLog source

A source is how SideStore finds GameLog and its updates.

1. Open SideStore and go to **Sources**.
2. Tap **+** and paste this address:

   ```
   https://raw.githubusercontent.com/HashTito1/GameLog/main/sidestore/source.json
   ```

3. Tap **GameLog** in the source and tap **Get**.

Or download `GameLog-<version>.ipa` from the [latest release](https://github.com/HashTito1/GameLog/releases/latest) and open it with SideStore. With this route you have to update by hand.

## 3. Keep it working (every 7 days)

With a free Apple ID, apps you install yourself work for 7 days at a time. SideStore renews them for you:

- **Automatically:** SideStore refreshes in the background. Keep the VPN helper app installed, and open SideStore now and then.
- **By hand:** open SideStore, go to **My Apps** and tap **Refresh All**.

If you miss a refresh, GameLog won't open until you refresh it. Nothing is lost: your ratings, library and friends are stored in your account.

## Updates

When a new version comes out, it appears in SideStore under **My Apps** with an **Update** button. GameLog's own "update available" message is for Android only and doesn't show on iPhone.

## If something goes wrong

- **"Unable to verify app" or the app won't open:** refresh it in SideStore.
- **Refresh fails with a connection error:** open the VPN helper app, make sure it's connected, then refresh again.
- **"Maximum number of apps":** a free Apple ID can have 3 apps installed this way at once, SideStore included. Remove one you don't use.
- **SideStore stopped working after an iOS update:** check https://docs.sidestore.io for an updated version. This sometimes takes a few days after a big iOS release.
