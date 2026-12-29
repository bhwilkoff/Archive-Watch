#!/usr/bin/env bash
# One emulator, up, that finds the lab where archive.org should be. start_tv.sh IMAGE PROFILE RAM_MB HEAP_MB DISK
set -euo pipefail
image=$1 profile=$2 ram=$3 heap=$4 disk=$5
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
# archive.org is this machine (the address the workflow gave it); every other name is itself.
sudo dnsmasq --port=53 --listen-address=127.0.0.1 --bind-interfaces --no-resolv --server=127.0.0.53 --address=/archive.org/10.99.0.1
export PATH=$ANDROID_HOME/platform-tools:$PATH
up() {
  nohup "$ANDROID_HOME/emulator/emulator" -avd lab -no-window -no-boot-anim -no-snapshot -no-audio -no-metrics -wipe-data \
    -gpu swiftshader_indirect -dns-server 127.0.0.1 >> emulator.log 2>&1 &
  emulator=$!
  for _ in $(seq 150); do
    sleep 2
    [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] || continue
    # "Booted" comes before the services answer.
    timeout 20 adb shell 'set -e; pm path android >/dev/null; settings put global private_dns_mode off; settings put global window_animation_scale 0
      settings put global stay_on_while_plugged_in 7; settings put secure screensaver_enabled 0; settings put system screen_off_timeout 2147483647
      input keyevent 224' 2>/dev/null && return 0
  done
  return 1
}
# A runner's first start of an emulator now and then hangs. One more, then it is broken.
up || { tail -20 emulator.log; echo "::warning::the device did not start; once more"; kill "$emulator" || true; sleep 5; adb kill-server; up; } || { tail -50 emulator.log; exit 1; }
sleep 10
adb shell 'getprop ro.build.version.release; getprop ro.build.characteristics; getprop dalvik.vm.heapsize; getprop dalvik.vm.heapgrowthlimit; getprop ro.product.cpu.abilist; grep MemTotal /proc/meminfo; df -h /data | tail -1; pm list features | grep -i leanback || true' | tee device.txt
for _ in $(seq 20); do name=$(adb shell 'ping -c1 -W1 archive.org 2>&1 | head -1'); case $name in *10.99.0.1*) break ;; esac; sleep 3; done
echo "$name" | tee -a device.txt
case $name in *10.99.0.1*) ;; *) echo "::error::archive.org is not the lab on this device"; exit 1 ;; esac
