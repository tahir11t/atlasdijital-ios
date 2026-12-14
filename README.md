# Atlasdijital for iPhone

Connects an iPhone to Atlasdijital on a Windows PC on the same Wi-Fi: see, play and start downloads, and save them to Photos.
The PC does the downloading, so it must be on with Atlasdijital 3.2 or newer open and **Phone** turned on.

## Build (Codemagic)
Start the workflow **iPhone app (free Apple ID)** from `codemagic.yaml`. The result is `Atlasdijital.ipa`, not signed.
Install it with a tool that signs with your own Apple ID (for example Sideloadly). With a free Apple ID it runs for 7 days, then install it again.

## Code
- `Sources/Connection.swift`: pairing with the QR code; the secret address is kept in the Keychain.
- `Sources/PhonePage.swift`: shows the PC's phone page.
- `Sources/Saver.swift`: copies files and adds them to Photos.
- `project.yml`: XcodeGen project description.
