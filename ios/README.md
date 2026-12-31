# My Mobile Online — iOS App (`SwiftUI` + `ReplayKit`)

Android ke saath same self-hosted server (`http://192.168.1.33:3001`) aur same React dashboard par iPhone connect karne ke liye native iOS project.

## Kya Included Hai
- **`MyMobileOnline/`** — SwiftUI main app (Auto-Pair / Token Pair, 10s telemetry, `NWPathMonitor` network info, battery, RAM/storage, thermal, timezone/locale, `DCAppAttestService` App Attest client, URL-scheme Quick Open)
- **`BroadcastExtension/`** — `ReplayKit` Broadcast Upload Extension (system-wide screen capture → resized JPEG → WebSocket live stream)
- **`Shared/`** — App Group (`group.com.mymobileonline.agent`) config sharing main app & extension ke beech
- **`project.yml`** — XcodeGen specification
- **`.github/workflows/build-ios.yml`** — macOS runner par unsigned `.ipa` build karke artifact upload karta hai

## Windows Se Build & Sideload Kaise Karein (No Mac Needed)

### 1. Apple USB Driver Install Karo (Sirf Ek Baar)
Sideloadly ko iPhone detect karne ke liye `Apple Mobile Device Service` chahiye:
```powershell
winget install Apple.iTunes
```
Install hone ke baad iPhone screen unlock karke **"Trust This Computer?" → Trust** tap karo.

### 2. GitHub Actions Par `.ipa` Compile Karo
1. Project ko apne private GitHub repo me push karo (`.env` aur `AUTO_PAIR_KEY` gitignored hain).
2. Repo → **Settings → Secrets and variables → Actions** me add karo:
   - `DEFAULT_SERVER_URL`: `http://192.168.1.33:3001`
   - `AUTO_PAIR_KEY`: apna `server/.env` wala key (optional — agar blank rakho to QR/token se pair kar sakte ho)
3. Repo → **Actions → Build iOS IPA (Unsigned) → Run workflow**.
4. Build finish hone par **`MyMobileOnline-unsigned-ipa`** artifact download karke unzip karo → `MyMobileOnline-unsigned.ipa`.

### 3. Sideloadly Se Connected iPhone Par Install Karo
1. PC par **Sideloadly** kholo (`iDevice` me tumhara iPhone dikhega).
2. `MyMobileOnline-unsigned.ipa` drag & drop karo.
3. Apna **Apple ID** enter karke **Start** click karo.
4. Install hone ke baad iPhone par:
   - **Settings → General → VPN & Device Management → [Apple ID] → Trust**
   - **Settings → Privacy & Security → Developer Mode → ON** (agar prompt aaye)
5. App kholo → **Auto-Pair** / Token Pair → **Broadcast** icon tap → **`MMO Live Screen` → Start Broadcast**!

## Important Apple Limitations
- **Live Screen Stream, Telemetry, App Attest, URL-scheme Quick Open:** Supported!
- **Remote Cursor / Touch / Swipe / Nav Buttons:** Blocked by Apple on non-jailbroken iPhones (dashboard automatically switches to `iOS View-Only Stream` mode).
- **Full Server-Side App Attest & TestFlight:** Needs a Paid Apple Developer Program account ($99/yr) with `com.apple.developer.devicecheck.appattest-environment` entitlement enabled.
