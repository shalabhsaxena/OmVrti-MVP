#!/usr/bin/env bash
# Local-only dual-platform smoke test (not production authentication).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/expo-launch-test"
PORT=8082
IOS_ID="${IOS_ID:-4EAED634-D6D2-4463-BE9E-D1AA596A1AE0}"
AVD="${ANDROID_AVD:-Medium_Phone_API_36.1}"
CACHE="$ROOT/.expo-smoke-test"
mkdir -p "$CACHE"

for c in node npm npx xcrun adb emulator curl lsof; do
  command -v "$c" >/dev/null || { echo "Missing $c; no global changes made."; exit 1; }
done
[[ "$(node -v)" == v20.19.4 ]] || { echo "Use your existing Node v20.19.4."; exit 1; }
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Port $PORT occupied; stop your previous test server first."; exit 1
fi

if [[ ! -e "$APP" ]]; then
  npx --yes create-expo-app@3 "$APP" --template blank@54 --yes
fi
[[ -f "$APP/package.json" ]] || { echo "Incomplete test project: $APP"; exit 1; }
cd "$APP"
node -e 'const v=require("./package.json").dependencies?.expo||""; if(!/^[~^]?54\./.test(v)) {console.error("Expected Expo SDK 54; refusing to alter other SDKs."); process.exit(1)}'
if [[ ! -f node_modules/expo/bin/cli ]]; then npm install; fi

# This is the dedicated test app, not the real mobile project.
if [[ -f App.js && ! -f App.js.pre-login-test ]]; then cp App.js App.js.pre-login-test; fi
cat > App.js <<'JS'
import React, { useState } from 'react';
import { View, Text, TextInput, Pressable, StyleSheet, KeyboardAvoidingView, Platform } from 'react-native';

export default function App() {
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [message, setMessage] = useState('');
  const preview = () => {
    if (!username.trim() || !password) {
      setMessage('Enter a username and password.');
      return;
    }
    setPassword('');
    setMessage('Form validated. Database authentication not connected yet.');
  };
  return (
    <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={s.page}>
      <View style={s.card}>
        <Text style={s.brand}>OmVrti MVP</Text>
        <Text style={s.heading}>Sign in</Text>
        <Text style={s.label}>Username or email</Text>
        <TextInput style={s.input} value={username} onChangeText={setUsername}
          placeholder="you@example.com" autoCapitalize="none" autoCorrect={false} />
        <Text style={s.label}>Password</Text>
        <TextInput style={s.input} value={password} onChangeText={setPassword}
          placeholder="Enter password" secureTextEntry autoCapitalize="none" autoCorrect={false} />
        <Pressable accessibilityRole="button" onPress={preview} style={s.button}>
          <Text style={s.buttonText}>Sign in</Text>
        </Pressable>
        <Text style={s.note}>Local demo · Authentication not connected</Text>
        {!!message && <Text accessibilityLiveRegion="polite" style={s.note}>{message}</Text>}
      </View>
    </KeyboardAvoidingView>
  );
}
const s = StyleSheet.create({
  page:{flex:1,justifyContent:'center',padding:24,backgroundColor:'#edf3f5'},
  card:{padding:24,borderRadius:20,backgroundColor:'#fff'},
  brand:{color:'#16665b',fontWeight:'800',fontSize:19,marginBottom:24},
  heading:{fontWeight:'700',fontSize:28,marginBottom:22,color:'#142d35'},
  label:{fontWeight:'600',color:'#142d35',marginBottom:7},
  input:{borderWidth:1,borderColor:'#aebdc2',borderRadius:10,padding:14,marginBottom:18,color:'#142d35'},
  button:{backgroundColor:'#16665b',padding:15,borderRadius:10,alignItems:'center'},
  buttonText:{fontWeight:'700',color:'#fff',fontSize:16},
  note:{marginTop:12,color:'#52636b',fontSize:13,lineHeight:19}
});
JS

# Start the isolated Metro server BEFORE opening either client.
METRO_PID=""
TAIL_PID=""
cleanup() {
  if [[ -n "$TAIL_PID" ]]; then kill "$TAIL_PID" 2>/dev/null || true; fi
  if [[ -n "$METRO_PID" ]]; then kill "$METRO_PID" 2>/dev/null || true; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "Starting Metro on port $PORT..."
CI=1 node node_modules/expo/bin/cli start --localhost --port "$PORT" > "$CACHE/metro.log" 2>&1 &
METRO_PID=$!
tail -n +1 -f "$CACHE/metro.log" &
TAIL_PID=$!
READY=0
for ((i=0;i<90;i++)); do
  if curl -fsS --max-time 2 "http://127.0.0.1:$PORT/status" 2>/dev/null | grep -q 'packager-status:running'; then
    READY=1
    break
  fi
  kill -0 "$METRO_PID" 2>/dev/null || break
  sleep 2
done
if [[ "$READY" != 1 ]]; then
  echo "Metro did not start. Check $CACHE/metro.log."
  exit 1
fi
echo "Metro is running: http://127.0.0.1:$PORT/status"
# iOS uses the Mac loopback; Android uses its host-loopback alias.
IOS_URL="exp://127.0.0.1:$PORT"
ANDROID_URL="exp://10.0.2.2:$PORT"

launch_ios() {
  echo "Opening iPhone 17..."
  if ! xcrun simctl list devices booted | grep -F "$IOS_ID" >/dev/null; then
    xcrun simctl boot "$IOS_ID" || return 1
  fi
  xcrun simctl bootstatus "$IOS_ID" -b || return 1
  open -a DeviceHub || true
  if ! xcrun simctl get_app_container "$IOS_ID" host.exp.Exponent app >/dev/null 2>&1; then
    local ios_app="${EXPO_IOS_APP:-$CACHE/ExpoGo.app}"
    if [[ ! -d "$ios_app" ]]; then
      # The previous archive may have extracted directly into ios/.
      if [[ -f "$CACHE/ios/Info.plist" && -x "$CACHE/ios/Expo Go" ]]; then
        mkdir -p "$ios_app" || return 1
        cp -R "$CACHE/ios/." "$ios_app/" || return 1
      elif [[ -d "$CACHE/ios/Expo Go.app" ]]; then
        ios_app="$CACHE/ios/Expo Go.app"
      fi
    fi
    if [[ ! -f "$ios_app/Info.plist" ]]; then
      echo "iOS Expo Go is missing. Set EXPO_IOS_APP to the extracted .app."
      return 1
    fi
    xcrun simctl install "$IOS_ID" "$ios_app" || return 1
  fi
  # Do not use Expo CLI's i shortcut: Xcode uses DeviceHub.
  xcrun simctl openurl "$IOS_ID" "$IOS_URL" || return 1
  echo "iOS launch request sent."
}

find_avd() {
  local serial
  for serial in $(adb devices | awk '/^emulator-.*[[:space:]]+device$/ {print $1}'); do
    if [[ "$(adb -s "$serial" emu avd name 2>/dev/null | head -1 | tr -d '\r')" == "$AVD" ]]; then
      printf '%s\n' "$serial"
      return 0
    fi
  done
  return 1
}

launch_android() {
  local android_id i apk attempt foreground
  adb start-server || return 1
  android_id="$(find_avd || true)"
  if [[ -z "$android_id" ]]; then
    echo "Starting Android AVD: $AVD"
    nohup emulator -avd "$AVD" > "$CACHE/android.log" 2>&1 &
  fi
  for ((i=0;i<120;i++)); do
    android_id="$(find_avd || true)"
    if [[ -n "$android_id" && "$(adb -s "$android_id" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; then
      break
    fi
    sleep 2
  done
  if [[ -z "$android_id" ]] || [[ "$(adb -s "$android_id" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]]; then
    echo "Android boot timed out. Check $CACHE/android.log."
    return 1
  fi
  if ! adb -s "$android_id" shell pm path host.exp.exponent 2>/dev/null | grep -q '^package:'; then
    apk="${EXPO_ANDROID_APK:-$CACHE/expo-android.apk}"
    if [[ ! -f "$apk" ]]; then
      echo "Android Expo Go is missing. Set EXPO_ANDROID_APK to the SDK 54 APK."
      return 1
    fi
    adb -s "$android_id" install "$apk" || return 1
  fi

  echo "Connecting Android ($android_id) to Metro..."
  adb -s "$android_id" reverse "tcp:$PORT" "tcp:$PORT" || return 1
  adb -s "$android_id" shell input keyevent KEYCODE_WAKEUP || true
  adb -s "$android_id" shell wm dismiss-keyguard || true
  # Boot completion can precede a usable Android home screen.
  echo "Waiting 15 seconds for Android to settle..."
  sleep 15
  for ((attempt=1;attempt<=3;attempt++)); do
    echo "Opening Android Expo Go (attempt $attempt of 3)..."
    # Reproduce the manually verified sequence, including the delay.
    adb -s "$android_id" shell am force-stop host.exp.exponent || return 1
    sleep 2
    if adb -s "$android_id" shell am start -W -a android.intent.action.VIEW -d "$ANDROID_URL" -p host.exp.exponent; then
      sleep 15
      foreground="$(adb -s "$android_id" shell dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity|mResumedActivity' || true)"
      if [[ "$foreground" == *host.exp.exponent* ]]; then
        echo "Android Expo Go is in the foreground. Allow time for the bundle to load."
        return 0
      fi
      echo "Expo Go is not in the foreground yet."
    fi
    if [[ "$attempt" -lt 3 ]]; then
      echo "Retrying Android in 5 seconds..."
      sleep 5
    fi
  done
  echo "Android did not stay in the foreground after 3 attempts."
  return 1
}

# A device error must NOT shut down Metro or block the other platform.
# Run both launch sequences independently so an Android boot does not delay iOS.
launch_ios &
IOS_LAUNCH_PID=$!
launch_android &
ANDROID_LAUNCH_PID=$!
wait "$IOS_LAUNCH_PID" || echo "iOS launch needs attention; Metro is still running."
wait "$ANDROID_LAUNCH_PID" || echo "Android launch needs attention; Metro is still running."

echo ""
echo "iOS URL: $IOS_URL"
echo "Android URL: $ANDROID_URL"
echo "Confirm the OmVrti MVP login screen on both devices."
echo "Keep this terminal open while recording. Ctrl+C stops Metro."
echo "Local demo only; PostgreSQL authentication is not connected."
echo "Metro log: $CACHE/metro.log"

# Keep the server alive even when one client fails to launch.
wait "$METRO_PID"
