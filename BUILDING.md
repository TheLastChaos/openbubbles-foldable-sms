# Build the Android alpha

The Windows build produces a debug-signed APK for ARM64 Android phones. Its
package ID is `com.bluebubbles.messaging.alpha`. It can be installed alongside
the standard OpenBubbles app. Android keeps both apps’ data and sign-ins
separate. Updates to your alpha install must use the same signing key, so keep
your local Android debug keystore across builds.

## Prerequisites

- Git, Windows PowerShell 5.1 or later, and Flutter **3.24.0** on `PATH`.
- JDK **21**, with `JAVA_HOME` pointing to its install directory.
- The Android SDK with Android Platform **36**, Build-Tools **35.0.0** or
  later, and accepted SDK licenses. Set `ANDROID_HOME` to the SDK directory if it is
  outside the standard Windows location.
- A local **OpenBubbles 1.15.0 ARM64** APK split or XAPK containing
  `lib/arm64-v8a/librust_lib_bluebubbles.so` with the SHA-256 below. An XAPK
  must contain `config.arm64_v8a.apk`. You can also supply the matching `.so`
  directly. Obtain the input independently from a source you trust.

```text
D8E7FC7F7A56D93634B7FE827AE7F2A8BE3A39DD29D4A200A81CB7D959C110DA
```

## Get the OpenBubbles build input

The tested XAPK is OpenBubbles **1.15.0**, version code **20002229**, for
**arm64-v8a**. Choose the May 6, 2026 entry from the third-party mirror.
[APKPure version archive](https://apkpure.net/openbubbles/com.openbubbles.messaging/versions)

The same XAPK is also available from this fork’s GitHub pre-release.
[Download the XAPK from GitHub](https://github.com/TheLastChaos/openbubbles-foldable-sms/releases/download/alpha-20261205/OpenBubbles_1.15.0_APKPure.xapk)

The full XAPK used for verification has this SHA-256:

```text
9E2337F1BF0CA5545E1B744A2B5A439A47D383B18E1860C1224222F757FBE4BD
```

Pass the downloaded XAPK to the build helper as shown below. The helper
extracts the ARM64 library and verifies its SHA-256 against the separate
library checksum in Prerequisites.

## Clone and build

```powershell
git clone https://github.com/TheLastChaos/openbubbles-foldable-sms.git
Set-Location openbubbles-foldable-sms
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-alpha.ps1 -StockApk 'C:\Downloads\OpenBubbles_1.15.0_APKPure.xapk'
```

Use `-StockNativeLibrary 'C:\path\librust_lib_bluebubbles.so'` to supply the
single native library. The helper initializes the pinned Git submodules over
HTTPS and applies the tracked patches from `patches/`. These are working-tree
changes inside the submodules. Rerunning the helper recognizes patches that
already apply in reverse. Use a fresh clone if your submodule edits conflict
with a patch.

The helper resolves the lockfile, sets up the Flutter Android build files,
and uses the separately supplied native library for this one Gradle invocation.
It verifies the package ID, included ABI, library hash, and APK signature.
Successful builds print the SHA-256 and path of the APK.

```text
build/app/outputs/apk/alpha/debug/app-alpha-debug.apk
```

To verify the default SMS app components in the packaged APK, run the following
check with Android SDK Command-line Tools installed. It works offline and accepts
`-Apk 'C:\path\to\release.apk'` to inspect a downloaded alpha.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\verify-sms-role.ps1
```

Gradle may download the Android packages and Maven dependencies required by
the project during its first build. The helper creates an empty, ignored `.env`
asset when needed and keeps existing `.env` files intact.

## iMessage activation

The published source contains the fork’s Dart and Android UI, SMS changes, and
available native source and dependencies. A build from only the public source
lacks the provisioning inputs needed by the stock iMessage activation flow.
Placeholders can let a build compile while Apple Push Service setup fails at
runtime. The local-input build above packages the exact ARM64 native runtime
from the matching upstream version for compatibility with the fork’s Flutter
bridge. The installable alpha already includes this library.

The APK works on ARM64 devices supported by the upstream library and Android
environment. The stock native library also limits compatibility with devices
that require 16 KB ELF segment alignment.
