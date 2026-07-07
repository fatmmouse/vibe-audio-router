#!/usr/bin/env bash
# 列出当前 Mac 的音频设备名 + 蓝牙配对设备 MAC，帮你填 init.lua 的 CONFIG 区。
# 用法：bash tools/list_devices.sh

echo "=============================="
echo " vibe-audio-router 设备清单"
echo "=============================="
echo

echo "【输入设备（麦克风）】→ 填 CONFIG 的 primary_mic / fallback_mic / builtin_mic"
echo "-------------------------------------------"
if command -v hs >/dev/null 2>&1; then
  hs -c 'for _,d in ipairs(hs.audiodevice.allInputDevices()) do print("  " .. d:name()) end' 2>/dev/null \
    || echo "  (hs 命令失败，确认 Hammerspoon 在运行、且 init.lua 里 require('hs.ipc') 已加载)"
else
  echo "  (未安装 Hammerspoon 命令行工具 hs，先装 Hammerspoon 并在其菜单勾选安装 CLI)"
fi
echo

echo "【输出设备（扬声器 / 耳机）】→ 填 CONFIG 的 headset / builtin_speaker"
echo "-------------------------------------------"
if command -v hs >/dev/null 2>&1; then
  hs -c 'for _,d in ipairs(hs.audiodevice.allOutputDevices()) do print("  " .. d:name()) end' 2>/dev/null \
    || echo "  (hs 命令失败)"
else
  echo "  (未安装 hs)"
fi
echo

echo "【蓝牙配对设备 MAC】→ 填 CONFIG 的 headset_bt_addr / primary_mic_bt_addr"
echo "-------------------------------------------"
if command -v blueutil >/dev/null 2>&1; then
  blueutil --paired 2>/dev/null | sed 's/^/  /'
else
  echo "  (未安装 blueutil，先装：brew install blueutil)"
fi
echo

cat <<'TIP'
提示：
 · 领夹麦（如 DJI Mic Mini）的设备名通常带 MAC 后缀（例如 "DJI Mic Mini-58FCB1"），
   要把完整名填进 primary_mic，否则匹配不上。
 · 蓝牙 MAC 用 blueutil 输出里的 address 字段（连字符格式，如 41-42-df-b5-10-c0）。
 · 填完 CONFIG 区，在 Hammerspoon 菜单点 Reload Config（或终端 hs -c 'hs.reload()'）。
TIP
