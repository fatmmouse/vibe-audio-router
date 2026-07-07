-- ============================================================
-- vibe-audio-router  —  Mac 音频 & 蓝牙自动化（Hammerspoon）
--
-- 解决两个 Vibe Coding 痛点：
--   1. 戴耳机听歌时按语音输入，耳机音乐突然变闷 → 自动把输入切到外接领夹麦
--   2. 合盖想断开耳机但不能关蓝牙（BLE Unlock 依赖）→ 只断耳机这条连接，蓝牙常开
--
-- 依赖：Hammerspoon  +  blueutil (brew install blueutil)
-- 用法：填下面 CONFIG 区 → Hammerspoon reload
-- ============================================================

require('hs.ipc')  -- 开启 hs 命令行工具，方便调试（可选，但推荐）

-- ############################################################
-- ##                                                          ##
-- ##   👇  用户配置区 —— 一般只需改这里  👇                  ##
-- ##                                                          ##
-- ############################################################
-- 设备名 / MAC 怎么查？终端跑：bash tools/list_devices.sh
local CONFIG = {
    ---- 输入麦克风（按优先级从高到低）----
    primary_mic  = "DJI Mic Mini-XXXXXX",  -- 首选：外接领夹麦（在线就用它）。注意领夹麦名字常带 MAC 后缀，要填完整
    fallback_mic = "你的蓝牙耳机名",        -- 次选：耳机自带的麦（首选不在时用）
    builtin_mic  = "MacBook Air麦克风",     -- 兜底：内置麦。MacBook Pro 用户改成 "MacBook Pro麦克风"

    ---- 输出 ----
    headset         = "你的蓝牙耳机名",      -- 首选输出：耳机
    builtin_speaker = "MacBook Air扬声器",   -- 兜底输出：内置扬声器

    ---- 合盖断开 ----
    headset_bt_addr          = "XX-XX-XX-XX-XX-XX",  -- 耳机的蓝牙 MAC（blueutil --paired 查）
    disconnect_mic_on_sleep  = false,                 -- true = 合盖也断开领夹麦；false = 只断耳机
    primary_mic_bt_addr      = "XX-XX-XX-XX-XX-XX",  -- 领夹麦的蓝牙 MAC（仅当上面 = true 时需要）
}
-- ############################################################
-- ##   👆  用户配置区结束，下面一般不用动  👆                ##
-- ############################################################

-- 从 CONFIG 派生设备表
local INPUT_DEVICES = {
    primary   = CONFIG.primary_mic,
    secondary = CONFIG.fallback_mic,
    fallback  = CONFIG.builtin_mic,
}
local OUTPUT_DEVICES = {
    primary  = CONFIG.headset,
    fallback = CONFIG.builtin_speaker,
}
-- 合盖时要断开的设备（只放音频外设，绝不放手机/手表/iPad —— BLE Unlock 依赖）
local SLEEP_DISCONNECT = {
    { addr = CONFIG.headset_bt_addr, name = CONFIG.headset },
}
if CONFIG.disconnect_mic_on_sleep then
    table.insert(SLEEP_DISCONNECT, { addr = CONFIG.primary_mic_bt_addr, name = CONFIG.primary_mic })
end


-- ====================  逻辑（与具体设备无关）====================

local function findInput(name)
    for _, dev in ipairs(hs.audiodevice.allInputDevices()) do
        if dev:name() == name then return dev end
    end
    return nil
end

local function findOutput(name)
    for _, dev in ipairs(hs.audiodevice.allOutputDevices()) do
        if dev:name() == name then return dev end
    end
    return nil
end

-- 决策并切换输入 / 输出
function routeAudio()
    ---- 输入：首选麦优先 ----
    local inTarget
    if findInput(INPUT_DEVICES.primary) then
        inTarget = INPUT_DEVICES.primary
    elseif findInput(INPUT_DEVICES.secondary) then
        inTarget = INPUT_DEVICES.secondary
    else
        inTarget = INPUT_DEVICES.fallback
    end
    local currentIn = hs.audiodevice.defaultInputDevice():name()
    if inTarget and currentIn ~= inTarget then
        local dev = findInput(inTarget)
        if dev and dev:setDefaultInputDevice() then
            hs.notify.new({title="🎤 输入已切换", informativeText=inTarget}):send()
        end
    end

    ---- 输出：耳机优先，绝不走领夹麦的监听通道 ----
    -- 1) 输出被领夹麦劫持 → 拉回耳机（耳机不在则内置扬声器）
    -- 2) 当前在内置扬声器、但耳机已在线 → 升级到耳机
    -- 3) 其他（你主动选的输出设备）→ 不干预
    local BAD_OUTPUT = INPUT_DEVICES.primary  -- 领夹麦不该做输出（它的输出是单声道监听通道）
    local currentOut = hs.audiodevice.defaultOutputDevice():name()
    local headsetOnline = findOutput(OUTPUT_DEVICES.primary) ~= nil
    local outTarget = nil
    if currentOut == BAD_OUTPUT then
        outTarget = headsetOnline and OUTPUT_DEVICES.primary or OUTPUT_DEVICES.fallback
    elseif headsetOnline and currentOut == OUTPUT_DEVICES.fallback then
        outTarget = OUTPUT_DEVICES.primary
    end
    if outTarget then
        local dev = findOutput(outTarget)
        if dev and dev:setDefaultOutputDevice() then
            hs.notify.new({title="🎧 输出已切换", informativeText=outTarget}):send()
        end
    end
end

-- 监听设备增删（插拔 / 蓝牙连接断开都会触发）
-- 去抖 2 秒：开盖重连时设备会接连出现，等尘埃落定再决策一次
local audioDebounce = nil
hs.audiodevice.watcher.setCallback(function()
    if audioDebounce then audioDebounce:stop() end
    audioDebounce = hs.timer.doAfter(2, routeAudio)
end)
hs.audiodevice.watcher:start()

-- Hammerspoon 启动 / 重载时先路由一次
hs.timer.doAfter(3, routeAudio)


-- ============  合盖断开 / 开盖重连（蓝牙常开）============

local function disconnectDevices()
    for _, dev in ipairs(SLEEP_DISCONNECT) do
        hs.execute("blueutil --disconnect " .. dev.addr, true)
    end
    hs.notify.new({title="vibe-audio-router", informativeText="已断开外设（蓝牙保持开启）"}):send()
end

local function reconnectDevices()
    for _, dev in ipairs(SLEEP_DISCONNECT) do
        hs.execute("blueutil --connect " .. dev.addr, true)
    end
    hs.notify.new({title="vibe-audio-router", informativeText="正在重连外设"}):send()
    hs.timer.doAfter(8, routeAudio)  -- 重连几秒后重新路由音频
end

local sleepWatcher = hs.caffeinate.watcher.new(function(eventType)
    if eventType == hs.caffeinate.watcher.systemWillSleep then
        disconnectDevices()
    elseif eventType == hs.caffeinate.watcher.systemDidWake then
        reconnectDevices()
    end
end)
sleepWatcher:start()
