#!/usr/bin/env bash
# Builds a synthetic home folder for screenshots, so they never show anyone's files.
#
#   Scripts/make-demo-home.sh /tmp/demo-home
set -euo pipefail
H="${1:?usage: make-demo-home.sh DIR}"
rm -rf "$H"; mkdir -p "$H"
blob() { mkdir -p "$(dirname "$1")"; head -c "$2" /dev/urandom > "$1"; }

# Caches and logs
for app in com.spotify.client com.tinyspeck.slackmacgap com.google.Chrome com.microsoft.VSCode us.zoom.xos com.figma.Desktop; do
  blob "$H/Library/Caches/$app/data.bin" $((RANDOM * 900 + 2000000))
done
for app in Zoom Slack com.example.tool; do blob "$H/Library/Logs/$app/app.log" $((RANDOM * 50 + 100000)); done
blob "$H/Library/Logs/DiagnosticReports/crash.ips" 400000
printf 'not a plist' > "$H/Library/Preferences/com.example.broken.plist"

# Leftovers of removed apps
blob "$H/Library/Application Support/com.oldvendor.PhotoTool/library.db" 48000000
blob "$H/Library/Caches/com.oldvendor.PhotoTool/thumbs.bin" 12000000
blob "$H/Library/Preferences/com.oldvendor.PhotoTool.plist" 4000

# Developer & AI
blob "$H/Library/Developer/Xcode/DerivedData/MyApp-abcdefghijklmnopqrstuvwxyz/Build/a.o" 180000000
blob "$H/Library/Developer/Xcode/DerivedData/Widgets-zyxwvutsrqponmlkjihgfedcba/Build/b.o" 64000000
blob "$H/Library/Developer/Xcode/iOS DeviceSupport/17.5 (21F79)/Symbols/x" 30000000
blob "$H/Library/Developer/Xcode/iOS DeviceSupport/18.2 (22C152)/Symbols/x" 30000000
blob "$H/Library/Developer/Xcode/iOS DeviceSupport/26.1 (23B85)/Symbols/x" 30000000
blob "$H/.npm/_cacache/content-v2/a" 95000000
blob "$H/.gradle/caches/modules-2/a.jar" 70000000
blob "$H/.ollama/models/blobs/sha256-llama" 400000000
blob "$H/.cache/huggingface/hub/models--meta-llama--Llama-3.2-3B/blobs/x" 220000000
blob "$H/Library/Application Support/Slack/Cache/data_1" 60000000

# Files
blob "$H/Movies/Trip to Lisbon.mov" 600000000
blob "$H/Downloads/Xcode_26.xip" 300000000
blob "$H/Downloads/Figma-installer.dmg" 140000000
blob "$H/Documents/Archive 2024.zip" 220000000
blob "$H/Documents/Report final.pdf" 6000000
cp "$H/Documents/Report final.pdf" "$H/Downloads/Report final.pdf"
cp "$H/Documents/Report final.pdf" "$H/Desktop/Report final copy.pdf" 2>/dev/null || { mkdir -p "$H/Desktop"; cp "$H/Documents/Report final.pdf" "$H/Desktop/Report final copy.pdf"; }

# Apps
mkapp() {
  local dir="$H/Applications/$1.app/Contents"; mkdir -p "$dir/MacOS"
  cat > "$dir/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$2</string><key>CFBundleName</key><string>$1</string><key>CFBundleExecutable</key><string>$1</string><key>CFBundleShortVersionString</key><string>3.2</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PLIST
  blob "$dir/MacOS/$1" 30000000
}
mkapp "Pixel Studio" com.pixel.studio
mkapp Slack com.tinyspeck.slackmacgap
mkapp Spotify com.spotify.client
blob "$H/Library/Application Support/com.pixel.studio/projects.db" 25000000

# Background items
mkdir -p "$H/Library/LaunchAgents" "$H/System/LaunchAgents" "$H/System/LaunchDaemons"
cat > "$H/Library/LaunchAgents/com.spotify.webhelper.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>com.spotify.webhelper</string><key>ProgramArguments</key><array><string>/usr/bin/true</string></array></dict></plist>
PLIST
cat > "$H/Library/LaunchAgents/com.oldvendor.updater.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>com.oldvendor.updater</string><key>Program</key><string>/Applications/PhotoTool.app/Contents/MacOS/Updater</string></dict></plist>
PLIST

# Trash
blob "$H/.Trash/Old screenshots.zip" 45000000
echo "Demo home ready at $H"
