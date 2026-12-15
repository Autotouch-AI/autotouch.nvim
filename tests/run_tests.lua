-- Automated headless Neovim test suite for autotouch.nvim
-- Run with: nvim --headless -u NONE -c "set rtp+=." -l tests/run_tests.lua

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(
      string.format(
        "%s: expected %s, got %s",
        msg or "assertion failed",
        vim.inspect(expected),
        vim.inspect(actual)
      ),
      2
    )
  end
end

local function assert_true(cond, msg)
  if not cond then
    error(msg or "expected truthy value", 2)
  end
end

local function assert_contains(haystack, needle, msg)
  if type(haystack) ~= "string" or not haystack:find(needle, 1, true) then
    error(
      string.format(
        "%s: expected %q to contain %q",
        msg or "substring assertion failed",
        tostring(haystack),
        tostring(needle)
      ),
      2
    )
  end
end

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    io.stdout:write(string.format("  PASS  %s\n", name))
  else
    failed = failed + 1
    io.stderr:write(string.format("  FAIL  %s\n        %s\n", name, tostring(err)))
  end
end

-- Ensure runtimepath includes repository root and load plugin commands.
vim.opt.rtp:prepend(".")
vim.cmd("runtime plugin/autotouch.lua")

local autotouch = require("autotouch")

io.stdout:write("Running autotouch.nvim test suite...\n")

test("plugin registers expected user commands", function()
  local cmds = vim.api.nvim_get_commands({})
  assert_true(cmds.AutotouchStatus ~= nil, "AutotouchStatus should be registered")
  assert_true(cmds.AutotouchSearch ~= nil, "AutotouchSearch should be registered")
  assert_true(cmds.AutotouchEnroll ~= nil, "AutotouchEnroll should be registered")
  assert_true(cmds.AutotouchOpen ~= nil, "AutotouchOpen should be registered")
end)

test("setup merges user config and strips trailing slashes", function()
  local cfg = autotouch.setup({
    api_key = "stk_test_123",
    base_url = "https://app.autotouch.ai/api/",
    app_url = "https://app.autotouch.ai/",
    web_url = "https://www.autotouch.ai/",
    limit = 50,
    open_win = "float",
  })
  assert_eq(cfg.api_key, "stk_test_123", "api_key")
  assert_eq(cfg.base_url, "https://app.autotouch.ai/api", "base_url trimmed")
  assert_eq(cfg.app_url, "https://app.autotouch.ai", "app_url trimmed")
  assert_eq(cfg.web_url, "https://www.autotouch.ai", "web_url trimmed")
  assert_eq(cfg.limit, 50, "limit")
  assert_eq(cfg.open_win, "float", "open_win")
end)

test("resolve_api_key falls back to AUTOTOUCH_API_KEY env var", function()
  local prev = vim.env.AUTOTOUCH_API_KEY
  autotouch.setup({ api_key = nil })
  vim.env.AUTOTOUCH_API_KEY = "stk_from_env"
  assert_eq(autotouch.resolve_api_key(), "stk_from_env", "env fallback")
  assert_eq(autotouch.resolve_api_key({ api_key = "stk_override" }), "stk_override", "call override")
  vim.env.AUTOTOUCH_API_KEY = prev
end)

test("request fails cleanly when AUTOTOUCH_API_KEY is missing", function()
  local prev = vim.env.AUTOTOUCH_API_KEY
  vim.env.AUTOTOUCH_API_KEY = nil
  autotouch.setup({ api_key = nil })
  local data, err = autotouch.request("GET", "/auth/check")
  assert_eq(data, nil, "data should be nil")
  assert_contains(err, "AUTOTOUCH_API_KEY", "missing key error message")
  vim.env.AUTOTOUCH_API_KEY = prev
end)

test("parse_curl_output extracts status code and body", function()
  local code, body = autotouch.parse_curl_output('{"ok":true}\n200\n')
  assert_eq(code, 200, "http status")
  assert_eq(body, '{"ok":true}', "body")

  local code2, body2 = autotouch.parse_curl_output("204\n")
  assert_eq(code2, 204, "empty body status")
  assert_eq(body2, "", "empty body")
end)

test("status calls GET /auth/check with Bearer token and formats output", function()
  local captured = nil
  autotouch.setup({
    api_key = "stk_status_test",
    transport = function(req)
      captured = req
      return {
        status = 200,
        body = vim.json.encode({
          workspace_name = "Acme Revenue",
          user_email = "rep@acme.com",
          scopes = { "leads:read", "leads:write", "companies:read" },
        }),
      }
    end,
  })

  local data, err = autotouch.status({ silent = true })
  assert_eq(err, nil, "no error")
  assert_eq(captured.method, "GET", "method")
  assert_eq(captured.url, "https://app.autotouch.ai/api/auth/check", "url")
  assert_eq(captured.headers.Authorization, "Bearer stk_status_test", "auth header")
  assert_eq(data.workspace_name, "Acme Revenue", "workspace")

  local lines = autotouch.format_status(data)
  local joined = table.concat(lines, "\n")
  assert_contains(joined, "Acme Revenue", "formatted workspace")
  assert_contains(joined, "leads:read, leads:write, companies:read", "formatted scopes")
  assert_contains(joined, "https://www.autotouch.ai/docs", "docs link")
end)

test("search queries leads and companies endpoints and formats results", function()
  local requests = {}
  autotouch.setup({
    api_key = "stk_search_test",
    limit = 10,
    transport = function(req)
      table.insert(requests, req)
      if req.path == "/leads/query" then
        return {
          status = 200,
          body = vim.json.encode({
            items = {
              {
                id = "lead_1",
                first_name = "Ada",
                last_name = "Lovelace",
                email = "ada@acme.com",
                job_title = "VP of Sales",
                company_domain = "acme.com",
              },
            },
          }),
        }
      end
      return {
        status = 200,
        body = vim.json.encode({
          items = {
            {
              id = "comp_1",
              name = "Acme Corp",
              domain = "acme.com",
              industry = "Software",
              employee_count = "250",
            },
          },
        }),
      }
    end,
  })

  local leads, lerr = autotouch.search("acme.com", "leads", { silent = true })
  assert_eq(lerr, nil, "leads search error")
  assert_eq(requests[1].method, "POST", "leads method")
  assert_eq(requests[1].path, "/leads/query", "leads path")
  assert_eq(requests[1].body.search, "acme.com", "leads search term")
  assert_eq(requests[1].body.limit, 10, "leads limit")
  local lead_text = table.concat(autotouch.format_search_results(leads, "leads", "acme.com"), "\n")
  assert_contains(lead_text, "Ada Lovelace", "lead name")
  assert_contains(lead_text, "ada@acme.com", "lead email")

  local comps, cerr = autotouch.search("Acme", "companies", { silent = true })
  assert_eq(cerr, nil, "companies search error")
  assert_eq(requests[2].path, "/companies/query", "companies path")
  local comp_text = table.concat(autotouch.format_search_results(comps, "companies", "Acme"), "\n")
  assert_contains(comp_text, "Acme Corp", "company name")
  assert_contains(comp_text, "Employees: 250", "employee count")
end)

test("parse_enroll_args supports positional and key=value formats", function()
  local p1 = autotouch.parse_enroll_args("ada@acme.com Ada Lovelace")
  assert_eq(p1.email, "ada@acme.com", "positional email")
  assert_eq(p1.first_name, "Ada", "positional first_name")
  assert_eq(p1.last_name, "Lovelace", "positional last_name")
  assert_eq(p1.company_domain, "acme.com", "inferred company_domain")

  local p2 = autotouch.parse_enroll_args(
    "email=grace@navy.mil first_name=Grace last_name=Hopper company=navy.mil title=Admiral sequence=seq_42"
  )
  assert_eq(p2.email, "grace@navy.mil", "kv email")
  assert_eq(p2.company_domain, "navy.mil", "kv company alias")
  assert_eq(p2.job_title, "Admiral", "kv title alias")
  assert_eq(p2.sequence_id, "seq_42", "kv sequence alias")
end)

test("enroll posts to /leads/ and validates required email", function()
  local captured = nil
  autotouch.setup({
    api_key = "stk_enroll_test",
    transport = function(req)
      captured = req
      return {
        status = 201,
        body = vim.json.encode({ id = "lead_99", email = req.body.email }),
      }
    end,
  })

  local bad, berr = autotouch.enroll("", { silent = true })
  assert_eq(bad, nil, "missing email returns nil")
  assert_contains(berr, "Email is required", "missing email error")

  local created, cerr = autotouch.enroll("ada@acme.com Ada Lovelace", { silent = true })
  assert_eq(cerr, nil, "enroll error")
  assert_eq(captured.method, "POST", "enroll method")
  assert_eq(captured.path, "/leads/", "enroll path")
  assert_eq(captured.body.email, "ada@acme.com", "enroll email")
  assert_eq(created.id, "lead_99", "created lead id")
end)

test("open resolves target shortcuts cleanly", function()
  autotouch.setup({})
  assert_eq(autotouch.build_open_url(""), "https://app.autotouch.ai", "default app url")
  assert_eq(autotouch.build_open_url("docs"), "https://www.autotouch.ai/docs", "docs url")
  assert_eq(autotouch.build_open_url("web"), "https://www.autotouch.ai", "web url")
  assert_eq(autotouch.build_open_url("leads"), "https://app.autotouch.ai/leads", "leads url")
  assert_eq(autotouch.build_open_url("companies"), "https://app.autotouch.ai/companies", "companies url")

  local url, err = autotouch.open("docs", { dry_run = true, silent = true })
  assert_eq(err, nil, "dry_run open error")
  assert_eq(url, "https://www.autotouch.ai/docs", "dry_run open url")
end)

test("request surfaces API HTTP errors and invalid JSON cleanly", function()
  autotouch.setup({
    api_key = "stk_err_test",
    transport = function()
      return {
        status = 401,
        body = vim.json.encode({ detail = "Invalid API key" }),
      }
    end,
  })
  local data, err = autotouch.status({ silent = true })
  assert_eq(data, nil, "401 data nil")
  assert_contains(err, "401", "401 code")
  assert_contains(err, "Invalid API key", "401 detail")

  autotouch.setup({
    api_key = "stk_err_test",
    transport = function()
      return {
        status = 200,
        body = "{not-valid-json",
      }
    end,
  })
  local data2, err2 = autotouch.status({ silent = true })
  assert_eq(data2, nil, "bad json data nil")
  assert_contains(err2, "Invalid JSON", "bad json message")
end)

test("show_buffer creates a read-only markdown scratch buffer", function()
  autotouch.setup({ open_win = "split" })
  local bufnr = autotouch.show_buffer("Autotouch Test", { "# Hello", "World" })
  assert_true(vim.api.nvim_buf_is_valid(bufnr), "buffer should be valid")
  assert_eq(vim.bo[bufnr].filetype, "markdown", "filetype")
  assert_eq(vim.bo[bufnr].modifiable, false, "read-only buffer")
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  assert_eq(lines[1], "# Hello", "line 1")
  assert_eq(lines[2], "World", "line 2")
end)

io.stdout:write(string.format("\nResults: %d passed, %d failed\n", passed, failed))
if failed > 0 then
  os.exit(1)
end
os.exit(0)
