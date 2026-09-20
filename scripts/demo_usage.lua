--[[
    demo_usage.lua - 项目使用演示
    展示 RAG 系统的三种查询用法（单卡 / 效果检索 / 交互推理）

    运行方式:
        lua scripts/demo_usage.lua [query_file.txt]

    说明:
        - 不依赖 LLM API Key，展示「检索 → 结果 → Prompt 组装」全流程
        - 若设置 API_KEY 环境变量，可配合 run_step8_reasoner.lua 做完整问答
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local retriever = require("ygocdb.rag.retriever")
local prompt_builder = require("ygocdb.rag.prompt_builder")

-- ==================== 初始化 ====================

print("=" .. string.rep("=", 59))
print("  百鸽游戏王卡牌 RAG 检索系统 — 使用演示")
print(string.rep("=", 60))

local ok, err = retriever.init({
    cards_path        = "data/cards_clauses.json",
    name_index_path   = "data/name_index.json",
    bm25_path         = "data/bm25_index.json",
    graph_path        = "data/card_graph.json",
    vector_path       = "data/cards_vectors.bin",
    vector_index_path = "data/vector_index.json",
    python_path       = "D:\\env\\anaconda3\\python.exe",
    embed_script      = "scripts/embed_query.py",
})
if not ok then
    print("初始化失败: " .. tostring(err))
    os.exit(1)
end
print("[初始化] 完成（BM25 + 向量 + 图谱索引已加载）\n")

-- ==================== 演示 1：单卡查询 ====================

print("━" .. string.rep("━", 58))
print(" 演示 1：单卡信息查询  「青眼白龙」")
print(string.rep("━", 60))
local res1, type1 = retriever.search("青眼白龙", { top_k = 3 })
print(("  [查询类型] %s  命中 %d 张\n"):format(type1, #res1))
for i, r in ipairs(res1) do
    local c = r.card or {}
    print(("    %d. %s (cid=%s)  score=%.3f"):format(i, c.cn_name or "?", tostring(r.card_id), r.score))
end
print("\n  [Prompt 组装预览]\n")
print(prompt_builder.build("介绍这张卡", res1, type1))
print("\n" .. string.rep("=", 60))

-- ==================== 演示 2：效果检索 ====================

print("\n【演示 2：效果检索（找卡）「特殊召唤 手卡 墓地」")
print(string.rep("━", 60))
local res2, type2 = retriever.search("特殊召唤 手卡 墓地", { top_k = 5 })
print(("\n  [查询类型] %s\n  命中 %d 张，按相关性排序：\n"):format(type2, #res2))
for i, r in ipairs(res2) do
    local c = r.card or {}
    print(("    %d. %s (cid=%s)  score=%.3f"):format(i, c.cn_name or "?", tostring(r.card_id), r.score))
end
print("\n  [子句级精排] 首卡最相关的效果子句：")
local top_card = res2[1]
if top_card and top_card.relevant_clauses and #top_card.relevant_clauses > 0 then
    for _, cl in ipairs(top_card.relevant_clauses) do
        print(("    %s%s：%s"):format(cl.source == "pdesc" and "灵摆效果" or "效果", cl.marker, (cl.text or ""):sub(1, 60)))
    end
else
    print("    （无匹配子句）")
end
print("\n" .. string.rep("=", 60))

-- ==================== 演示 3：交互推理 ====================

print("\n【演示 3】规则交互问答（灰流丽能不能无效融合召唤）")
print(string.rep("━", 60))
print("\n  [step 1] 混合检索（向量+BM25+图谱）...")
local res3, type3 = retriever.search("灰流丽能不能无效融合召唤", { top_k = 5 })
print(("  [查询类型] %s\n"):format(type3))
for i, r in ipairs(res3) do
    local c = r.card or {}
    print(("    %d. %s (cid=%s)  score=%.3f"):format(i, c.cn_name or "?", tostring(r.card_id), r.score))
end

print("\n  [step 2] 组装推理 Prompt（含规则知识库 + 推理要求）...")
local prompt3 = prompt_builder.build("灰流丽能不能无效融合召唤", res3, type3)
print(("  Prompt 长度：%d 字符\n"):format(#prompt3))
print("  ── Prompt 预览（前 1200 字符）──")
print(prompt3:sub(1, 1200))
print("\n  ── 预览结束 ──")

print("\n" .. string.rep("=", 60))
print("  完整问答（已接入 Kimi-Code）:")
print("    lua scripts/run_step8_reasoner.lua kimi-code .temp/q1.txt")
print(string.rep("=", 60))
os.exit(0)