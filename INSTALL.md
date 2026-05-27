# auth_or_lock — Installation Guide

## Overview

`auth_or_lock.sh` runs every 5 minutes via launchd. It shows a dialog giving
you 60 seconds to authenticate with Touch ID (or your password). If you fail,
time out, cancel, or click "Lock Now", the screen locks immediately via
`CGSession -suspend`.

---

## 1. Make the script executable

```bash
chmod +x ~/data/auth_or_lock/auth_or_lock.sh
```

---

## 2. Install the launchd plist

Copy the plist to the LaunchAgents directory:

```bash
cp ~/data/auth_or_lock/com.user.auth-or-lock.plist \
   ~/Library/LaunchAgents/com.user.auth-or-lock.plist
```

---

## 3. Load the launchd job

```bash
launchctl load ~/Library/LaunchAgents/com.user.auth-or-lock.plist
```

To verify it loaded:

```bash
launchctl list | grep auth-or-lock
```

You should see a line with `com.user.auth-or-lock`.

---

## 4. Test manually

Run the script directly to confirm the dialog and authentication work:

```bash
bash ~/data/auth_or_lock/auth_or_lock.sh
```

Or trigger it through launchd immediately:

```bash
launchctl start com.user.auth-or-lock
```

Check logs if anything goes wrong:

```bash
tail -f /tmp/auth_or_lock.log
tail -f /tmp/auth_or_lock_err.log
```

---

## 5. Adjust the timer

The interval is set in the plist's `StartInterval` key (in seconds).

Edit `~/Library/LaunchAgents/com.user.auth-or-lock.plist`, change the value:

```xml
<key>StartInterval</key>
<integer>300</integer>   <!-- 300 = 5 min, 600 = 10 min, 900 = 15 min -->
```

Then reload:

```bash
launchctl unload ~/Library/LaunchAgents/com.user.auth-or-lock.plist
launchctl load   ~/Library/LaunchAgents/com.user.auth-or-lock.plist
```

---

## 6. Unload / Uninstall

Unload (stops future runs, survives reboot if plist stays in place):

```bash
launchctl unload ~/Library/LaunchAgents/com.user.auth-or-lock.plist
```

Full removal:

```bash
launchctl unload ~/Library/LaunchAgents/com.user.auth-or-lock.plist
rm ~/Library/LaunchAgents/com.user.auth-or-lock.plist
```

---

## Note: JXA LocalAuthentication limitation and Swift fallback

The script uses **JXA (JavaScript for Automation)** to call Apple's
`LocalAuthentication` framework. This works on most systems but has a known
limitation: **JXA cannot always present the Touch ID sheet correctly when run
from a non-interactive launchd context**, because the calling process may not
have the required entitlements or Accessibility permissions that a GUI app
would have. In practice the password fallback usually works reliably; Touch ID
may or may not appear depending on your macOS version and security settings.

### Swift helper fallback

For a fully reliable Touch ID prompt, compile a minimal Swift helper:

```swift
// AuthHelper.swift
import LocalAuthentication
import Foundation

let ctx = LAContext()
var err: NSError?
guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
    print("unavailable"); exit(1)
}

let sema = DispatchSemaphore(value: 0)
var result = false
ctx.evaluatePolicy(.deviceOwnerAuthentication,
                   localizedReason: "Authenticate to unlock your session") { ok, _ in
    result = ok
    sema.signal()
}
sema.wait()
print(result ? "success" : "failure")
exit(result ? 0 : 1)
```

Compile and install:

```bash
swiftc AuthHelper.swift -o ~/data/auth_or_lock/AuthHelper
```

Then replace the JXA block in `auth_or_lock.sh` with:

```bash
if ~/data/auth_or_lock/AuthHelper; then
    AUTH_RESULT="success"
else
    AUTH_RESULT="failure"
fi
```

The compiled Swift binary receives the required entitlements from macOS when
launched via launchd with `SessionCreate=true`, making Touch ID fully reliable.
