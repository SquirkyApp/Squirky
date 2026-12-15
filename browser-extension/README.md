# Squirky full-page browser capture

Optional local companion for Chrome, Microsoft Edge, and Brave on macOS.
Safari, Firefox, browser settings pages, PDF viewers, extension pages, and pages
where extensions cannot run are not supported by this companion.

## Setup

1. Run `scripts/install-browser-capture-host.sh` from the Squirky repository.
   This copies the Python host into the current user's
   `~/Library/Application Support/Squirky/BrowserCapture` and registers it for
   Chrome, Edge, and Brave. It uses the existing Python 3 installation.
2. In your browser's extensions page (`chrome://extensions`, `edge://extensions`,
   or `brave://extensions`), enable Developer mode, choose **Load unpacked**, and
   select `~/Library/Application Support/Squirky/BrowserCapture/extension`.
   The installer copies the extension there so it survives repository moves.
   Review the permission prompt.
   Expected extension ID: `njapaknacbgjljkmnmohiegjohkkfgoo`.
3. Pin **Squirky Full Page Capture**. Open the page to capture, click the
   extension, and choose **Capture page**. Keep the popup open and leave the tab,
   browser size, and zoom unchanged until it finishes.

The resulting PNG opens in Squirky through its image document handler. That
handler copies the original to the clipboard and opens the annotation editor.
After drawing, choose **Copy PNG** again to copy edits. The native host's cache
files live in `~/Library/Caches/Squirky/BrowserCaptures`; they are local,
owner-readable files and are not automatically deleted by this version.

## Behavior and limits

- Captures only the page for which you explicitly invoke the extension; it has
  `activeTab`, `scripting`, and `nativeMessaging` permissions. There is no remote
  upload, debugger access, or all-sites permission.
- Scrolls the main document, captures visible tiles at most once every 600 ms,
  and stitches them into one original-scale PNG. Your scroll position is restored
  on completion/failure; a 90-second watchdog restores it if the popup is closed.
- Up to 64 million pixels, 30,000 pixels per side, 80 tiles, and 41 MB encoded PNG
  bytes. Pages taller/wider than this show an error rather than silently truncate.
- Fixed/sticky elements appear in the first tile and are hidden for later tiles,
  then restored. Nested scrolling panes, virtualized lists, lazy loading,
  animations, and changing page layout may produce incomplete content or seams.
  Capture a region/window instead when a page does not stitch well.
- The host validates framing, base64, PNG structure/CRC, dimensions, and bounded
  decompression before writing the local file. Only its pinned extension origin
  is allowed by the browser host manifest. The host only opens a PNG in the
  installed Squirky app; it does not execute page-provided commands.
- Host/extension setup is manual and optional. A browser tab cannot be captured
  directly from an arbitrary native-app button using `activeTab`; click the
  extension to grant that one capture. This limitation avoids permanent access
  to all your tabs.

## Verification

`python3 browser-extension/test_native_host.py` covers valid private PNG writes,
native-message bounds/truncation/version checks, corrupt PNGs, bad base64,
oversized dimensions, excessive decompression, and manifest/origin consistency.
`node --check browser-extension/popup.js` checks JavaScript syntax.
Actual Chromium capture/stitch/native-open still requires a loaded extension and
physical browser acceptance; automated unit checks do not prove that path.

API references: [Chrome tabs capture](https://developer.chrome.com/docs/extensions/reference/api/tabs),
[activeTab](https://developer.chrome.com/docs/extensions/develop/concepts/activeTab),
[native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging).
