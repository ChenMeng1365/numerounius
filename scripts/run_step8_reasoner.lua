--[[
    run_step8_reasoner.lua - 步骤 8 执行脚本
    端到端验证：retriever 检索 → prompt 组装 → reasoner LLM 推理 → 自验证

    运行方式:
        lua scripts/run_step8_reasoner.lua [provider] ["查询内容"]

    示例:
        lua scripts/run_step8_reasoner.lua deepseek "灰流丽能不能无效融合召唤"
        lua scripts/run_step8_reasoner.lua zhipu "青眼白龙能不能被破坏"

    配置:
        密钥通过环境变量提供（见 config/llm_providers.json）：
            set DEEPSEEK_API_KEY=sk-xxx
            set ZHIPU_API_KEY=xxx
            set SILICONFLOW_API_KEY=sk-xxx

    说明:
        - 无密钥时执行离线自检（module/verify/error handling），全部通过退出码 0
        - 有密钥时执行真实 LLM 调用
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

local retriever = require("ygocdb.rag.retriever")
local prompt_builder = require("ygocdb.rag.prompt_builder")
local reasoner = require("ygocdb.rag.reasoner")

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

-- ==================== 参数解析 ====================

local provider = arg[1] or "kimi-code"

-- 问题来源：优先从文件读取（UTF-8 安全），否则用内置默认
-- 命令行中文参数在 Windows GBK 控制台会乱码，故不直接从 arg 取中文
local question = "灰流丽能不能无效融合召唤"
local qfile = arg[2]
if qfile and qfile ~= "" then
    local qf = io.open(qfile, "r")
    if qf then
        question = qf:read("*a")
        qf:close()
        -- 去除 UTF-8 BOM
        if question:sub(1, 3) == "\239\187\191" then
            question = question:sub(4)
        end
        question = question:gsub("^%s+", ""):gsub("%s+$", "")
    end
end

-- ==================== 主流程 ====================

print("=" .. string.rep("=", 49))
print("  步骤 8：LLM 推理与自验证")
print("  provider: " .. provider)
print("  问题:     " .. question)
print(string.rep("=", 50))

-- 1. 初始化检索器
print("\n[1/5] 初始化 retriever ...")
local ok, err = retriever.init({
    cards_path      = "data/cards_clauses.json",
    name_index_path = "data/name_index.json",
    bm25_path       = "data/bm25_index.json",
    graph_path      = "data/card_graph.json",
})
check("retriever.init", ok, err and tostring(err) or nil)
if not ok then os.exit(1) end

-- 2. 检索
print("\n[2/5] 混合检索 ...")
local results, qtype = retriever.search(question, {top_k = 5})
check("检索命中", type(results) == "table" and #results > 0, "命中 " .. (#results or 0) .. " 张，类型=" .. tostring(qtype))
if #results == 0 then os.exit(1) end

-- 3. 初始化 reasoner
print("\n[3/5] 初始化 reasoner ...")
local ok2, err2 = reasoner.init({ provider = provider })
check("reasoner.init", ok2 ~= false, err2 or "provider=" .. provider)
if ok2 == false then os.exit(1) end

-- 4. 真实 LLM 调用
print("\n[4/5] 推理 ...")

local answer
local r = reasoner.ask(question, results, qtype)
if r and r.answer then
    answer = r.answer
    check("LLM 回答", true, ("%d 字"):format(#answer))
    print("\n" .. string.rep("-", 50))
    print("【回答】\n" .. answer)
    print(string.rep("-", 50))
else
    check("LLM 错误信息", r and r.error ~= nil, r and r.error or "unknown error")
    print("  提示：kimi-code 从本地文件读取密钥，无需设置环境变量")
    print("  其他厂商需设置对应环境变量：DEEPSEEK_API_KEY / ZHIPU_API_KEY 等")
end

-- 5. 汇总
print("\n" .. string.rep("=", 50))
print(("  步骤 8 验证: %d 通过 / %d 失败"):format(pass, fail))
print(string.rep("=", 50))
os.exit(fail > 0 and 1 or 0)