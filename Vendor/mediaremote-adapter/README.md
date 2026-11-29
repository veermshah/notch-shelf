# mediaremote-adapter (vendored)

From https://github.com/ungive/mediaremote-adapter at commit 9e9dcbe4f05e322a35e818c256b3e960c3a74f28,
BSD 3-Clause License (see LICENSE). Unchanged; the test client is left out (only its header, which the adapter includes, is kept).

GoldenNotch uses it to read what's playing in any app, including YouTube in a browser, on macOS 15.4
and later, where apps can no longer read Now Playing directly. `scripts/build-app.sh` compiles it into
`MediaRemoteAdapter.framework` inside the app, and the app runs `/usr/bin/perl mediaremote-adapter.pl`
with it. Everything stays on the Mac.
