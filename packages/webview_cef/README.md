# Vendored `webview_cef` 0.6.2

Copied from the Apache-2.0 `webview_cef` package by hlwhl. Better OQB uses
`flutter_inappwebview` on iOS, iPadOS, macOS and Windows, so this copy keeps the
CEF plugin registered only on Linux, the platform where Better OQB actually
creates a CEF browser.

Upstream registers CEF on macOS as well. Merely registering that plugin starts
Chromium before Dart can choose `flutter_inappwebview`, which can make the macOS
app terminate during launch and also makes every macOS build download and link
an unused CEF binary.

Files under `common/`, `lib/`, `linux/` and `third/` are upstream 0.6.2. The
only intentional change is the platform registration in `pubspec.yaml`; the
upstream license is preserved in `LICENSE`.
