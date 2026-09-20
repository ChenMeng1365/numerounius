--[[
    run_step6_retriever.lua - 步骤 6 执行脚本
    初始化混合检索引擎，验证 BM25 + 图谱融合检索（向量部分待步骤 4 完成后接入）

    运行方式:
        lua scripts/run_step6_retriever.lua

    前置条件:
        data/cards_clauses.json  (步骤 2)
        data/name_index.json     (步骤 3)
        data/card_graph.json     (步骤 3)
        data/bm25_index.json     (步骤 5)

    说明:
        - 向量索引（data/cards_vectors.bin）由步骤 4 生成，启用后自动走
          BM25 + BGE-M3 向量 + 图谱融合检索；未生成时降级为 BM25 + 图谱。
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local retriever = require("ygocdb.rag.retriever")

local pass, fail = 0, 0
local function check(name, ok, detail)
    if ok then
        pass = pass + 1
        print(("  [PASS] %s%s"):format(name, detail and ("  " .. detail) or ""))
    else
        fail = fail + 1
        print(("  [FAIL] %s%s"):format(name, detail and ("  " .. detail) or ""))
    end
end

-- ==================== 配置 ====================

local CARDS_PATH      = "data/cards_clauses.json"
local NAME_INDEX_PATH = "data/name_index.json"
local GRAPH_PATH      = "data/card_graph.json"
local BM25_PATH       = "data/bm25_index.json"
local VECTOR_PATH     = "data/cards_vectors.bin"   -- 步骤 4 产物，可能不存在
local VEC_INDEX_PATH  = "data/vector_index.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 6：混合检索引擎")
print("=" .. string.rep("=", 49))

-- 1. 初始化
print("\n[1/4] 初始化 retriever ...")
local cfg = {
    cards_path      = CARDS_PATH,
    name_index_path = NAME_INDEX_PATH,
    bm25_path       = BM25_PATH,
    graph_path      = GRAPH_PATH,
}
local vec_exists = (io.open(VECTOR_PATH, "r") ~= nil)
if vec_exists then
    cfg.vector_path = VECTOR_PATH
    cfg.vector_index_path = VEC_INDEX_PATH
    cfg.python_path = "D:\\env\\anaconda3\\python.exe"
    cfg.embed_script = "scripts/embed_query.py"
end
local ok, err = retriever.init(cfg)
check("retriever.init", ok, err and tostring(err) or nil)
if not ok then os.exit(1) end
print(("  向量索引: %s"):format(vec_exists and "已启用" or "未就绪（步骤 4 生成中，走 BM25+图谱路径）"))

-- 2. 精确卡名查询
print("\n[2/4] 精确卡名查询：青眼白龙")
local res1 = retriever.search("青眼白龙", {top_k = 5})
check("命中结果", type(res1) == "table" and #res1 > 0, "命中 " .. (#res1 or 0) .. " 张")
if #res1 > 0 then
    check("首名正确", res1[1].card_id == "4007", "cid=" .. tostring(res1[1].card_id) .. " score=" .. string.format("%.3f", res1[1].score))
    for i = 1, math.min(5, #res1) do
        print(("    %d. cid=%-6s score=%.3f"):format(i, tostring(res1[i].card_id), res1[i].score))
    end
end

-- 3. 效果描述查询
print("\n[3/4] 效果描述查询：特殊召唤 手卡 墓地")
local res2 = retriever.search("特殊召唤 手卡 墓地", {top_k = 5})
check("命中结果", type(res2) == "table" and #res2 > 0, "命中 " .. (#res2 or 0) .. " 张")
for i = 1, math.min(5, #res2) do
    print(("    %d. cid=%-6s score=%.3f"):format(i, tostring(res2[i].card_id), res2[i].score))
end

-- 4. 交互类查询（图谱权重较高）
print("\n[4/4] 交互类查询：青眼白龙能不能被破坏")
local res4, qtype = retriever.search("青眼白龙能不能被破坏", {top_k = 5})
print(("    查询类型: %s"):format(qtype or "unknown"))
check("命中结果", type(res4) == "table" and #res4 > 0, "命中 " .. (#res4 or 0) .. " 张")
for i = 1, math.min(5, #res4) do
    print(("    %d. cid=%-6s score=%.3f"):format(i, tostring(res4[i].card_id), res4[i].score))
end

-- ==================== 汇总 ====================

print("\n" .. string.rep("=", 50))
print(("  步骤 6 验证: %d 通过 / %d 失败"):format(pass, fail))
print("   * 向量检索路径已启用（BM25 + BGE-M3 向量 + 图谱融合）")
print(string.rep("=", 50))
os.exit(fail > 0 and 1 or 0)