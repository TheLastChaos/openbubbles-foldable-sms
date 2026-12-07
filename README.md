# OpenBubbles Foldable SMS

**[Download the ARM64 alpha APK](https://github.com/TheLastChaos/openbubbles-foldable-sms/releases/download/alpha-20261207-2/app-alpha-debug-arm64-20261207-2.apk)**

An unofficial Android fork of [OpenBubbles](https://github.com/OpenBubbles/openbubbles-app), based on the [foldable-layout fork](https://github.com/michaelmendoza42/openbubbles-app-foldable). It adds two-way, plain-text carrier SMS in the app, imports SMS history from Android’s shared message store, and keeps SMS and iMessage conversations in the same list as separate threads. Google Messages can remain the default SMS app.

In builds with the default SMS option, open **Settings → Application Settings → Default SMS app** to open Android Contacts shortcuts and standard browser SMS links in OpenBubbles. For a phone number, OpenBubbles checks iMessage availability before choosing a conversation. Tapping an incoming SMS notification opens the carrier SMS thread. With RCS turned off, OpenBubbles can handle ordinary text messages on its own. You can switch back in Android’s default app settings.

The alpha sends plain-text carrier SMS and supports iMessage attachments. MMS sending and RCS are unavailable.

[Build the ARM64 alpha](BUILDING.md) to install it alongside standard OpenBubbles. The build requires a matching native library from a local copy of OpenBubbles 1.15.0.

## Upstream OpenBubbles

OpenBubbles is an open-source and cross-platform ecosystem of apps aimed to bring Apple platform services to Android and Windows! With OpenBubbles, you'll be able to send messages, media, and much more to your friends and family.

**Upstream iMessage setup requires access to a Mac and an Apple ID.**

Key Features:

- Send/receive emoji reactions 
- Send formatted messages (bold, italic, etc)
- Edit messages
- Unsend messages 
- Call your friends on FaceTime
- Answer calls from your friends on FaceTime
- See friends' locations on FindMy
- Join and Sync iCloud Shared Albums
- See typing indicators
- Receive stickers
- Create and manage group chats
- Add an icon to personalize your group chat 
- Send images and videos
- Forward SMS to/from connected Macs or other devices with OpenBubbles

If you need help setting up the app, have any issues or feature requests, or just want to come hang out, feel free to join our Discord, linked below! We hope you enjoy using the app!

## Useful links

* Our Website: [here](https://openbubbles.app)
* Discord: [here](https://discord.gg/98fWS4AQqN)!
    - We highly encourage users to join to get in direct communication with the developers and community
* GitHub: [here](https://github.com/OpenBubbles)
    - Please submit any issues with the app here so we can properly track them! Remember to search before opening a ticket :)

## Getting Started

[Quickstart](https://openbubbles.app/quickstart.html)
