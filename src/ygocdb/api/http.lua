--[[
    http.lua - 纯 Lua HTTP 客户端模块
    使用 LuaSocket（若可用），否则回退到通过 io.popen 调用 curl。
    零第三方 Lua 依赖。
--]]

local http = {}

local BASE_URL = "https://ygocdb.com"

-- 尝试加载 LuaSocket
local socket_ok, socket = pcall(require, "socket")
local https_ok, https = pcall(require, "ssl.https")
local ltn12_ok, ltn12 = pcall(require, "ltn12")

-- ==================== URL 编码 ====================

local function url_encode(s)
    s = tostring(s)
    s = s:gsub("([^%w%-%._~])", function(c)
        return string.format("%%%02X", c:byte())
    end)
    return s
end

http.url_encode = url_encode

-- ==================== 查询字符串构建 ====================

local function build_query(params)
    if not params or next(params) == nil then
        return ""
    end
    local parts = {}
    for k, v in pairs(params) do
        parts[#parts + 1] = url_encode(k) .. "=" .. url_encode(v)
    end
    return "?" .. table.concat(parts, "&")
end

http.build_query = build_query

-- ==================== LuaSocket 后端 ====================

local function request_socket(method, url, body, headers)
    if not (socket_ok and https_ok and ltn12_ok) then
        return nil, "LuaSocket/SSL not available"
    end

    local response_parts = {}
    local request_headers = headers or {}
    if body and not request_headers["Content-Type"] then
        request_headers["Content-Type"] = "application/json"
    end
    if body then
        request_headers["Content-Length"] = tostring(#body)
    end

    local res, code = https.request({
        url = url,
        method = method,
        headers = request_headers,
        source = body and ltn12.source.string(body) or nil,
        sink = ltn12.sink.table(response_parts),
    })

    if not res then
        return nil, code or "request failed"
    end

    return table.concat(response_parts), nil, code
end

-- ==================== curl 后端 ====================

local function request_curl(method, url, body, headers)
    -- 构造 curl 命令
    local cmd_parts = { 'curl -s -X', method }
    -- 避免特殊字符，用 -D 捕获 header + body
    table.insert(cmd_parts, '-D -')

    if headers then
        for k, v in pairs(headers) do
            table.insert(cmd_parts, '-H')
            table.insert(cmd_parts, '"' .. k .. ': ' .. v .. '"')
        end
    end
    local tmp
    if body then
        table.insert(cmd_parts, '-H "Content-Type: application/json"')
        -- 写临时文件避免 shell 转义问题
        tmp = os.tmpname()
        local f = io.open(tmp, "wb")
        if not f then return nil, "cannot write temp file" end
        f:write(body)
        f:close()
        table.insert(cmd_parts, '-d "@' .. tmp .. '"')
    end
    table.insert(cmd_parts, '"' .. url .. '"')

    local cmd = table.concat(cmd_parts, " ")
    local pipe = io.popen(cmd, "r")
    if not pipe then
        return nil, "curl execution failed"
    end
    local raw = pipe:read("*a")
    pipe:close()

    if tmp then
        os.remove(tmp)
    end

    -- 分离 header 和 body
    local header_end = raw:find("\r\n\r\n") or raw:find("\n\n")
    if not header_end then
        return raw, nil, 200
    end
    local resp_body = raw:sub(header_end + 2):gsub("^\r\n", "")
    return resp_body, nil, 200
end

-- ==================== 统一请求接口 ====================

--[[
    发送 HTTP 请求
    @param method  "GET" 或 "POST"
    @param path    API 路径（如 /api/v0/card/16178681）
    @param body    POST 请求体（string，可选）
    @param headers  额外请求头（table，可选）
    @return data(string), error(string|nil), status(number|nil)
--]]
function http.request(method, path, body, headers)
    local url = BASE_URL .. path

    -- 优先使用 LuaSocket
    local data, err, status = request_socket(method, url, body, headers)
    if data then
        return data, nil, status
    end

    -- 回退到 curl
    data, err, status = request_curl(method, url, body, headers)
    if data then
        return data, nil, status
    end

    return nil, err or "all HTTP backends failed", nil
end

function http.get(path)
    return http.request("GET", path, nil, nil)
end

function http.post(path, body, headers)
    return http.request("POST", path, body, headers)
end

-- ==================== 下载二进制文件 ====================

--[[ 下载二进制文件到本地路径 ]]
function http.download(path, file_path)
    local url = BASE_URL .. path

    -- 尝试 LuaSocket
    if socket_ok and https_ok and ltn12_ok then
        local f = io.open(file_path, "wb")
        if not f then return nil, "cannot open file for writing" end
        local sink = ltn12.sink.chain(ltn12.filter.cycle(ltn12.encode.base64), ltn12.sink.file(f))
        -- 直接二进制写入
        f:close()
        local response_parts = {}
        local res, code = https.request({
            url = url,
            method = "GET",
            sink = ltn12.sink.table(response_parts),
        })
        if not res then
            return nil, code or "download failed"
        end
        local raw = table.concat(response_parts)
        f = io.open(file_path, "wb")
        if not f then return nil, "cannot open file for writing" end
        f:write(raw)
        f:close()
        return file_path, nil, code
    end

    -- 回退到 curl 下载文件
    local cmd = 'curl -s -o "' .. file_path .. '" "' .. url .. '"'
    local ok = os.execute(cmd)
    if ok == true or ok == 0 then
        return file_path, nil, 200
    end
    return nil, "curl download failed", nil
end

-- ==================== 获取纯文本 ====================

function http.get_text(path)
    local data, err, status = http.get(path)
    if not data then
        return nil, err
    end
    return data, nil, status
end

return http
