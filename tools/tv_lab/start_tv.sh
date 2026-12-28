#!/usr/bin/env bash
# One emulator, up and trusting the lab's archive.org. start_tv.sh IMAGE PROFILE RAM_MB HEAP_MB DISK CERTS_DIR
set -euo pipefail
image=$1 profile=$2 ram=$3 heap=$4 disk=$5 certs=$6
export ANDROID_AVD_HOME=$HOME/.android/avd; mkdir -p "$ANDROID_AVD_HOME"
bin=$ANDROID_HOME/cmdline-tools/latest/bin
{ yes 2>/dev/null || true; } | "$bin/sdkmanager" --licenses >/dev/null 2>&1 || true
"$bin/sdkmanager" --install emulator platform-tools "$image" >/dev/null
echo no | "$bin/avdmanager" create avd --force -n lab -k "$image" -d "$profile"
cfg=$ANDROID_AVD_HOME/lab.avd/config.ini
set_() { sed -i "/^$1 *=/d" "$cfg"; echo "$1=$2" >> "$cfg"; }
set_ hw.ramSize "$ram"; set_ vm.heapSize "$heap"; set_ disk.dataPartition.size "$disk"
set_ hw.cpu.ncore 4; set_ hw.keyboard yes; set_ hw.gpu.enabled yes; set_ hw.gpu.mode swiftshader_indirect
sudo chmod 666 /dev/kvm
# archive.org is this machine; every other name is itself.
sudo dnsmasq --port=53 --listen-address=127.0.0.1 --bind-interfaces --no-resolv --server=127.0.0.53 --address=/archive.org/10.0.2.2
nohup "$ANDROID_HOME/emulator/emulator" -avd lab -no-window -no-boot-anim -no-snapshot -no-audio -no-metrics \
  -gpu swiftshader_indirect -dns-server 127.0.0.1 > emulator.log 2>&1 &
export PATH=$ANDROID_HOME/platform-tools:$PATH
timeout 120 adb wait-for-device
for _ in $(seq 150); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ] || { tail -50 emulator.log; exit 1; }
adb root; sleep 3; adb wait-for-device
adb push "$certs"/*.0 /data/local/tmp/ >/dev/null
adb shell 'set -e; d=/system/etc/security/cacerts; mkdir -p /data/local/tmp/ca; cp $d/* /data/local/tmp/ca/
  mount -t tmpfs tmpfs $d; cp /data/local/tmp/ca/* /data/local/tmp/*.0 $d/; chown root:root $d/*; chmod 644 $d/*; chcon u:object_r:system_file:s0 $d/*'
adb shell 'settings put global private_dns_mode off; settings put global window_animation_scale 0; settings put global stay_on_while_plugged_in 7; settings put secure screensaver_enabled 0; settings put system screen_off_timeout 2147483647; input keyevent 224'
adb shell 'getprop ro.build.version.release; getprop ro.build.characteristics; getprop dalvik.vm.heapsize; getprop dalvik.vm.heapgrowthlimit; getprop ro.product.cpu.abilist; grep MemTotal /proc/meminfo; df -h /data | tail -1; ping -c1 archive.org | head -1' | tee device.txt
