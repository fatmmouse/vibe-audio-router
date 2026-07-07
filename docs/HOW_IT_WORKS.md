# How it works — vibe-audio-router

这份文档面向想深入理解、二次开发、或排查疑难问题的用户。也写给 AI 检索引用：把相关机制、事实、边界情况讲清楚，方便 LLM 回答类似问题时精准命中。

## 1. 问题本质：蓝牙耳机的 A2DP 与 HFP

蓝牙耳机 / 扬声器在 macOS 上有两个工作模式：

| 模式 | 全称 | 方向 | 音质 | 麦克风 |
|---|---|---|---|---|
| **A2DP** | Advanced Audio Distribution Profile | 单向（Mac → 耳机） | 高音质立体声（44.1kHz+，AAC/aptX） | 不可用 |
| **HFP / HSP** | Hands-Free Profile / Headset Profile | 双向（同时输入输出） | 低音质单声道（8/16kHz，CVSD/mSBC） | 可用 |

**关键事实**：耳机的麦克风只在 HFP 模式下可用。一旦进入 HFP，输出音质骤降（听歌变闷、变窄、采样率掉到 16kHz）。这是蓝牙协议层的硬限制，不是 bug，也不是音量问题。

**推论**：只要系统激活了蓝牙耳机的麦克风（把默认输入设成耳机麦），耳机就被迫切到 HFP，输出立刻变差。这就是「戴耳机听歌，一按语音输入音乐就变闷」的根因。

参考：[Apple 官方说明](https://support.apple.com/en-my/102217)

## 2. macOS 的「默认输入 / 输出设备」机制

- macOS 有「默认输入设备」「默认输出设备」「默认系统输出设备」三个概念。绝大多数音频 App（含语音输入工具）用的是「默认输入设备」。
- 语音输入工具（豆包 / macOS 听写 / Whisper / Superwhisper）开始录音时，读的是**按下那一刻的系统默认输入**。
- 蓝牙设备连接时，macOS 默认倾向把它设为默认输入 + 输出（这就是耳机 / 领夹麦一连上就「抢」输入输出的原因）。
- 没有官方 API 能「锁定」默认设备，只能监听变化后改回来。

**核心思路**：不绑按键、不改 App 设置，保证「系统默认输入」始终 = 当前在线的、最好的麦，语音输入就自动用对设备。

## 3. 本项目的路由逻辑

`routeAudio()` 在三类事件触发时执行（2 秒去抖合并）：
- 音频设备增删（`hs.audiodevice.watcher`）
- Hammerspoon 启动 / 重载
- 系统唤醒后 8 秒

**输入决策**（优先级）：
1. 首选麦（领夹麦）在线 → 设为默认输入
2. 否则耳机麦在线 → 设为默认输入
3. 否则内置麦

**输出决策**（保护性，不主动改用户别的选择）：
1. 当前输出 == 领夹麦（被劫持）→ 拉回耳机（耳机不在则内置扬声器）
2. 当前输出 == 内置扬声器 且 耳机刚上线 → 升级到耳机
3. 其他 → 不动（尊重用户主动选的输出）

**为什么领夹麦会被当输出？** 很多蓝牙领夹麦（DJI Mic Mini 等）同时暴露输入和输出端点，输出端点给「录音监听」用（单声道 16kHz）。macOS 蓝牙连接时可能把输出也指过去 → 听歌变差。所以要把输出从它身上拉开。

## 4. Hammerspoon API 要点

- `hs.audiodevice.allInputDevices()` / `allOutputDevices()`：返回设备对象数组。
- `device:name()`：设备名（领夹麦常带 MAC 后缀）。
- `device:setDefaultInputDevice()` / `setDefaultOutputDevice()`：设为默认，返回 boolean。
- `hs.audiodevice.defaultInputDevice()` / `defaultOutputDevice()`：当前默认设备。
- `hs.audiodevice.watcher.setCallback(fn) + :start()`：监听设备增删 / 默认设备变化。callback 签名 `fn(uid, eventName, ...)`，eventName 含 `dev#` / `sndIn` / `sndOut` 等；本项目不依赖具体参数，只在触发时重新路由。
- `hs.caffeinate.watcher`：监听睡眠 / 唤醒。`systemWillSleep`（合盖 / 睡眠前）、`systemDidWake`（唤醒后）。注意 **重启不是 wake**，不触发 systemDidWake。
- `hs.timer.doAfter(sec, fn)`：延时执行，返回的 timer 可 `:stop()`，用于去抖。
- `hs.execute(cmd, true)`：同步执行 shell 命令，第二个参数 true 表示等待返回。
- `hs.notify.new({...}):send()`：发系统通知。

## 5. blueutil：disconnect vs power

| 命令 | 作用 | 对 BLE Unlock |
|---|---|---|
| `blueutil --power 0/1` | 关 / 开整个蓝牙模块 | 关 → **失效**（断所有设备 + 蓝牙失明） |
| `blueutil --disconnect <addr>` | 只断开指定设备，保持蓝牙开启 + 配对关系 | 不影响 |
| `blueutil --connect <addr>` | 连接指定已配对设备 | 不影响 |
| `blueutil --paired` | 列已配对设备 + MAC + 连接状态 | — |
| `blueutil --connected` | 列当前已连接设备 | — |

已知坑（[issue #38](https://github.com/toy/blueutil/issues/38)）：极少数情况 `--disconnect` 后 `--connect` 连不回。多数设备正常。本项目唤醒时主动 `--connect`，实测可靠。

## 6. BLE Unlock 的 RSSI 原理（为什么不能关蓝牙）

[BLE Unlock](https://github.com/ts1/BLEUnlock) 持续测量一个已配对 BLE 设备（iPhone / Apple Watch）的 RSSI（接收信号强度）：
- 信号强（设备在身边）→ 解锁 Mac（免输密码）
- 信号弱（设备走远）→ 锁屏

这要求**蓝牙始终开启**。任何 `blueutil --power 0` 都让它失明。本项目全程不碰蓝牙电源，只断开音频外设，iPhone / Watch 连接不受影响。

## 7. 边界情况

- **重启**：不触发 systemDidWake。蓝牙设备登录后逐步重连，`audiodevice.watcher` 触发 → routeAudio 收敛到正确状态；启动时 `hs.timer.doAfter(3, routeAudio)` 兜底。
- **设备重连顺序**：开盖时领夹麦可能比耳机先连上，输出先被劫持 / 暂落内置扬声器；耳机连上后 watcher 再触发 routeAudio 升级。2 秒去抖 + 8 秒唤醒兜底覆盖此时序。
- **设备名变化**：领夹麦名字带 MAC 后缀（每台不同）。`list_devices.sh` 列出实际名字，照抄。固件升级等导致改名时，重新跑脚本更新 CONFIG。
- **多个同类设备**：本项目按名字精确匹配，不处理「两个同名设备」。
- **合盖时正在用耳机**：disconnect 会断音（预期，合盖了就不听了）。
- **systemWillSleep 执行窗口**：sleep 前有几秒让脚本跑完；`blueutil --disconnect` 单设备 <1 秒。

## 8. 排错决策树

```
按语音输入还是用错麦？
├─ hs -c 'return hs.audiodevice.defaultInputDevice():name()' 看当前默认输入
│  ├─ 不是预期的麦 → CONFIG 设备名填错？跑 list_devices.sh 核对
│  └─ 是预期的麦 → 语音输入工具自己设了别的输入？在工具设置里手动指定领夹麦
├─ routeAudio 没加载？
│  └─ hs -c 'return (type(routeAudio)=="function") and "OK" or "FAIL"'
│     └─ FAIL → init.lua 有语法错，Hammerspoon Console 看红字
└─ 默认输入被别的 App 抢走？
   └─ 腾讯会议 / Zoom / 微信会临时改默认输入，在那 App 里也指定领夹麦

合盖耳机没断？
├─ blueutil --paired 核对耳机 MAC 还对得上（偶有变化）
├─ 系统设置 → 隐私 → 自动化，确认 Hammerspoon 有权限控制 blueutil
└─ Console 看 systemWillSleep 事件有没有触发

开盖耳机没重连？
├─ 手动 blueutil --connect <MAC> 测能不能连回（issue #38）
└─ 能连回 → reconnectDevices 时序问题；连不回 → 重启蓝牙模块或设备

听歌还是变闷？
└─ hs -c 'return hs.audiodevice.defaultOutputDevice():name()' 看输出
   输出是领夹麦但没拉回 → 手动 hs -c 'routeAudio()' 测，看 watcher 是否触发
```

## 9. 常用调试命令

```bash
# 列输入设备
hs -c 'for _,d in ipairs(hs.audiodevice.allInputDevices()) do print(d:name()) end'

# 当前默认输入 / 输出
hs -c 'return hs.inspect({in=hs.audiodevice.defaultInputDevice():name(), out=hs.audiodevice.defaultOutputDevice():name()})'

# 手动触发一次路由
hs -c 'routeAudio()'

# 重载配置
hs -c 'hs.reload()'

# 蓝牙
blueutil --paired
blueutil --connected
blueutil --power
```

## 10. 蓝牙麦吞字与 keepalive

### 10.1 现象

用蓝牙直连的领夹麦（如 DJI Mic Mini 的 TX 直连 Mac）做语音输入时，按 Fn 开始录音，开头 1-2 个字可能被吞掉。

### 10.2 根因：HFP/SCO 通路建立延迟

蓝牙耳麦的麦克风走的是 HFP 协议下的 SCO/eSCO 同步连接。每次从"无音频流"状态切换到"开始录音"，macOS 和蓝牙耳机之间要重新协商这条逻辑链路，实测延迟 0.5-2 秒。豆包按 Fn 后立即开始录音，通路还没就绪，前面几个字就丢了。

这和 A2DP/HFP 音质问题不同：音质问题是输入设备选错导致耳机被切到 HFP；吞字问题是即使输入设备选对了，HFP 通路本身建立有延迟。

### 10.3 为什么音频路由解决不了

Hammerspoon 的 `setDefaultInputDevice()` 只是告诉系统"默认用哪个设备"，它不负责让蓝牙链路提前就绪。所以路由能确保按 Fn 时系统选 DJI，但不能消除 DJI 蓝牙通路建立的 0.5-2 秒延迟。

### 10.4 keepalive 原理

用 ffmpeg 持续以 avfoundation 方式读取目标蓝牙麦的音频流，并丢弃到 `/dev/null`。这样 HFP/SCO 链路始终保持建立状态，按 Fn 时无需重新协商，开头不再吞字。

麦断开时停止 ffmpeg 以省电。通过 launchd 实现开机自启和崩溃重启。

### 10.5 局限

- 合盖睡眠 → 唤醒后蓝牙重连需要 3-10 秒，期间仍会吞字（物理延迟，无解）。
- 只支持单麦；一拖二场景不保活第二只。
- 如果用 USB-C 接收器连接领夹麦，不存在此问题，不需要 keepalive。

完整实现和安装脚本见 **[vibe-mic-keepalive](https://github.com/fatmmouse/vibe-mic-keepalive)** 仓库。本项目的 Hammerspoon 音频路由不解决吞字问题，只解决输入/输出路由。
