#!/bin/bash
# Spike S1-S3 in the VM: build the probe app, open it; compare the helper's screen-capture grant when
# spawned by the app vs started from ssh. Usage: copy this folder to /tmp/s1 in the VM, run ./run.sh
set -u; cd /tmp/s1; rm -rf Probe.app result.txt child.sock
A=Probe.app/Contents; mkdir -p $A/MacOS
swiftc -O -swift-version 5 child.swift -o $A/MacOS/probe-child 2>&1 | grep -v warning
swiftc -O -swift-version 5 parent.swift -o $A/MacOS/probe-parent 2>&1 | grep -v warning
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>dev.lens.s1probe</string><key>CFBundleExecutable</key><string>probe-parent</string>
<key>CFBundleName</key><string>S1Probe</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>
P
codesign -s - -f $A/MacOS/probe-child && codesign -s - -f Probe.app
open -n Probe.app
for i in $(seq 1 40); do grep -q '^done\|^timeout' result.txt 2>/dev/null && break; sleep 1; done
echo "--- spawned by Probe.app (opened like Lens; no grant):"; cat result.txt; echo
echo "--- the same helper started from ssh (sshd holds a grant):"
(Probe.app/Contents/MacOS/probe-child /tmp/s1/direct.sock & P=$!; sleep 4; kill $P) 2>&1 | sed -n 2,3p
pkill -x UserNotificationCenter 2>/dev/null; pkill -f probe-parent 2>/dev/null; true
