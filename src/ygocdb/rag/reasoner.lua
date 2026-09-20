--[[
    reasoner.lua - 步骤 8：LLM 推理与自验证
    调用 LLM API 进行推理，并对结果做引用验证

    API:
        reasoner.init(config)
        reasoner.ask(query) -> answer
        reasoner.verify(answer, cards_data) -> verified
--]]

local reasoner = {}

local pkg = (...):match("^(.-%.rag)")
local prompt_builder = require(pkg .. ".prompt_builder")
local http = require("ygocdb.api.http")
local json = require("ygocdb.api.json")

local config = {}

-- ==================== Provider 管理 ====================

local providers = nil  -- 从 config/llm_providers.json 加载

-- 从 JSON 文件中按 dotted path 读取值
-- 例如 "keys.1.apiKey" -> data["keys"][1]["apiKey"]（Lua 1-indexed）
local function read_key_from_file(file_path, json_path)
    local f = io.open(file_path, "r")
    if not f then return nil, "cannot open key file" end
    local text = f:read("*a")
    f:close()
    local ok, data = pcall(json.decode, text)
    if not ok or not data then
        return nil, "cannot parse key file JSON"
    end
    -- 按点号分割路径
    local current = data
    for part in json_path:gmatch("[^.]+") do
        -- 尝试数字索引（数组）或字符串 key（对象）
        local n = tonumber(part)
        if n then
            current = current[n]
        else
            current = current[part]
        end
        if current == nil then
            return nil, "key path '" .. json_path .. "' not found at '" .. part .. "'"
        end
    end
    if type(current) ~= "string" or current == "" then
        return nil, "key value is empty or not a string"
    end
    return current
end

local function load_providers()
    if providers then return providers end
    -- 优先读用户私有配置，不存在时回退模板
    local path = "config/llm_providers.json"
    local f = io.open(path, "r")
    if not f then
        path = "config/llm_providers.example.json"
        f = io.open(path, "r")
    end
    if not f then return nil, "cannot open config/llm_providers.json or .example.json" end
    local text = f:read("*a")
    f:close()
    local ok, data = pcall(json.decode, text)
    if not ok or not data or not data.providers then
        return nil, "invalid providers config"
    end
    providers = data
    return providers
end

-- 从 provider 配置中解析 API key（优先 env，其次 key_file）
local function resolve_api_key(p)
    -- 1. 环境变量
    if p.api_key_env then
        local k = os.getenv(p.api_key_env)
        if k and k ~= "" then return k end
    end
    -- 2. 从文件读取
    if p.key_file and p.key_json_path then
        local k, err = read_key_from_file(p.key_file, p.key_json_path)
        if k then return k end
        -- key_file 读取失败不报错，后续 call_llm 会给出提示
    end
    return nil
end

-- 根据 provider id 或 api_url 自动匹配配置
local function resolve_provider(cfg)
    -- 1. 显式指定 provider id
    if cfg.provider then
        local p = providers and providers.providers and providers.providers[cfg.provider]
        if p then
            cfg.api_url = cfg.api_url or p.base_url
            cfg.model = cfg.model or p.model
            cfg.api_key_env = p.api_key_env
            cfg.key_file = p.key_file
            cfg.api_key = cfg.api_key or resolve_api_key(p)
            return true
        end
        return nil, "unknown provider: " .. tostring(cfg.provider)
    end

    -- 2. 通过 api_url 自动识别
    if cfg.api_url then
        for _, p in pairs(providers and providers.providers or {}) do
            if p.base_url == cfg.api_url then
                cfg.model = cfg.model or p.model
                cfg.api_key_env = p.api_key_env
                cfg.key_file = p.key_file
                cfg.api_key = cfg.api_key or resolve_api_key(p)
                return true
            end
        end
        -- 自定义 URL：保持用户传入值
        return true
    end

    -- 3. 使用默认 provider
    local default_id = providers and providers.default_provider
    if default_id then
        local p = providers and providers.providers and providers.providers[default_id]
        if p then
            cfg.provider = default_id
            cfg.api_url = p.base_url
            cfg.model = cfg.model or p.model
            cfg.api_key_env = p.api_key_env
            cfg.key_file = p.key_file
            cfg.api_key = cfg.api_key or resolve_api_key(p)
            return true
        end
    end

    return nil, "无法解析 LLM provider 配置"
end

-- ==================== 初始化 ====================

function reasoner.init(cfg)
    config = cfg or {}
    -- 加载厂商配置
    local ok, err = load_providers()
    if not ok then return nil, err end
    -- 解析 provider
    ok, err = resolve_provider(config)
    if not ok then return nil, err end
    -- cfg.provider: 提供商 id（kimi-code/deepseek/zhipu/...）
    -- cfg.api_url: LLM API 地址 (OpenAI 兼容)
    -- cfg.api_key: API 密钥
    -- cfg.model: 模型名称
    -- cfg.temperature: 温度 (默认 0.3)
    -- cfg.extra_headers: 额外请求头（来自 provider 配置）
    config.temperature = config.temperature or 0.3

    -- 从 provider 配置中加载额外请求头和 temperature
    if config.provider and providers and providers.providers then
        local p = providers.providers[config.provider]
        if p then
            if p.extra_headers then
                config.extra_headers = p.extra_headers
            end
            if p.temperature then
                config.temperature = p.temperature
            end
        end
    end

    return true
end

-- ==================== 调用 LLM ====================

local function call_llm(system_prompt, user_prompt)
    if not config.api_url or config.api_url == "" then
        return nil, "LLM API URL not configured (reasoner.init)"
    end
    if not config.api_key or config.api_key == "" then
        local hint = config.api_key_env or "API_KEY"
        if config.key_file then hint = "key_file: " .. config.key_file end
        return nil, "LLM API key not configured (env " .. hint .. " or pass api_key)"
    end

    local body = json.encode({
        model = config.model,
        messages = {
            { role = "system", content = system_prompt },
            { role = "user", content = user_prompt },
        },
        temperature = config.temperature,
    })

    local headers = {
        ["Content-Type"] = "application/json",
        ["Authorization"] = "Bearer " .. (config.api_key or ""),
    }
    -- 注入额外请求头（如 Kimi 的 User-Agent / X-Msh-Version 等）
    if config.extra_headers then
        for k, v in pairs(config.extra_headers) do
            headers[k] = v
        end
    end

    local response, err, status = http.request("POST", config.api_url, body, headers)
    if not response or response == "" then
        return nil, err or ("LLM API call failed (status=" .. tostring(status) .. ")")
    end

    local ok, result = pcall(json.decode, response)
    if not ok or not result then
        return nil, "failed to parse LLM response (non-JSON)"
    end

    -- 提取回答文本
    if result.choices and result.choices[1] and result.choices[1].message then
        return result.choices[1].message.content, nil
    end

    return nil, "unexpected LLM response structure"
end

-- ==================== 自验证 ====================

-- 提取回答中的引用：卡名（「」引用优先），并校验是否来自检索结果
function reasoner.verify(answer, cards_data, retrieved_cards)
    -- 1. 从回答中提取引用的卡名（用 find 定位「」避免字节截断）
    local cited_names = {}
    local pos = 1
    while true do
        local s = answer:find("「", pos, true)
        if not s then break end
        local e = answer:find("」", s + 1, true)
        if not e then break end
        local name = answer:sub(s + 3, e - 1)  -- 「为3字节UTF-8，跳过完整字符
        if name ~= "" then cited_names[#cited_names + 1] = name end
        pos = e + 1
    end

    -- 2. 校验引用是否在检索结果（提供的卡片数据）内
    local ok_count, missing = 0, {}
    if cards_data and next(cards_data) ~= nil then
        for _, name in ipairs(cited_names) do
            local found = false
            for _, card in pairs(cards_data) do
                if card and (card.cn_name == name or card.sc_name == name or card.md_name == name) then
                    found = true
                    break
                end
            end
            if found then ok_count = ok_count + 1 else missing[#missing + 1] = name end
        end
    end

    -- 3. 汇总验证结果
    local total = #cited_names
    local verified = total == 0 or #missing == 0
    return {
        verified = verified,
        citations = cited_names,
        total_citations = total,
        missing = missing,
        confidence = total == 0 and "low" or (#missing == 0 and "high" or "medium"),
    }
end

-- ==================== 端到端问答 ====================

function reasoner.ask(query, retrieved_results, query_type)
    -- 1. 构建 Prompt
    local prompt = prompt_builder.build(query, retrieved_results, query_type)
    local system_prompt = "你是游戏王卡片效果专家，请基于提供的卡片信息和规则知识回答问题。"

    -- 2. 调用 LLM
    local answer, err = call_llm(system_prompt, prompt)
    if not answer then
        return { answer = nil, error = err }
    end

    -- 3. 自验证（用检索结果的卡片数据校验引用）
    local cards_map = {}
    if retrieved_results then
        for _, item in ipairs(retrieved_results) do
            if item.card then
                local name = item.card.cn_name or item.card.md_name or item.card.nwbbs_n
                if name then cards_map[name] = item.card end
            end
        end
    end
    local verification = reasoner.verify(answer, cards_map)

    -- 4. 返回结构化结果
    return {
        query = query,
        answer = answer,
        reasoning = "",  -- TODO: 从 answer 中提取推理步骤
        retrieved_cards = retrieved_results,
        citations = verification.citations,
        confidence = verification.confidence,
        verified = verification.verified,
    }
end

return reasoner
