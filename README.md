# Atlasdijital for iPhone

Downloads videos on the iPhone itself, without a PC: yt-dlp runs inside the app and Apple's own tools join picture and sound.
The **My PC** tab can also connect to Atlasdijital 3.2 or newer on a Windows PC on the same Wi-Fi.

## Build (Codemagic)
Start the workflow **iPhone app (free Apple ID)** from `codemagic.yaml`. The result is `Atlasdijital.ipa`, not signed.
Install it with a tool that signs with your own Apple ID (for example Sideloadly). With a free Apple ID it runs for 7 days, then install it again.

## Code
- `Engine/`: fetches Python and yt-dlp (fixed versions, checked) and the script that drives them.
- `Sources/Downloads.swift`: the queue, the saved list, and joining picture and sound.
- `Sources/Connection.swift`: pairing with the QR code; the secret address is kept in the Keychain.
- `Sources/PhonePage.swift`: shows the PC's phone page.
- `Sources/Saver.swift`: copies files and adds them to Photos.
- `project.yml`: XcodeGen project description.
