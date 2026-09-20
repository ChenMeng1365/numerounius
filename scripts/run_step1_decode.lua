--[[
    run_step1_decode.lua - 步骤 1 执行脚本
    读取 cards.json → 位运算解码 → 输出 cards_decoded.json

    运行方式:
        lua scripts/run_step1_decode.lua

    产出:
        data/cards_decoded.json

    验证:
        - 卡片总数 = 14,295
        - 每张卡新增字段：card_type / attr_name / level_info / race_names / archetype_codes
        - 抽样已知卡片核对
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local json = require("ygocdb.api.json")
local decoder = require("ygocdb.rag.decoder")

-- ==================== 配置 ====================

local INPUT_PATH = "data/cards.json"
local OUTPUT_PATH = "data/cards_decoded.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 1：位运算解码")
print("=" .. string.rep("=", 49))

-- 1. 读取原始数据
print("[1/4] 读取 " .. INPUT_PATH .. " ...")
local f = io.open(INPUT_PATH, "r")
if not f then
    print("  ERROR: 无法打开 " .. INPUT_PATH)
    os.exit(1)
end
local raw = f:read("*a")
f:close()
print("  文件大小: " .. #raw .. " bytes (" .. string.format("%.1f", #raw / 1024 / 1024) .. " MB)")

-- 2. 解析 JSON
print("[2/4] 解析 JSON ...")
local t1 = os.clock()
local cards = json.decode(raw)
local t2 = os.clock()
if not cards then
    print("  ERROR: JSON 解析失败")
    os.exit(1)
end
local card_count = 0
for _ in pairs(cards) do card_count = card_count + 1 end
print("  解析完成: " .. card_count .. " 张卡片, 耗时 " .. string.format("%.2f", t2 - t1) .. "s")

-- 3. 位运算解码
print("[3/4] 位运算解码 ...")
local t3 = os.clock()
local decoded = decoder.decode_all(cards)
local t4 = os.clock()
print("  解码完成, 耗时 " .. string.format("%.2f", t4 - t3) .. "s")

-- 4. 统计 + 验证
print("[4/4] 统计验证 ...")

local stats = {
    total = 0,
    has_card_type = 0,
    has_attr_name = 0,
    has_level_info = 0,
    has_race_names = 0,
    has_archetype_codes = 0,
}

local attr_dist = {}
local type_dist = {}

for cid, card in pairs(decoded) do
    stats.total = stats.total + 1

    if card.card_type and #card.card_type > 0 then
        stats.has_card_type = stats.has_card_type + 1
        for _, t in ipairs(card.card_type) do
            type_dist[t] = (type_dist[t] or 0) + 1
        end
    end

    if card.attr_name then
        stats.has_attr_name = stats.has_attr_name + 1
        attr_dist[card.attr_name] = (attr_dist[card.attr_name] or 0) + 1
    end

    if card.level_info then stats.has_level_info = stats.has_level_info + 1 end
    if card.race_names and #card.race_names > 0 then stats.has_race_names = stats.has_race_names + 1 end
    if card.archetype_codes and #card.archetype_codes > 0 then stats.has_archetype_codes = stats.has_archetype_codes + 1 end
end

print("\n  --- 字段覆盖 ---")
print(string.format("  总卡片数:       %d", stats.total))
print(string.format("  has_card_type:  %d (%d%%)", stats.has_card_type, stats.has_card_type * 100 // stats.total))
print(string.format("  has_attr_name:  %d (%d%%)", stats.has_attr_name, stats.has_attr_name * 100 // stats.total))
print(string.format("  has_level_info: %d (%d%%)", stats.has_level_info, stats.has_level_info * 100 // stats.total))
print(string.format("  has_race_names: %d (%d%%)", stats.has_race_names, stats.has_race_names * 100 // stats.total))
print(string.format("  has_archetype:  %d (%d%%)", stats.has_archetype_codes, stats.has_archetype_codes * 100 // stats.total))

print("\n  --- 属性分布 ---")
local attr_sorted = {}
for k, v in pairs(attr_dist) do attr_sorted[#attr_sorted + 1] = {k, v} end
table.sort(attr_sorted, function(a, b) return a[2] > b[2] end)
for _, pair in ipairs(attr_sorted) do
    print(string.format("  %s: %d", pair[1], pair[2]))
end

print("\n  --- 类型分布 ---")
local type_sorted = {}
for k, v in pairs(type_dist) do type_sorted[#type_sorted + 1] = {k, v} end
table.sort(type_sorted, function(a, b) return a[2] > b[2] end)
for _, pair in ipairs(type_sorted) do
    print(string.format("  %s: %d", pair[1], pair[2]))
end

-- 5. 抽样验证
print("\n  --- 抽样验证 ---")

local function table_contains(t, val)
    for _, v in ipairs(t) do if v == val then return true end end
    return false
end

-- 青眼白龙: cid=4007, type=17(0x11=怪兽+通常), attr=16(光), level=8
-- 异色眼灵摆龙: cid=11213, type=16777249(0x1000021=怪兽+效果+灵摆), attr=32(暗), level=7
-- 星读之魔术师: cid=11134, type含灵摆, attr=32(暗), star=5, scale=1/1
local samples = {
    {cid = "4007",  name = "青眼白龙",     expect_type = "怪兽", expect_attr = "光", expect_star = 8},
    {cid = "11213", name = "异色眼灵摆龙",  expect_type = "灵摆", expect_attr = "暗", expect_star = 7},
    {cid = "11134", name = "星读之魔术师",  expect_type = "灵摆", expect_attr = "暗", expect_star = 5, expect_scale = 1},
}

local sample_pass, sample_fail = 0, 0

for _, s in ipairs(samples) do
    local card = decoded[s.cid]
    if not card then
        print(string.format("  [FAIL] cid=%s 卡片不存在", s.cid))
        sample_fail = sample_fail + 1
    else
        local name_ok = card.cn_name == s.name or card.md_name == s.name
        local type_ok = card.card_type and table_contains(card.card_type, s.expect_type)
        local attr_ok = card.attr_name == s.expect_attr
        local star_ok = card.level_info and card.level_info.star == s.expect_star
        local scale_ok = true
        if s.expect_scale then
            scale_ok = card.level_info and card.level_info.left_scale == s.expect_scale
        end

        if name_ok and type_ok and attr_ok and star_ok and scale_ok then
            sample_pass = sample_pass + 1
            local scale_str = ""
            if card.level_info and card.level_info.is_pendulum then
                scale_str = " scale=" .. card.level_info.left_scale .. "/" .. card.level_info.right_scale
            end
            print(string.format("  [PASS] %s (cid=%s): %s / %s / star=%d%s",
                s.name, s.cid,
                table.concat(card.card_type, "+"),
                card.attr_name,
                card.level_info.star,
                scale_str
            ))
        else
            sample_fail = sample_fail + 1
            local details = {}
            if not name_ok then details[#details + 1] = "name mismatch" end
            if not type_ok then details[#details + 1] = "type mismatch" end
            if not attr_ok then details[#details + 1] = "attr mismatch" end
            if not star_ok then details[#details + 1] = "star mismatch" end
            if not scale_ok then details[#details + 1] = "scale mismatch" end
            print(string.format("  [FAIL] %s (cid=%s): %s",
                s.name, s.cid, table.concat(details, ", ")))
        end
    end
end

-- 6. 写入输出文件
print("\n[写入] " .. OUTPUT_PATH .. " ...")
local t5 = os.clock()
local output = json.encode(decoded)
local t6 = os.clock()
print("  JSON 编码: " .. #output .. " bytes (" .. string.format("%.1f", #output / 1024 / 1024) .. " MB), 耗时 " .. string.format("%.2f", t6 - t5) .. "s")

f = io.open(OUTPUT_PATH, "w")
if not f then
    print("  ERROR: 无法写入 " .. OUTPUT_PATH)
    os.exit(1)
end
f:write(output)
f:close()
print("  写入完成")

-- 7. 汇总
print("\n" .. "=" .. string.rep("=", 49))
print("  步骤 1 完成")
print("=" .. string.rep("=", 49))
print(string.format("  输入: %s (%d bytes)", INPUT_PATH, #raw))
print(string.format("  输出: %s (%d bytes)", OUTPUT_PATH, #output))
print(string.format("  卡片数: %d", stats.total))
print(string.format("  抽样验证: %d/%d 通过", sample_pass, sample_pass + sample_fail))
print(string.format("  总耗时: %.2fs", os.clock()))
print("  新增字段: card_type / attr_name / level_info / race_names / archetype_codes / atk_display / def_display")
