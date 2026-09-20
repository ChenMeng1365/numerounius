--[[
    run_step3_graph.lua - 步骤 3 执行脚本
    读取 cards_clauses.json → 提取卡名引用 → 构建图谱 → 输出 card_graph.json + name_index.json

    运行方式:
        lua scripts/run_step3_graph.lua

    产出:
        data/card_graph.json    (邻接表)
        data/name_index.json    (卡名倒排表)

    验证:
        - 引用边总数 ≈ 16,688
        - 唯一被引用名 ≈ 4,034
        - 名字变体全覆盖（7 个字段）
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local json = require("ygocdb.api.json")
local graph_builder = require("ygocdb.rag.graph_builder")

-- ==================== 配置 ====================

local INPUT_PATH = "data/cards_clauses.json"
local OUTPUT_GRAPH = "data/card_graph.json"
local OUTPUT_NAME_INDEX = "data/name_index.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 3：卡名引用图谱")
print("=" .. string.rep("=", 49))

-- 1. 读取数据
print("[1/5] 读取 " .. INPUT_PATH .. " ...")
local f = io.open(INPUT_PATH, "r")
if not f then
    print("  ERROR: 无法打开 " .. INPUT_PATH .. "，请先运行步骤 1 和 2")
    os.exit(1)
end
local raw = f:read("*a")
f:close()
print("  文件大小: " .. #raw .. " bytes (" .. string.format("%.1f", #raw / 1024 / 1024) .. " MB)")

-- 2. 解析 JSON
print("[2/5] 解析 JSON ...")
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

-- 3. 构建图谱
print("[3/5] 构建卡名倒排表 + 引用图谱 ...")
local t3 = os.clock()
local result = graph_builder.build(cards)
local t4 = os.clock()
print("  构建完成, 耗时 " .. string.format("%.2f", t4 - t3) .. "s")

-- 4. 统计
print("[4/5] 统计验证 ...")

local graph = result.graph
local name_index = result.name_index
local unresolved = result.unresolved

-- 倒排表统计
local name_count = 0
local name_to_one = 0   -- 1对1（唯一映射）
local name_to_many = 0  -- 1对多（异卡同名）
local max_ambiguity = 0
local ambiguous_examples = {}

for name, cids in pairs(name_index) do
    name_count = name_count + 1
    if #cids == 1 then
        name_to_one = name_to_one + 1
    else
        name_to_many = name_to_many + 1
        if #cids > max_ambiguity then
            max_ambiguity = #cids
        end
        if #ambiguous_examples < 5 then
            ambiguous_examples[#ambiguous_examples + 1] = { name = name, count = #cids }
        end
    end
end

-- 按名字字段来源统计
local field_stats = {}
local name_fields = {"cn_name", "sc_name", "md_name", "nwbbs_n", "cnocg_n", "jp_name", "en_name"}
for _, field in ipairs(name_fields) do
    field_stats[field] = 0
end
for cid, card in pairs(cards) do
    for _, field in ipairs(name_fields) do
        if card[field] and card[field] ~= "" then
            field_stats[field] = field_stats[field] + 1
        end
    end
end

-- 图谱统计
local node_count = 0
local edge_count = 0
local nodes_with_mentions = 0
local nodes_with_mentioned_by = 0
local max_mentions = 0
local max_mentioned_by = 0
local top_mentioned = {}

for cid, node in pairs(graph) do
    node_count = node_count + 1
    if #node.mentions > 0 then
        nodes_with_mentions = nodes_with_mentions + 1
        edge_count = edge_count + #node.mentions
        if #node.mentions > max_mentions then
            max_mentions = #node.mentions
        end
    end
    if #node.mentioned_by > 0 then
        nodes_with_mentioned_by = nodes_with_mentioned_by + 1
        if #node.mentioned_by > max_mentioned_by then
            max_mentioned_by = #node.mentioned_by
        end
        top_mentioned[#top_mentioned + 1] = { cid = cid, count = #node.mentioned_by }
    end
end

-- 被引用最多的卡 Top 10
table.sort(top_mentioned, function(a, b) return a.count > b.count end)

-- unresolved 统计
local unresolved_card_count = 0
local unresolved_ref_count = 0
local unresolved_examples = {}
for cid, refs in pairs(unresolved) do
    unresolved_card_count = unresolved_card_count + 1
    unresolved_ref_count = unresolved_ref_count + #refs
    if #unresolved_examples < 5 then
        local card = cards[cid]
        unresolved_examples[#unresolved_examples + 1] = {
            cid = cid,
            name = card and (card.cn_name or "?") or "?",
            refs = #refs,
        }
    end
end

print("\n  --- 卡名倒排表 ---")
print(string.format("  唯一卡名数:       %d", name_count))
print(string.format("  1对1映射:         %d", name_to_one))
print(string.format("  1对多(异卡同名):  %d (最大歧义: %d)", name_to_many, max_ambiguity))
print("\n  名字字段覆盖率:")
for _, field in ipairs(name_fields) do
    print(string.format("    %-12s: %d", field, field_stats[field]))
end
if #ambiguous_examples > 0 then
    print("\n  异卡同名示例:")
    for _, ex in ipairs(ambiguous_examples) do
        print(string.format("    「%s」 → %d 张卡", ex.name, ex.count))
    end
end

print("\n  --- 引用图谱 ---")
print(string.format("  节点数:           %d", node_count))
print(string.format("  引用边总数:       %d (card→card 去重边)", edge_count))
print(string.format("  有出边的卡:       %d", nodes_with_mentions))
print(string.format("  有入边的卡:       %d", nodes_with_mentioned_by))
print(string.format("  最多出边:         %d", max_mentions))
print(string.format("  最多入边:         %d", max_mentioned_by))

print("\n  被引用最多的卡 Top 10:")
for i = 1, math.min(10, #top_mentioned) do
    local card = cards[top_mentioned[i].cid]
    local name = card and (card.cn_name or card.md_name or "?") or "?"
    print(string.format("    %2d. %s (cid=%s) ← %d 张卡引用", i, name, top_mentioned[i].cid, top_mentioned[i].count))
end

print(string.format("\n  --- 未解析引用 ---"))
print(string.format("  有未解析引用的卡: %d", unresolved_card_count))
print(string.format("  未解析引用总数:   %d", unresolved_ref_count))
if #unresolved_examples > 0 then
    print("  示例:")
    for _, ex in ipairs(unresolved_examples) do
        print(string.format("    %s (cid=%s): %d 个未解析引用", ex.name, ex.cid, ex.refs))
    end
end

-- 5. 抽样验证
print("\n  --- 抽样验证 ---")

local sample_pass, sample_fail = 0, 0

-- 星读之魔术师 (cid=11134): 效果中引用了「魔术师」「异色眼」(系列名，非具体卡名)
-- 应该在 unresolved 中有记录，但 mentions 为空
local card_star = cards["11134"]
if card_star then
    local node_star = graph["11134"]
    local has_unresolved = unresolved["11134"] and #unresolved["11134"] > 0
    if node_star and #node_star.mentions == 0 and has_unresolved then
        sample_pass = sample_pass + 1
        print(string.format("  [PASS] 星读之魔术师 → mentions=0, unresolved=%d (系列名引用，符合预期)",
            #unresolved["11134"]))
    else
        sample_fail = sample_fail + 1
        print(string.format("  [FAIL] 星读之魔术师: mentions=%d, unresolved=%d (预期 mentions=0)",
            node_star and #node_star.mentions or -1,
            unresolved["11134"] and #unresolved["11134"] or 0))
    end
else
    sample_fail = sample_fail + 1
    print("  [FAIL] 星读之魔术师: 卡片不存在")
end

-- 融合 (cid=4837): 被最多卡引用 (84 张卡引用「融合」)
local node_fusion = graph["4837"]
if node_fusion and #node_fusion.mentioned_by > 50 then
    sample_pass = sample_pass + 1
    local card_fusion = cards["4837"]
    print(string.format("  [PASS] %s (cid=4837) ← %d 张卡引用 (被引用最多的卡)",
        card_fusion and card_fusion.cn_name or "融合", #node_fusion.mentioned_by))
else
    sample_fail = sample_fail + 1
    print(string.format("  [FAIL] 融合: mentioned_by=%d (预期 >50)",
        node_fusion and #node_fusion.mentioned_by or -1))
end

-- 青眼白龙 (cid=4007): 通常怪兽，效果文本无引用
local node_bye = graph["4007"]
if node_bye and #node_bye.mentions == 0 then
    sample_pass = sample_pass + 1
    print("  [PASS] 青眼白龙 → 无出边 (通常怪兽无引用)")
else
    sample_fail = sample_fail + 1
    print(string.format("  [FAIL] 青眼白龙: expects 0 mentions, got %d",
        node_bye and #node_bye.mentions or -1))
end

-- 名字倒排验证：「青眼白龙」应该命中 cid=4007
if name_index["青眼白龙"] then
    local found = false
    for _, cid in ipairs(name_index["青眼白龙"]) do
        if cid == "4007" then found = true break end
    end
    if found then
        sample_pass = sample_pass + 1
        print(string.format("  [PASS] name_index[\"青眼白龙\"] → cid=4007 (共 %d 个映射)", #name_index["青眼白龙"]))
    else
        sample_fail = sample_fail + 1
        print("  [FAIL] name_index[\"青眼白龙\"] 未命中 cid=4007")
    end
else
    sample_fail = sample_fail + 1
    print("  [FAIL] name_index[\"青眼白龙\"] 不存在")
end

-- 英文名验证
if name_index["Blue-Eyes White Dragon"] then
    sample_pass = sample_pass + 1
    print(string.format("  [PASS] name_index[\"Blue-Eyes White Dragon\"] → cid=%s",
        name_index["Blue-Eyes White Dragon"][1]))
else
    sample_fail = sample_fail + 1
    print("  [FAIL] name_index[\"Blue-Eyes White Dragon\"] 不存在")
end

-- 6. 写入输出文件
print("\n[写入] " .. OUTPUT_GRAPH .. " ...")
local t5 = os.clock()
local graph_output = json.encode(graph)
local t6 = os.clock()
print("  graph JSON: " .. #graph_output .. " bytes (" .. string.format("%.1f", #graph_output / 1024 / 1024) .. " MB), 耗时 " .. string.format("%.2f", t6 - t5) .. "s")

f = io.open(OUTPUT_GRAPH, "w")
if not f then
    print("  ERROR: 无法写入 " .. OUTPUT_GRAPH)
    os.exit(1)
end
f:write(graph_output)
f:close()
print("  写入完成")

print("[写入] " .. OUTPUT_NAME_INDEX .. " ...")
local name_output = json.encode(name_index)
print("  name_index JSON: " .. #name_output .. " bytes (" .. string.format("%.1f", #name_output / 1024 / 1024) .. " MB)")

f = io.open(OUTPUT_NAME_INDEX, "w")
if not f then
    print("  ERROR: 无法写入 " .. OUTPUT_NAME_INDEX)
    os.exit(1)
end
f:write(name_output)
f:close()
print("  写入完成")

-- 7. 汇总
print("\n" .. "=" .. string.rep("=", 49))
print("  步骤 3 完成")
print("=" .. string.rep("=", 49))
print(string.format("  输入: %s (%d bytes)", INPUT_PATH, #raw))
print(string.format("  输出: %s (%d bytes)", OUTPUT_GRAPH, #graph_output))
print(string.format("         %s (%d bytes)", OUTPUT_NAME_INDEX, #name_output))
print(string.format("  倒排表卡名数: %d", name_count))
print(string.format("  图谱节点数:   %d", node_count))
print(string.format("  引用边总数:   %d (预期 ~16688)", edge_count))
print(string.format("  抽样验证: %d/%d 通过", sample_pass, sample_pass + sample_fail))
print(string.format("  总耗时: %.2fs", os.clock()))
