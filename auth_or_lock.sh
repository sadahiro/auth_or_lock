#!/usr/bin/env bash
# auth_or_lock.sh — Show an auth dialog; lock screen on timeout, cancel, or failure.

TIMEOUT=60

# ── 1. Show the initial modal dialog ─────────────────────────────────────────
# Returns: "Authenticate", "Lock Now", or "" (timeout/dismissed)
CHOICE=$(osascript <<EOF
set dlg to display dialog "Your session requires authentication. You have ${TIMEOUT} seconds to authenticate before the screen locks." ¬
    with title "Authentication Required" ¬
    buttons {"Lock Now", "Authenticate"} ¬
    default button "Authenticate" ¬
    cancel button "Lock Now" ¬
    giving up after ${TIMEOUT}
if gave up of dlg then
    return "timeout"
end if
return button returned of dlg
EOF
2>/dev/null)

EXIT_CODE=$?

# Any non-"Authenticate" outcome → lock immediately
if [[ "$CHOICE" != "Authenticate" ]] || [[ $EXIT_CODE -ne 0 ]]; then
    echo "$(date): locking — choice='${CHOICE}' exit=${EXIT_CODE}" >> /tmp/auth_or_lock.log
    /usr/bin/osascript -e 'tell application "System Events" to keystroke "q" using {command down, control down}'
    # Belt-and-suspenders: CGSession -suspend
    /usr/bin/CGSession -suspend 2>/dev/null || true
    exit 0
fi

# ── 2. User chose Authenticate — invoke Touch ID via JXA LocalAuthentication ──
AUTH_RESULT=$(osascript -l JavaScript <<'JXAEOF'
ObjC.import('LocalAuthentication');
ObjC.import('Foundation');

var context = $.LAContext.alloc.init;
var error = $();
var canEval = context.canEvaluatePolicyError($.LAPolicyDeviceOwnerAuthentication, error);

if (!canEval) {
    'unavailable';
} else {
    // Synchronise the async LA call with a semaphore
    var sema = $.dispatch_semaphore_create(0);
    var __result = 'pending';

    context.evaluatePolicyLocalizedReasonReply(
        $.LAPolicyDeviceOwnerAuthentication,
        'Authenticate to unlock your session',
        function(success, err) {
            __result = success ? 'success' : 'failure';
            $.dispatch_semaphore_signal(sema);
        }
    );

    $.dispatch_semaphore_wait(sema, $.DISPATCH_TIME_FOREVER);
    __result;
}
JXAEOF
)

echo "$(date): auth result='${AUTH_RESULT}'" >> /tmp/auth_or_lock.log

if [[ "$AUTH_RESULT" == "success" ]]; then
    # Authentication succeeded — do nothing, session continues
    exit 0
else
    # Failed, unavailable, or any other result → lock
    echo "$(date): locking after failed/unavailable auth" >> /tmp/auth_or_lock.log
    /usr/bin/CGSession -suspend 2>/dev/null || true
    exit 0
fi
