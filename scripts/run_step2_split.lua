--[[
    run_step2_split.lua - 步骤 2 执行脚本
    读取 cards_decoded.json → 拆分效果子句 + 效果类型标注 → 输出 cards_clauses.json

    运行方式:
        lua scripts/run_step2_split.lua

    产出:
        data/cards_clauses.json

    验证:
        - 卡片总数 = 14,295
        - 多子句卡（含 ①②③）≈ 6,523
        - 灵摆卡 pdesc 和 desc 均已拆分
        - 效果类型标注覆盖
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local json = require("ygocdb.api.json")
local splitter = require("ygocdb.rag.clause_splitter")

-- ==================== 配置 ====================

local INPUT_PATH = "data/cards_decoded.json"
local OUTPUT_PATH = "data/cards_clauses.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 2：效果文本拆分")
print("=" .. string.rep("=", 49))

-- 1. 读取解码后的数据
print("[1/4] 读取 " .. INPUT_PATH .. " ...")
local f = io.open(INPUT_PATH, "r")
if not f then
    print("  ERROR: 无法打开 " .. INPUT_PATH .. "，请先运行步骤 1")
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

-- 3. 子句拆分
print("[3/4] 子句拆分 + 效果类型标注 ...")
local t3 = os.clock()
local result = splitter.split_all(cards)
local t4 = os.clock()
print("  拆分完成, 耗时 " .. string.format("%.2f", t4 - t3) .. "s")

-- 4. 统计 + 验证
print("[4/4] 统计验证 ...")

local stats = {
    total = 0,
    has_clauses = 0,
    multi_clause = 0,        -- 含 ①②③ 多子句的卡
    pendulum_split = 0,      -- 灵摆卡（pdesc 非空）
    no_desc = 0,             -- 无效果文本的卡
    total_clauses = 0,       -- 子句总数
    total_pdesc_clauses = 0,
    total_desc_clauses = 0,
}

-- 子句数分布
local clause_count_dist = {}   -- [子句数] = 卡片数
local effect_type_dist = {}    -- [效果类型] = 子句数

for cid, card in pairs(result) do
    stats.total = stats.total + 1
    local clauses = card.clauses or {}
    local nc = #clauses

    if nc > 0 then
        stats.has_clauses = stats.has_clauses + 1
        stats.total_clauses = stats.total_clauses + nc
    else
        stats.no_desc = stats.no_desc + 1
    end

    -- 多子句统计
    if nc > 1 then
        stats.multi_clause = stats.multi_clause + 1
    end

    -- 分布
    clause_count_dist[nc] = (clause_count_dist[nc] or 0) + 1

    -- pdesc / desc 统计
    local has_pdesc = false
    for _, c in ipairs(clauses) do
        if c.source == "pdesc" then
            stats.total_pdesc_clauses = stats.total_pdesc_clauses + 1
            has_pdesc = true
        elseif c.source == "desc" then
            stats.total_desc_clauses = stats.total_desc_clauses + 1
        end
        -- 效果类型统计
        for _, et in ipairs(c.effect_types or {}) do
            effect_type_dist[et] = (effect_type_dist[et] or 0) + 1
        end
    end
    if has_pdesc then
        stats.pendulum_split = stats.pendulum_split + 1
    end
end

print("\n  --- 子句统计 ---")
print(string.format("  总卡片数:       %d", stats.total))
print(string.format("  有子句的卡:     %d", stats.has_clauses))
print(string.format("  无效果文本的卡: %d", stats.no_desc))
print(string.format("  多子句卡(>1):   %d (预期 ~6523)", stats.multi_clause))
print(string.format("  灵摆卡(pdesc):  %d (预期 ~374)", stats.pendulum_split))
print(string.format("  子句总数:       %d", stats.total_clauses))
print(string.format("  pdesc 子句:     %d", stats.total_pdesc_clauses))
print(string.format("  desc 子句:      %d", stats.total_desc_clauses))

print("\n  --- 子句数分布 ---")
local dist_sorted = {}
for n, c in pairs(clause_count_dist) do dist_sorted[#dist_sorted + 1] = {n, c} end
table.sort(dist_sorted, function(a, b) return a[1] < b[1] end)
for _, pair in ipairs(dist_sorted) do
    local bar = string.rep("#", math.min(pair[2] // 200, 40))
    print(string.format("  %2d 子句: %5d 张  %s", pair[1], pair[2], bar))
end

print("\n  --- 效果类型分布 ---")
local et_sorted = {}
for k, v in pairs(effect_type_dist) do et_sorted[#et_sorted + 1] = {k, v} end
table.sort(et_sorted, function(a, b) return a[2] > b[2] end)
for _, pair in ipairs(et_sorted) do
    print(string.format("  %-16s: %d", pair[1], pair[2]))
end

-- 5. 抽样验证
print("\n  --- 抽样验证 ---")

local function table_contains(t, val)
    for _, v in ipairs(t) do if v == val then return true end end
    return false
end

-- 星读之魔术师: pdesc 有 2 条子句 (①②), desc 有 1 条子句 (①)
local sample_pass, sample_fail = 0, 0

local function check_sample(name, cid, checks)
    local card = result[cid]
    if not card then
        print(string.format("  [FAIL] %s (cid=%s): 卡片不存在", name, cid))
        sample_fail = sample_fail + 1
        return
    end
    local clauses = card.clauses or {}
    local all_ok = true
    local details = {}

    for _, check in ipairs(checks) do
        if check.type == "count" then
            if #clauses ~= check.expect then
                all_ok = false
                details[#details + 1] = string.format("clause_count=%d(expect %d)", #clauses, check.expect)
            end
        elseif check.type == "has_marker" then
            local found = false
            for _, c in ipairs(clauses) do
                if c.marker == check.marker and c.source == check.source then
                    found = true
                    break
                end
            end
            if not found then
                all_ok = false
                details[#details + 1] = string.format("missing %s[%s]", check.source, check.marker)
            end
        elseif check.type == "has_effect_type" then
            local found = false
            for _, c in ipairs(clauses) do
                if c.source == check.source and table_contains(c.effect_types or {}, check.et) then
                    found = true
                    break
                end
            end
            if not found then
                all_ok = false
                details[#details + 1] = string.format("missing et=%s in %s", check.et, check.source)
            end
        elseif check.type == "pdesc_count" then
            local pdesc_count = 0
            for _, c in ipairs(clauses) do
                if c.source == "pdesc" then pdesc_count = pdesc_count + 1 end
            end
            if pdesc_count ~= check.expect then
                all_ok = false
                details[#details + 1] = string.format("pdesc_count=%d(expect %d)", pdesc_count, check.expect)
            end
        elseif check.type == "desc_count" then
            local desc_count = 0
            for _, c in ipairs(clauses) do
                if c.source == "desc" then desc_count = desc_count + 1 end
            end
            if desc_count ~= check.expect then
                all_ok = false
                details[#details + 1] = string.format("desc_count=%d(expect %d)", desc_count, check.expect)
            end
        end
    end

    if all_ok then
        sample_pass = sample_pass + 1
        -- 输出子句摘要
        local parts = {}
        for i, c in ipairs(clauses) do
            if i <= 5 then
                parts[#parts + 1] = string.format("%s%s:%s", c.source, c.marker, c.text:sub(1, 20) .. "...")
            end
        end
        print(string.format("  [PASS] %s (cid=%s): %d clauses → %s",
            name, cid, #clauses, table.concat(parts, " | ")))
    else
        sample_fail = sample_fail + 1
        print(string.format("  [FAIL] %s (cid=%s): %s", name, cid, table.concat(details, ", ")))
    end
end

-- 青眼白龙: 通常怪兽, desc 只有1条无标记子句
check_sample("青眼白龙", "4007", {
    {type = "count", expect = 1},
    {type = "desc_count", expect = 1},
})

-- 异色眼灵摆龙: 灵摆卡, pdesc 有前导文本+①②, desc 有①
check_sample("异色眼灵摆龙", "11213", {
    {type = "count", expect = 4},  -- pdesc(前导+①+②) + desc(①)
    {type = "pdesc_count", expect = 3},
    {type = "desc_count", expect = 1},
})

-- 星读之魔术师: pdesc 有 ①② 两条, desc 有 ① 一条
check_sample("星读之魔术师", "11134", {
    {type = "count", expect = 3},  -- pdesc 2 + desc 1
    {type = "pdesc_count", expect = 2},
    {type = "desc_count", expect = 1},
    {type = "has_marker", source = "pdesc", marker = "①"},
    {type = "has_marker", source = "pdesc", marker = "②"},
    {type = "has_marker", source = "desc", marker = "①"},
    {type = "has_effect_type", source = "pdesc", et = "negate"},
})

-- 6. 写入输出文件
print("\n[写入] " .. OUTPUT_PATH .. " ...")
local t5 = os.clock()
local output = json.encode(result)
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
print("  步骤 2 完成")
print("=" .. string.rep("=", 49))
print(string.format("  输入: %s (%d bytes)", INPUT_PATH, #raw))
print(string.format("  输出: %s (%d bytes)", OUTPUT_PATH, #output))
print(string.format("  卡片数: %d", stats.total))
print(string.format("  子句总数: %d", stats.total_clauses))
print(string.format("  多子句卡: %d (预期 ~6523)", stats.multi_clause))
print(string.format("  灵摆卡: %d (预期 ~374)", stats.pendulum_split))
print(string.format("  抽样验证: %d/%d 通过", sample_pass, sample_pass + sample_fail))
print(string.format("  总耗时: %.2fs", os.clock()))
