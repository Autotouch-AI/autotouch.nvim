--- Official Neovim plugin for Autotouch AI (https://www.autotouch.ai).
--- Wraps the Autotouch REST API and CLI directly inside Neovim.

local M = {}

M.version = "0.1.0"

---@class AutotouchConfig
---@field api_key string|nil API key (defaults to $AUTOTOUCH_API_KEY)
---@field base_url string REST API base URL (defaults to https://app.autotouch.ai/api)
---@field app_url string Web application base URL (defaults to https://app.autotouch.ai)
---@field web_url string Marketing & docs website URL (defaults to https://www.autotouch.ai)
---@field cli_bin string Optional Autotouch CLI executable name (defaults to "autotouch")
---@field curl_bin string curl executable name (defaults to "curl")
---@field timeout_ms number HTTP/CLI timeout in milliseconds
---@field limit number Default search result limit
---@field open_win "split"|"vsplit"|"float" Window style for result buffer
---@field transport fun(req: table): table|nil, string|nil Optional custom transport for testing

local DEFAULT_CONFIG = {
  api_key = nil,
  base_url = "https://app.autotouch.ai/api",
  app_url = "https://app.autotouch.ai",
  web_url = "https://www.autotouch.ai",
  cli_bin = "autotouch",
  curl_bin = "curl",
  timeout_ms = 15000,
  limit = 25,
  open_win = "split",
  transport = nil,
}

M.config = vim.deepcopy(DEFAULT_CONFIG)

local function trim(str)
  if type(str) ~= "string" then
    return ""
  end
  return (str:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_trailing_slash(url)
  if type(url) ~= "string" then
    return ""
  end
  return (url:gsub("/+$", ""))
end

local function notify(msg, level)
  if vim and vim.notify then
    vim.notify("[autotouch] " .. tostring(msg), level or vim.log.levels.INFO, {
      title = "Autotouch",
    })
  end
end

--- Configure autotouch.nvim.
---@param opts AutotouchConfig|nil
---@return AutotouchConfig
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(DEFAULT_CONFIG), opts or {})
  M.config.base_url = strip_trailing_slash(M.config.base_url)
  M.config.app_url = strip_trailing_slash(M.config.app_url)
  M.config.web_url = strip_trailing_slash(M.config.web_url)
  return M.config
end

--- Resolve API key from call options, setup config, or AUTOTOUCH_API_KEY env var.
---@param opts table|nil
---@return string|nil
function M.resolve_api_key(opts)
  opts = opts or {}
  local candidates = {
    [1] = opts.api_key,
    [2] = M.config.api_key,
    [3] = vim.env and vim.env.AUTOTOUCH_API_KEY or nil,
    [4] = os.getenv("AUTOTOUCH_API_KEY"),
  }
  for i = 1, 4 do
    local val = candidates[i]
    if type(val) == "string" and trim(val) ~= "" then
      return trim(val)
    end
  end
  return nil
end

--- Resolve API base URL from options, config, or AUTOTOUCH_API_URL env var.
---@param opts table|nil
---@return string
function M.resolve_base_url(opts)
  opts = opts or {}
  local env_url = (vim.env and vim.env.AUTOTOUCH_API_URL) or os.getenv("AUTOTOUCH_API_URL")
  local raw = opts.base_url
    or (env_url and trim(env_url) ~= "" and env_url)
    or M.config.base_url
    or DEFAULT_CONFIG.base_url
  return strip_trailing_slash(raw)
end

--- Execute a system command via vim.system (Neovim 0.10+) or vim.fn.system (Neovim 0.9).
---@param cmd string[]
---@param opts table|nil
---@return { code: number, stdout: string, stderr: string }
function M.run_command(cmd, opts)
  opts = opts or {}
  if type(vim.system) == "function" then
    local sys_opts = {
      text = true,
      timeout = opts.timeout_ms or M.config.timeout_ms,
    }
    if opts.stdin ~= nil then
      sys_opts.stdin = opts.stdin
    end
    local res = vim.system(cmd, sys_opts):wait()
    return {
      code = res.code or 0,
      stdout = res.stdout or "",
      stderr = res.stderr or "",
    }
  end

  local stdout
  if opts.stdin ~= nil then
    stdout = vim.fn.system(cmd, opts.stdin)
  else
    stdout = vim.fn.system(cmd)
  end
  local code = vim.v.shell_error or 0
  return {
    code = code,
    stdout = stdout or "",
    stderr = "",
  }
end

--- Parse curl response where the final line contains the HTTP status code.
---@param raw string
---@return number|nil status_code
---@return string body
function M.parse_curl_output(raw)
  local normalized = (raw or ""):gsub("\r\n", "\n")
  local body, code_str = normalized:match("^(.*)\n(%d%d%d)%s*$")
  if not code_str then
    code_str = normalized:match("^(%d%d%d)%s*$")
    if code_str then
      return tonumber(code_str), ""
    end
    return nil, normalized
  end
  return tonumber(code_str), body
end

--- Send an authenticated JSON request to the Autotouch REST API.
---@param method string HTTP method ("GET", "POST", "PUT", "PATCH", "DELETE")
---@param path string Endpoint path (e.g. "/auth/check")
---@param body table|nil Optional request body table
---@param opts table|nil Optional request overrides
---@return table|nil data
---@return string|nil err
function M.request(method, path, body, opts)
  opts = opts or {}
  local api_key = M.resolve_api_key(opts)
  if not api_key then
    return nil,
      "Missing AUTOTOUCH_API_KEY. Export AUTOTOUCH_API_KEY or pass api_key to require('autotouch').setup()."
  end

  local base_url = M.resolve_base_url(opts)
  local normalized_path = path:sub(1, 1) == "/" and path or ("/" .. path)
  local url = base_url .. normalized_path

  local payload = nil
  if body ~= nil then
    local ok_enc, encoded = pcall(vim.json.encode, body)
    if not ok_enc then
      return nil, "Failed to encode JSON payload: " .. tostring(encoded)
    end
    payload = encoded
  end

  local transport = opts.transport or M.config.transport
  local status_code, raw_body

  if type(transport) == "function" then
    local res, terr = transport({
      method = method,
      url = url,
      path = normalized_path,
      headers = {
        Authorization = "Bearer " .. api_key,
        ["Content-Type"] = "application/json",
        Accept = "application/json",
        ["User-Agent"] = "autotouch.nvim/" .. M.version,
      },
      body = body,
      raw_body = payload,
    })
    if terr then
      return nil, tostring(terr)
    end
    status_code = res and res.status or 200
    if type(res and res.body) == "table" then
      if status_code >= 200 and status_code < 300 then
        return res.body, nil
      end
      local msg = res.body.detail or res.body.message or res.body.error or ("HTTP " .. status_code)
      return nil, string.format("Autotouch API error (%d): %s", status_code, tostring(msg))
    end
    raw_body = (res and res.body) or ""
  else
    local curl_bin = opts.curl_bin or M.config.curl_bin or "curl"
    if vim.fn.executable(curl_bin) ~= 1 then
      return nil, string.format("Required executable '%s' not found in PATH.", curl_bin)
    end
    local timeout_sec = math.max(1, math.floor((opts.timeout_ms or M.config.timeout_ms) / 1000))
    local cmd = {
      curl_bin,
      "-sS",
      "--max-time",
      tostring(timeout_sec),
      "-X",
      method,
      "-H",
      "Authorization: Bearer " .. api_key,
      "-H",
      "Accept: application/json",
      "-H",
      "User-Agent: autotouch.nvim/" .. M.version,
      "-w",
      "\n%{http_code}",
    }
    if payload ~= nil then
      table.insert(cmd, "-H")
      table.insert(cmd, "Content-Type: application/json")
      table.insert(cmd, "--data-binary")
      table.insert(cmd, "@-")
    end
    table.insert(cmd, url)

    local proc = M.run_command(cmd, {
      stdin = payload,
      timeout_ms = opts.timeout_ms or M.config.timeout_ms,
    })
    if proc.code ~= 0 then
      local stderr = trim(proc.stderr)
      local reason = stderr ~= "" and stderr or ("exit code " .. tostring(proc.code))
      return nil, "HTTP request failed: " .. reason
    end
    status_code, raw_body = M.parse_curl_output(proc.stdout)
    if not status_code then
      return nil, "Failed to parse HTTP status from curl output."
    end
  end

  local decoded = {}
  if type(raw_body) == "string" and trim(raw_body) ~= "" then
    local ok_dec, parsed = pcall(vim.json.decode, raw_body)
    if not ok_dec then
      if status_code >= 200 and status_code < 300 then
        return nil, "Invalid JSON response from Autotouch API: " .. tostring(parsed)
      end
      return nil, string.format("Autotouch API error (%d): %s", status_code, trim(raw_body))
    end
    decoded = parsed
  end

  if status_code < 200 or status_code >= 300 then
    local detail = (type(decoded) == "table" and (decoded.detail or decoded.message or decoded.error))
      or trim(raw_body)
      or ("HTTP " .. tostring(status_code))
    return nil, string.format("Autotouch API error (%d): %s", status_code, tostring(detail))
  end

  return decoded, nil
end

--- Open or reuse a scratch buffer to display formatted output.
---@param title string
---@param lines string[]
---@return number bufnr
function M.show_buffer(title, lines)
  local buf_name = title or "Autotouch"
  local existing = vim.fn.bufnr(buf_name)
  local bufnr
  if existing ~= -1 and vim.api.nvim_buf_is_valid(existing) then
    bufnr = existing
  else
    bufnr = vim.api.nvim_create_buf(false, true)
    pcall(vim.api.nvim_buf_set_name, bufnr, buf_name)
  end

  vim.bo[bufnr].modifiable = true
  vim.bo[bufnr].buftype = "nofile"
  vim.bo[bufnr].bufhidden = "wipe"
  vim.bo[bufnr].swapfile = false
  vim.bo[bufnr].filetype = "markdown"
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = false

  vim.keymap.set("n", "q", "<cmd>close<cr>", {
    buffer = bufnr,
    silent = true,
    nowait = true,
    desc = "Close Autotouch window",
  })

  local win_ids = vim.fn.win_findbuf(bufnr)
  if #win_ids > 0 then
    vim.api.nvim_set_current_win(win_ids[1])
  elseif M.config.open_win == "float" then
    local width = math.min(100, math.max(50, math.floor(vim.o.columns * 0.75)))
    local height = math.min(math.max(#lines + 2, 8), math.max(10, math.floor(vim.o.lines * 0.6)))
    local row = math.floor((vim.o.lines - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)
    vim.api.nvim_open_win(bufnr, true, {
      relative = "editor",
      width = width,
      height = height,
      row = row,
      col = col,
      style = "minimal",
      border = "rounded",
      title = " " .. buf_name .. " ",
      title_pos = "center",
    })
  elseif M.config.open_win == "vsplit" then
    vim.cmd("vsplit")
    vim.api.nvim_win_set_buf(0, bufnr)
  else
    vim.cmd("botright split")
    vim.api.nvim_win_set_buf(0, bufnr)
  end

  return bufnr
end

--- Format GET /auth/check payload into markdown lines.
---@param data table
---@return string[]
function M.format_status(data)
  data = data or {}
  local lines = {
    "# Autotouch API Status",
    "",
    "- **Status**: Connected",
    "- **Endpoint**: " .. M.resolve_base_url(),
  }

  local workspace = data.workspace_name or data.workspace_id or data.organization or data.org_id
  if workspace then
    table.insert(lines, "- **Workspace**: " .. tostring(workspace))
  end
  local user = data.user_email or data.email or data.user_id
  if user then
    table.insert(lines, "- **Account**: " .. tostring(user))
  end
  local key_name = data.key_name or data.name or data.prefix
  if key_name then
    table.insert(lines, "- **Key**: " .. tostring(key_name))
  end
  if type(data.scopes) == "table" and #data.scopes > 0 then
    table.insert(lines, "- **Scopes**: " .. table.concat(data.scopes, ", "))
  end
  table.insert(lines, "")
  table.insert(lines, "Docs: https://www.autotouch.ai/docs")
  return lines
end

--- Check API credentials and granted scopes (GET /auth/check).
---@param opts table|nil
---@return table|nil data
---@return string|nil err
function M.status(opts)
  opts = opts or {}
  local data, err = M.request("GET", "/auth/check", nil, opts)
  if err then
    if not opts.silent then
      notify(err, vim.log.levels.ERROR)
    end
    return nil, err
  end
  if not opts.silent then
    M.show_buffer("Autotouch Status", M.format_status(data))
  end
  return data, nil
end

--- Format search results from POST /leads/query or POST /companies/query.
---@param data table
---@param kind "leads"|"companies"
---@param query string
---@return string[]
function M.format_search_results(data, kind, query)
  data = data or {}
  local items = data.items or data.results or data.leads or data.companies or data.data or {}
  if type(items) ~= "table" then
    items = {}
  end

  local title_kind = kind == "companies" and "Companies" or "Leads"
  local lines = {
    string.format("# Autotouch %s Search: %s", title_kind, query ~= "" and query or "(all)"),
    "",
    string.format("Found %d result(s).", #items),
    "",
  }

  if #items == 0 then
    table.insert(lines, "_No matching records found._")
    return lines
  end

  for idx, item in ipairs(items) do
    if kind == "companies" then
      local name = item.name or "(unnamed company)"
      local domain = item.domain and (" (" .. tostring(item.domain) .. ")") or ""
      local id = item.id and (" `id:" .. tostring(item.id) .. "`") or ""
      table.insert(lines, string.format("%d. **%s**%s%s", idx, tostring(name), domain, id))
      local details = {}
      if item.industry then
        table.insert(details, "Industry: " .. tostring(item.industry))
      end
      if item.employee_count then
        table.insert(details, "Employees: " .. tostring(item.employee_count))
      end
      if #details > 0 then
        table.insert(lines, "   " .. table.concat(details, " | "))
      end
    else
      local full_name = trim(
        table.concat({
          tostring(item.first_name or ""),
          tostring(item.last_name or ""),
        }, " ")
      )
      if full_name == "" then
        full_name = item.name or item.email or "(unnamed lead)"
      end
      local email = item.email and (" <" .. tostring(item.email) .. ">") or ""
      local id = item.id and (" `id:" .. tostring(item.id) .. "`") or ""
      table.insert(lines, string.format("%d. **%s**%s%s", idx, full_name, email, id))
      local details = {}
      local job = item.job_title or item.title
      if job and job ~= "" then
        table.insert(details, tostring(job))
      end
      local company = item.company_name or item.company_domain
      if company and company ~= "" then
        table.insert(details, tostring(company))
      end
      if #details > 0 then
        table.insert(lines, "   " .. table.concat(details, " @ "))
      end
    end
  end

  return lines
end

--- Search Autotouch leads or companies.
---@param query string|nil Search query string
---@param kind "leads"|"companies"|nil Resource kind (defaults to "leads")
---@param opts table|nil
---@return table|nil data
---@return string|nil err
function M.search(query, kind, opts)
  opts = opts or {}
  local resource = (kind == "companies" or kind == "company") and "companies" or "leads"
  local endpoint = resource == "companies" and "/companies/query" or "/leads/query"
  local payload = {
    search = trim(query or ""),
    limit = opts.limit or M.config.limit or 25,
  }

  local data, err = M.request("POST", endpoint, payload, opts)
  if err then
    if not opts.silent then
      notify(err, vim.log.levels.ERROR)
    end
    return nil, err
  end

  if not opts.silent then
    M.show_buffer("Autotouch Search", M.format_search_results(data, resource, payload.search))
  end
  return data, nil
end

--- Parse `:AutotouchEnroll` arguments into a structured lead/enrollment table.
--- Supports both positional (`ada@acme.com Ada Lovelace acme.com`) and
--- key=value (`email=ada@acme.com first_name=Ada sequence=seq_123`) syntax.
---@param raw string|table
---@return table
function M.parse_enroll_args(raw)
  if type(raw) == "table" then
    return vim.deepcopy(raw)
  end

  local parsed = {}
  local positional = {}
  for token in tostring(raw or ""):gmatch("%S+") do
    local k, v = token:match("^([%w_%-]+)=(.+)$")
    if k and v then
      if k == "sequence" then
        parsed.sequence_id = v
      elseif k == "company" then
        parsed.company_domain = v
      elseif k == "title" then
        parsed.job_title = v
      else
        parsed[k] = v
      end
    else
      table.insert(positional, token)
    end
  end

  if positional[1] and not parsed.email then
    parsed.email = positional[1]
  end
  if positional[2] and not parsed.first_name then
    parsed.first_name = positional[2]
  end
  if positional[3] and not parsed.last_name then
    parsed.last_name = positional[3]
  end
  if positional[4] and not parsed.company_domain then
    parsed.company_domain = positional[4]
  end

  if parsed.email and not parsed.company_domain then
    local domain = parsed.email:match("@([%w%.%-]+)$")
    if domain then
      parsed.company_domain = domain
    end
  end

  return parsed
end

--- Create/enroll a lead via the Autotouch CLI (when sequence_id + CLI are present)
--- or via the Autotouch REST API (`POST /leads/`).
---@param input string|table Lead details or command arguments
---@param opts table|nil
---@return table|nil data
---@return string|nil err
function M.enroll(input, opts)
  opts = opts or {}
  local params = M.parse_enroll_args(input)
  if not params.email or trim(params.email) == "" then
    local err = "Email is required. Usage: :AutotouchEnroll <email> [first_name] [last_name] [company_domain]"
    if not opts.silent then
      notify(err, vim.log.levels.WARN)
    end
    return nil, err
  end

  -- Delegate to Autotouch CLI if explicitly requested or available with a sequence_id.
  local cli_bin = opts.cli_bin or M.config.cli_bin or "autotouch"
  if params.sequence_id and not opts.transport and not M.config.transport and vim.fn.executable(cli_bin) == 1 then
    local cmd = { cli_bin, "enroll", "--email", params.email, "--sequence", params.sequence_id }
    if params.first_name then
      table.insert(cmd, "--first-name")
      table.insert(cmd, params.first_name)
    end
    if params.last_name then
      table.insert(cmd, "--last-name")
      table.insert(cmd, params.last_name)
    end
    if params.company_domain then
      table.insert(cmd, "--company-domain")
      table.insert(cmd, params.company_domain)
    end
    local proc = M.run_command(cmd, { timeout_ms = opts.timeout_ms or M.config.timeout_ms })
    if proc.code ~= 0 then
      local err = "CLI enroll failed: " .. trim(proc.stderr ~= "" and proc.stderr or proc.stdout)
      if not opts.silent then
        notify(err, vim.log.levels.ERROR)
      end
      return nil, err
    end
    local ok_dec, decoded = pcall(vim.json.decode, proc.stdout)
    local result = ok_dec and decoded or { output = trim(proc.stdout), email = params.email }
    if not opts.silent then
      notify("Enrolled " .. params.email .. " into sequence " .. params.sequence_id)
    end
    return result, nil
  end

  local data, err = M.request("POST", "/leads/", params, opts)
  if err then
    if not opts.silent then
      notify(err, vim.log.levels.ERROR)
    end
    return nil, err
  end

  if not opts.silent then
    local id_suffix = (type(data) == "table" and data.id) and (" (id: " .. tostring(data.id) .. ")") or ""
    notify("Enrolled lead " .. params.email .. id_suffix)
  end
  return data, nil
end

--- Build the target URL for `:AutotouchOpen`.
---@param target string|nil
---@return string
function M.build_open_url(target)
  local key = trim(target or ""):lower()
  local app = strip_trailing_slash(M.config.app_url or DEFAULT_CONFIG.app_url)
  local web = strip_trailing_slash(M.config.web_url or DEFAULT_CONFIG.web_url)

  if key == "" or key == "app" or key == "dashboard" then
    return app
  elseif key == "docs" or key == "api" then
    return web .. "/docs"
  elseif key == "web" or key == "site" or key == "home" then
    return web
  elseif key == "leads" or key == "companies" or key == "sequences" or key == "settings" then
    return app .. "/" .. key
  elseif key:match("^https?://") then
    return trim(target)
  else
    local clean = trim(target):gsub("^/+", "")
    return app .. "/" .. clean
  end
end

--- Open an Autotouch web page in the system browser.
---@param target string|nil Optional target ("app", "docs", "web", "leads", "companies", "settings")
---@param opts table|nil
---@return string url
---@return string|nil err
function M.open(target, opts)
  opts = opts or {}
  local url = M.build_open_url(target)
  if opts.dry_run then
    return url, nil
  end

  if type(vim.ui) == "table" and type(vim.ui.open) == "function" then
    local ok, err = pcall(vim.ui.open, url)
    if ok then
      if not opts.silent then
        notify("Opened " .. url)
      end
      return url, nil
    end
    if err and not opts.silent then
      notify("Failed to open URL: " .. tostring(err), vim.log.levels.ERROR)
    end
    return url, tostring(err)
  end

  local opener
  if vim.fn.has("mac") == 1 then
    opener = { "open", url }
  elseif vim.fn.has("win32") == 1 then
    opener = { "cmd", "/c", "start", "", url }
  else
    opener = { "xdg-open", url }
  end

  local proc = M.run_command(opener, { timeout_ms = 5000 })
  if proc.code ~= 0 then
    local err = "Failed to open URL (" .. url .. "): " .. trim(proc.stderr)
    if not opts.silent then
      notify(err, vim.log.levels.ERROR)
    end
    return url, err
  end
  if not opts.silent then
    notify("Opened " .. url)
  end
  return url, nil
end

return M
