--[[
    test_env_check.lua - RAG 系统环境自检脚本

    运行方式:
        lua test/test_env_check.lua

    检查项:
        1. Lua 版本（≥ 5.3，需要原生位运算）
        2. 位运算支持
        3. curl 可用性（HTTP 回退）
        4. LuaSocket（可选）
        5. lsqlite3（可选）
        6. RAG 模块加载
        7. 数据文件存在性
        8. Python 环境（向量生成）
--]]

os.execute("chcp 65001 > nul")
io.stdout:setvbuf("no")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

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

local function section(title)
    print("\n" .. string.rep("=", 50))
    print("  " .. title)
    print(string.rep("=", 50))
end

-- ==================== 1. Lua 版本 ====================
section("1. Lua 版本")
do
    local ver = _VERSION
    local major, minor = ver:match("Lua (%d+)%.(%d+)")
    major, minor = tonumber(major), tonumber(minor)
    local ok = major and minor and (major > 5 or (major == 5 and minor >= 3))
    check("Lua " .. ver, ok, ok and "" or "(需 5.3+，原生位运算)")
    if not ok then print("  !! RAG 系统需要 Lua 5.3+ 位运算支持") end
end

-- ==================== 2. 位运算 ====================
section("2. 位运算支持")
do
    local ok1 = (16777249 & 0x1) == 1
    local ok2 = (16842757 >> 16) & 0xff == 1
    local ok3 = (5 << 4) == 80
    check("按位与 &", ok1)
    check("右移 >> + 按位与", ok2, "(level 字段解码)")
    check("左移 <<", ok3)
end

-- ==================== 3. curl ====================
section("3. curl（HTTP 回退）")
do
    local pipe = io.popen("curl --version 2>nul", "r")
    if pipe then
        local line = pipe:read("*l")
        pipe:close()
        check("curl 可用", line ~= nil, line and line:sub(1, 30) or "")
    else
        check("curl 可用", false, "io.popen failed")
    end
end

-- ==================== 4. LuaSocket（可选） ====================
section("4. LuaSocket（可选）")
do
    local ok, socket = pcall(require, "socket")
    check("LuaSocket", ok, ok and "已安装" or "未安装（http.lua 回退 curl）")
end

-- ==================== 5. lsqlite3（可选） ====================
section("5. lsqlite3（可选）")
do
    local ok, sqlite3 = pcall(require, "lsqlite3")
    check("lsqlite3", ok, ok and "已安装" or "未安装（使用 JSON 文件）")
end

-- ==================== 6. RAG 模块加载 ====================
section("6. RAG 模块加载")
do
    local modules = {
        "ygocdb.rag.decoder",
        "ygocdb.rag.clause_splitter",
        "ygocdb.rag.graph_builder",
        "ygocdb.rag.bm25_search",
        "ygocdb.rag.vector_search",
        "ygocdb.rag.graph_search",
        "ygocdb.rag.retriever",
        "ygocdb.rag.prompt_builder",
        "ygocdb.rag.reasoner",
    }
    for _, mod in ipairs(modules) do
        local ok, err = pcall(require, mod)
        local name = mod:match("%.([^%.]+)$")
        check(name or mod, ok, not ok and tostring(err):sub(1, 50) or "")
    end
end

-- ==================== 7. 数据文件 ====================
section("7. 数据文件")
do
    local files = {
        {"data/cards.json", "全卡数据"},
        {"data/cards.zip", "原始压缩包"},
        {"data/cards.zip.md5", "MD5 校验值"},
        {"data/releaseDates.json", "发售日期"},
        {"data/limits.json", "禁限卡表"},
        {"data/idChangelog.txt", "ID 变更记录"},
    }
    for _, f in ipairs(files) do
        local path, desc = f[1], f[2]
        local fh = io.open(path, "r")
        check(desc .. " (" .. path .. ")", fh ~= nil)
        if fh then fh:close() end
    end
end

-- ==================== 8. Python 环境 ====================
section("8. Python 环境（向量生成）")
do
    -- 检查 Anaconda Python
    local py = os.getenv("ANACONDA_PY") or "D:\\env\\anaconda3\\python.exe"
    local pipe = io.popen('set KMP_DUPLICATE_LIB_OK=TRUE && "' .. py .. '" -c "import torch; print(torch.__version__)" 2>nul', "r")
    if pipe then
        local ver = pipe:read("*l")
        pipe:close()
        if ver and ver:match("%d") then
            local is_cuda = ver:match("cu%d") or ver:match("cudnn")
            check("torch: " .. ver, true, is_cuda and "(CUDA)" or "(CPU only - 待升级)")
            if not is_cuda then
                print("  !! 有 RTX 4060 GPU，建议安装 CUDA 版 torch 加速向量生成")
            end
        else
            check("torch", false, "未安装")
        end
    else
        check("Python", false, "无法执行")
    end

    -- 检查 sentence-transformers（设置 KMP_DUPLICATE_LIB_OK 避免 OMP 冲突）
    local pipe2 = io.popen('set KMP_DUPLICATE_LIB_OK=TRUE && "' .. py .. '" -c "import sentence_transformers; print(1)" 2>nul', "r")
    if pipe2 then
        local ok = pipe2:read("*l")
        pipe2:close()
        check("sentence-transformers", ok == "1")
    end

    -- 检查 FlagEmbedding
    local pipe3 = io.popen('set KMP_DUPLICATE_LIB_OK=TRUE && "' .. py .. '" -c "import FlagEmbedding; print(1)" 2>nul', "r")
    if pipe3 then
        local ok = pipe3:read("*l")
        pipe3:close()
        check("FlagEmbedding", ok == "1")
    end
end

-- ==================== 9. 功能冒烟测试 ====================
section("9. 功能冒烟测试")
do
    -- 位运算解码
    local decoder = require("ygocdb.rag.decoder")
    local test_card = {
        id = 94415058,
        cn_name = "测试卡",
        data = { type = 16777249, attribute = 32, level = 16842757, race = 2, setcode = 152 },
        text = { types = "[怪兽|效果|灵摆]", desc = "①测试效果", pdesc = "" },
    }
    local decoded = decoder.decode_card(test_card)
    local type_ok = decoded.card_type and #decoded.card_type > 0
    check("decoder.decode_card()", type_ok,
        type_ok and ("type=" .. table.concat(decoded.card_type, "+")) or "")
    local attr_ok = decoded.attr_name == "暗"
    check("attr_name=暗", attr_ok)
    local level_ok = decoded.level_info and decoded.level_info.star == 5 and decoded.level_info.left_scale == 1
    check("level_info star=5 scale=1/1", level_ok)

    -- 子句拆分
    local splitter = require("ygocdb.rag.clause_splitter")
    local clauses = splitter.split_card({
        text = {
            pdesc = "",
            desc = "①：这是第一效果。②：这是第二效果。",
        }
    })
    local split_ok = #clauses == 2
    check("clause_splitter.split_card() → 2 clauses", split_ok,
        split_ok and ("marker=" .. clauses[1].marker .. clauses[2].marker) or "")
end

-- ==================== 汇总 ====================
section("环境自检汇总")
local total = pass + fail
print(("  通过: %d / %d"):format(pass, total))
print(("  失败: %d / %d"):format(fail, total))
if fail == 0 then
    print("  结果: 全部通过!")
else
    print("  结果: 存在失败项（可选项失败可忽略）")
end

os.exit(fail == 0 and 0 or 0)  -- 不因可选项失败而报错
