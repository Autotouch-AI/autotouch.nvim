if vim.g.loaded_autotouch == 1 then
  return
end
if vim.fn.has("nvim-0.9") ~= 1 then
  vim.api.nvim_err_writeln("autotouch.nvim requires Neovim 0.9 or higher")
  return
end
vim.g.loaded_autotouch = 1

local function trim(str)
  return (tostring(str or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

vim.api.nvim_create_user_command("AutotouchStatus", function()
  require("autotouch").status()
end, {
  desc = "Verify Autotouch API key credentials and granted scopes",
})

vim.api.nvim_create_user_command("AutotouchSearch", function(opts)
  local autotouch = require("autotouch")
  local raw = trim(opts.args)

  if raw == "" then
    vim.ui.input({ prompt = "Autotouch search query (leads): " }, function(input)
      if input and trim(input) ~= "" then
        autotouch.search(trim(input), "leads")
      end
    end)
    return
  end

  local first, rest = raw:match("^(%S+)%s*(.*)$")
  if first == "leads" or first == "companies" or first == "company" then
    autotouch.search(trim(rest), first)
  else
    autotouch.search(raw, "leads")
  end
end, {
  nargs = "*",
  complete = function(arg_lead, cmd_line)
    local parts = vim.split(trim(cmd_line), "%s+")
    if #parts <= 2 then
      local choices = { "leads", "companies" }
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arg_lead)
      end, choices)
    end
    return {}
  end,
  desc = "Search Autotouch leads or companies (:AutotouchSearch [leads|companies] <query>)",
})

vim.api.nvim_create_user_command("AutotouchEnroll", function(opts)
  local autotouch = require("autotouch")
  local raw = trim(opts.args)

  if raw == "" then
    vim.ui.input({ prompt = "Lead email to enroll: " }, function(email)
      if email and trim(email) ~= "" then
        autotouch.enroll(trim(email))
      end
    end)
    return
  end

  autotouch.enroll(raw)
end, {
  nargs = "*",
  desc = "Create or enroll a lead in Autotouch (:AutotouchEnroll <email> [first] [last] [domain])",
})

vim.api.nvim_create_user_command("AutotouchOpen", function(opts)
  require("autotouch").open(opts.args)
end, {
  nargs = "?",
  complete = function(arg_lead)
    local targets = { "app", "docs", "web", "leads", "companies", "sequences", "settings" }
    return vim.tbl_filter(function(item)
      return vim.startswith(item, arg_lead)
    end, targets)
  end,
  desc = "Open Autotouch app or documentation in the system browser",
})
