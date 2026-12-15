# Reporting sensitive issues

Do not post private reports in Issues, Discussions or pull requests. When **Security → Report a vulnerability** is available on this repository, use that private form. Otherwise, ask a maintainer to enable private reporting without disclosing any details. Never include credentials, personal screenshots, signing files or raw diagnostics.

Please include the revision, macOS version, affected component and observed impact using a synthetic example. Indicate whether the optional audio driver or browser extension was enabled. The active development branch is the only version under review during the source preview.

## Local builds

Build from a revision you trust. Use a test account with sample windows. Avoid granting permissions to unrelated builds. The app can control windows and capture visible data when authorized. Skip the optional system audio component unless you are testing it specifically. This project does not distribute a notarized build yet.
