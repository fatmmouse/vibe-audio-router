# vibe-audio-router

> 戴耳机听歌时一按语音输入，音乐就变闷？这个 Hammerspoon 配置让 Mac 自动用外接领夹麦，耳机全程保持高音质。还能合盖自动断耳机、开盖重连，且不影响蓝牙近端解锁。

## 它解决什么

四个 Vibe Coding 时恼人的音频 / 蓝牙问题：

| 痛点 | 这个项目怎么解 |
|---|---|
| 戴蓝牙耳机听歌，一按语音输入（豆包 / macOS 听写 / Whisper / Superwhisper），耳机音乐突然变闷 | 自动把系统输入切到**外接领夹麦**（如 DJI Mic Mini），耳机不再被切到通话模式，保持高音质 |
| 蓝牙领夹麦一连上，系统输出被它劫持，听歌变成单声道 | 检测到输出被领夹麦劫持时，**自动把输出拉回耳机** |
| 合盖想断开耳机，但关蓝牙会让 [BLE Unlock](https://github.com/ts1/BLEUnlock)（靠近解锁）失效 | 合盖只断开耳机这一条连接，**蓝牙电源保持常开** |
| 蓝牙领夹麦按 Fn 录音，**开头几个字被吞** | 去 **[vibe-mic-keepalive](https://github.com/fatmmouse/vibe-mic-keepalive)** 安装 keepalive 服务，让 HFP/SCO 音频通路始终在线 |

## 适合谁

- 用语音输入写代码的 Vibe Coder
- 有外接领夹麦（DJI Mic Mini / Rode 等）+ 蓝牙耳机
- 用 Mac，愿意装 Hammerspoon
- （加分）用 BLE Unlock 这类蓝牙近端解锁工具

## 5 分钟上手

**1. 装依赖**
```bash
brew install --cask hammerspoon
brew install blueutil
```
打开 Hammerspoon，授权辅助功能 / 麦克风权限。

**2. 下载**
```bash
git clone https://github.com/fatmmouse/vibe-audio-router.git
```

**3. 查你的设备名 + MAC**
```bash
cd vibe-audio-router && bash tools/list_devices.sh
```

**4. 填 CONFIG**：把仓库 `init.lua` 复制到 `~/.hammerspoon/init.lua`（已有配置就合并），改顶部 `CONFIG`：
```lua
local CONFIG = {
    primary_mic  = "DJI Mic Mini-58FCB1",     -- 你的领夹麦完整名
    fallback_mic = "你的蓝牙耳机名",
    builtin_mic  = "MacBook Air麦克风",
    headset         = "你的蓝牙耳机名",
    builtin_speaker = "MacBook Air扬声器",
    headset_bt_addr          = "41-42-df-b5-10-c0",   -- 你的耳机 MAC
    disconnect_mic_on_sleep  = false,
    primary_mic_bt_addr      = "88-29-85-58-fc-b1",
}
```

**5. 重载**：Hammerspoon 菜单栏图标 → Reload Config，或 `hs -c 'hs.reload()'`。

自检：
```bash
hs -c 'return (type(routeAudio)=="function") and "OK" or "FAIL"'
```

## 防吞字：蓝牙麦 keepalive

如果你用**蓝牙直连**的领夹麦做语音输入，按 Fn 时可能会吞前几个字——这是蓝牙 HFP/SCO 通路建立延迟导致的，Hammerspoon 音频路由解决不了。

我单独做成了 **[vibe-mic-keepalive](https://github.com/fatmmouse/vibe-mic-keepalive)**，让 ffmpeg 持续保持通路在线，按 Fn 不吞字。需要的话去那个仓库安装。

## 行为速查

| 场景 | 自动发生 |
|---|---|
| 戴耳机 + 开领夹麦，按语音输入 | 用领夹麦，耳机继续高音质听歌 |
| 领夹麦没开 | 退回耳机麦 |
| 耳机也没戴 | 退回内置麦 |
| 输出被领夹麦劫持 | 自动拉回耳机 |
| 合盖 | 断开耳机（蓝牙保持开），BLE Unlock 照常 |
| 开盖 | 重连耳机 → 几秒后音频重新路由 |
| 重启 | 设备重连后自动路由 |

## 和 BLE Unlock 共存（关键差异化）

很多「合盖断蓝牙」脚本直接 `blueutil --power 0` 关掉整个蓝牙 —— 这会让靠蓝牙 RSSI 信号近端解锁 / 远端锁屏的工具（BLE Unlock / Near Lock 等）直接失明。

本项目**绝不关蓝牙电源**，合盖时只 `blueutil --disconnect <耳机MAC>` 断开耳机这一条连接。iPhone / Apple Watch 全程保持连接，BLE Unlock 正常工作。

## 原理一句话

语音输入工具只认「系统默认输入设备」。所以不绑按键、不改 App 设置，只要让「系统默认输入」始终跟随当前在线的、最好的麦 —— 戴着耳机开着领夹麦，按 FN 时系统自动用领夹麦，耳机麦不被激活，就不会切到 HFP，音乐不变闷。

## FAQ

**Q：领夹麦名字为什么带一串后缀（DJI Mic Mini-58FCB1）？**
A：那是 MAC 地址末段，区分同型号设备。`list_devices.sh` 列出的就是完整名，照抄。

**Q：没有外接领夹麦，只有蓝牙耳机，能用吗？**
A：能跑，但耳机仍会触发 HFP（因为输入还是耳机麦）。本项目最大价值在「外接麦优先」，配个领夹麦体验才完整。

**Q：不想合盖断耳机？**
A：把 `CONFIG.headset_bt_addr` 留空、或删掉 init.lua 第二块代码。

**Q：改了 CONFIG 没生效？**
A：确认 reload 了；Hammerspoon 菜单 → Console 看红字；跑自检命令。

## 深入 / 排错

见 **[docs/HOW_IT_WORKS.md](docs/HOW_IT_WORKS.md)** —— HFP/A2DP 协议、macOS 音频路由机制、Hammerspoon API、blueutil 的坑、BLE Unlock 原理、边界情况和完整排错决策树。

## License

MIT
