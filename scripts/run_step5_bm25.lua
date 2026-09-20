--[[
    run_step5_bm25.lua - 步骤 5 执行脚本
    读取 cards_clauses.json → 分词 + 构建 BM25 倒排索引 → 输出 bm25_index.json

    运行方式:
        lua scripts/run_step5_bm25.lua

    产出:
        data/bm25_index.json

    验证:
        - 卡名精确检索命中
        - 效果描述检索命中
        - 术语/灵摆检索命中
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local json = require("ygocdb.api.json")
local bm25 = require("ygocdb.rag.bm25_search")

-- ==================== 配置 ====================

local INPUT_PATH = "data/cards_clauses.json"
local OUTPUT_PATH = "data/bm25_index.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 5：BM25 关键词索引")
print("=" .. string.rep("=", 49))

-- 1. 读取数据
print("[1/5] 读取 " .. INPUT_PATH .. " ...")
local f = io.open(INPUT_PATH, "r")
if not f then
    print("  ERROR: 无法打开 " .. INPUT_PATH .. "，请先运行步骤 2")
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

-- 3. 构建 BM25 索引
print("[3/5] 分词 + 构建倒排索引 ...")
local t3 = os.clock()
local index = bm25.build(cards)
local t4 = os.clock()
print("  构建完成, 耗时 " .. string.format("%.2f", t4 - t3) .. "s")

-- 4. 统计
print("[4/5] 统计验证 ...")

local term_count = 0
local posting_total = 0
local max_posting = 0
local max_posting_term = ""

for term, p in pairs(index.postings) do
    term_count = term_count + 1
    posting_total = posting_total + #p.doc_ids
    if #p.doc_ids > max_posting then
        max_posting = #p.doc_ids
        max_posting_term = term
    end
end

print(string.format("  总卡片数:      %d", index.total_docs))
print(string.format("  平均文档长度:  %.1f tokens", index.avgdl))
print(string.format("  唯一 term 数:  %d", term_count))
print(string.format("  posting 总数:  %d", posting_total))
print(string.format("  最大 posting:  %s (%d 卡)", max_posting_term or "-", max_posting))

-- 5. 检索测试
print("\n[5/5] 检索测试 ...")

local function do_search(query, label)
    local terms = bm25.tokenize(query)
    local results = bm25.search(index, terms, { top_k = 5 })
    print(string.format("\n  查询: [%s]  %s", query, label))
    print(string.format("  分词: [%s]", table.concat(terms, ", ")))
    print(string.format("  命中: %d 张卡", #results))
    for i, r in ipairs(results) do
        local card = cards[r.card_id]
        local name = card and (card.cn_name or card.md_name or "?") or "?"
        print(string.format("    %d. [%.3f] %s (cid=%s)", i, r.score, name, r.card_id))
    end
    return results
end

local test_pass, test_fail = 0, 0

-- 测试1: 精确卡名检索
do
    local results = do_search("青眼白龙", "精确卡名")
    if #results > 0 then
        local top_card = cards[results[1].card_id]
        local top_name = top_card and (top_card.cn_name or top_card.md_name) or ""
        if top_name == "青眼白龙" then
            test_pass = test_pass + 1
            print("  [PASS] 青眼白龙 精确命中第 1 名")
        else
            test_fail = test_fail + 1
            print("  [FAIL] 青眼白龙 第 1 名是 " .. tostring(top_name))
        end
    else
        test_fail = test_fail + 1
        print("  [FAIL] 青眼白龙 无命中")
    end
end

-- 测试2: 效果描述检索
do
    local results = do_search("特殊召唤 手卡 墓地", "效果描述（多词）")
    if #results > 0 then
        test_pass = test_pass + 1
        print("  [PASS] 效果描述检索命中 " .. #results .. " 张")
    else
        test_fail = test_fail + 1
        print("  [FAIL] 效果描述检索无命中")
    end
end

-- 测试3: 融合
do
    local results = do_search("融合", "卡片名")
    if #results > 0 then
        test_pass = test_pass + 1
        print("  [PASS] 「融合」检索命中 " .. #results .. " 张")
    else
        test_fail = test_fail + 1
        print("  [FAIL] 「融合」检索无命中")
    end
end

-- 测试4: 灵摆刻度
do
    local results = do_search("灵摆刻度", "术语")
    if #results > 0 then
        test_pass = test_pass + 1
        print("  [PASS] 「灵摆刻度」检索命中 " .. #results .. " 张")
    else
        test_fail = test_fail + 1
        print("  [FAIL] 「灵摆刻度」检索无命中")
    end
end

-- 6. 写入输出文件
print("\n[写入] " .. OUTPUT_PATH .. " ...")
local t5 = os.clock()
local output = json.encode(index)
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
print("  步骤 5 完成")
print("=" .. string.rep("=", 49))
print(string.format("  输入: %s (%d bytes)", INPUT_PATH, #raw))
print(string.format("  输出: %s (%d bytes)", OUTPUT_PATH, #output))
print(string.format("  term 数: %d", term_count))
print(string.format("  检索测试: %d/%d 通过", test_pass, test_pass + test_fail))
print(string.format("  总耗时: %.2fs", os.clock()))