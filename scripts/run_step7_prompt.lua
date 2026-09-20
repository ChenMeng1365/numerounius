--[[
    run_step7_prompt.lua - 步骤 7 执行脚本
    验证知识组装：retriever 检索结果 → prompt_builder 组装 Prompt

    运行方式:
        lua scripts/run_step7_prompt.lua

    前置条件:
        data/cards_clauses.json  (步骤 2)
        data/name_index.json     (步骤 3)
        data/card_graph.json     (步骤 3)
        data/bm25_index.json     (步骤 5)
        data/rules.json          (本步骤规则知识库)

    说明:
        - 验证三种查询类型（单卡/效果检索/交互推理）的 Prompt 组装
        - 输出 Prompt 到 .temp/ 目录供人工检查
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local retriever = require("ygocdb.rag.retriever")
local prompt_builder = require("ygocdb.rag.prompt_builder")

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
local RULES_PATH      = "data/rules.json"

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 7：知识组装与 Prompt 工程")
print("=" .. string.rep("=", 49))

-- 0. 规则知识库存在性
print("\n[0/4] 规则知识库")
local rules_f = io.open(RULES_PATH, "r")
check("rules.json 存在", rules_f ~= nil)
if rules_f then
    local json = require("ygocdb.api.json")
    local rules = json.decode(rules_f:read("*a"))
    rules_f:close()
    check("rules.json 可解析", type(rules) == "table")
end

-- 1. 初始化
print("\n[1/4] 初始化 retriever ...")
local ok, err = retriever.init({
    cards_path      = CARDS_PATH,
    name_index_path = NAME_INDEX_PATH,
    bm25_path       = BM25_PATH,
    graph_path      = GRAPH_PATH,
})
check("retriever.init", ok, err and tostring(err) or nil)
if not ok then os.exit(1) end

-- 2. 交互推理 Prompt（规则 + 卡片 + 推理步骤）
print("\n[2/4] 交互推理 Prompt：灰流丽能不能无效融合召唤")
local res_i, qtype_i = retriever.search("灰流丽能不能无效融合召唤", {top_k = 5})
check("交互检索命中", type(res_i) == "table" and #res_i > 0, "命中 " .. (#res_i or 0) .. " 张")
local prompt_i = prompt_builder.build("灰流丽能不能无效融合召唤", res_i, qtype_i)
check("Prompt 生成", prompt_i and #prompt_i > 1000, "长度 " .. (#prompt_i or 0) .. " 字符")
check("包含推理要求", prompt_i and prompt_i:find("逐步推理", 1, true) ~= nil)
check("包含规则知识", prompt_i and prompt_i:find("## 游戏规则参考", 1, true) ~= nil)
local f_i = io.open(".temp/prompt_interaction.txt", "w")
f_i:write(prompt_i)
f_i:close()
print("  已写出 .temp/prompt_interaction.txt 供检查")

-- 3. 效果检索 Prompt（灰流丽检索词命中的效果卡）
print("\n[3/4] 效果检索 Prompt：特殊召唤 手卡 墓地")
local res_e, qtype_e = retriever.search("特殊召唤 手卡 墓地", {top_k = 5})
check("效果检索", type(res_e) == "table" and #res_e > 0, "命中 " .. (#res_e or 0) .. " 张")
local prompt_e = prompt_builder.build("特殊召唤 手卡 墓地", res_e, qtype_e)
check("Prompt 生成", prompt_e and #prompt_e > 200, "长度 " .. (#prompt_e or 0) .. " 字符")
check("包含卡片信息", prompt_e and prompt_e:find("检索到的卡片", 1, true) ~= nil)

-- 4. 单卡查询 Prompt
print("\n[4/4] 单卡查询 Prompt：青眼白龙")
local res_s, qtype_s = retriever.search("青眼白龙", {top_k = 3})
check("检索到", type(res_s) == "table" and #res_s > 0)
local prompt_s = prompt_builder.build("介绍这张卡", res_s, qtype_s)
check("Prompt 生成", prompt_s and #prompt_s > 100)
check("含卡片信息", prompt_s and prompt_s:find("【卡片】青眼白龙", 1, true) ~= nil, "标题匹配")
check("含 cid 字段", prompt_s and prompt_s:find("cid: 4007", 1, true) ~= nil, "自验证回链")

-- ==================== 汇总 ====================

print("\n" .. string.rep("=", 50))
print(("  步骤 7 验证: %d 通过 / %d 失败"):format(pass, fail))
print(string.rep("=", 50))
os.exit(fail > 0 and 1 or 0)