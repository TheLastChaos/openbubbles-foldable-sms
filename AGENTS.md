# Building the Android alpha

Follow [BUILDING.md](BUILDING.md) to reproduce the ARM64 alpha. It lists the toolchain versions, submodule setup and required local APK input.

- Preserve the existing foldable navigation and keep local SMS and iMessage history in separate conversations.
- Use the existing TelephonyPlus SMS path for carrier texts. Keep MMS sending disabled.
- Use the pinned upstream submodules and the patches in `patches/`. The build helper applies the patches when necessary. Keep each patch relative to its own submodule.
- Keep generated APKs, extracted app binaries, signing files and local build settings outside source control. The binary-backed alpha uses the native library from the user-supplied OpenBubbles 1.15.0 ARM64 split.
- Run `flutter test --no-pub test telephony_plus/test` after applying the dependency patches. Verify the APK signature and embedded ARM64 library before distributing an artifact. Fresh iMessage activation requires a device test.
