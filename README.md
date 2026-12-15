# autotouch.nvim

[![CI](https://github.com/Autotouch-AI/autotouch.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/Autotouch-AI/autotouch.nvim/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Neovim](https://img.shields.io/badge/Neovim-0.9%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)

Official Neovim plugin for [Autotouch AI](https://www.autotouch.ai) — the AI-first sales engagement platform for growing sales teams.

Verify API credentials, search leads and companies, enroll contacts, and jump directly to your Autotouch workspace or [API documentation](https://www.autotouch.ai/docs) without leaving Neovim.

## Features

- **Zero external Lua dependencies** — uses Neovim's built-in `vim.system` (0.10+) / `vim.fn.system` (0.9), `vim.json`, `vim.ui.open`, and `curl`.
- **Interactive commands**:
  - `:AutotouchStatus` — verify `$AUTOTOUCH_API_KEY` and inspect workspace & granted scopes (`GET /auth/check`).
  - `:AutotouchSearch [leads|companies] <query>` — search leads (`POST /leads/query`) or companies (`POST /companies/query`) in a formatted scratch buffer.
  - `:AutotouchEnroll <email> [first] [last] [domain]` — create or enroll a lead via REST API (`POST /leads/`) or the `autotouch` CLI.
  - `:AutotouchOpen [app|docs|web|leads|companies|sequences|settings]` — open Autotouch directly in your browser.
- **Built-in vimdoc** (`:help autotouch`) and full Lua API (`require("autotouch")`).

## Requirements

- Neovim 0.9 or higher
- `curl` in your `$PATH`
- An Autotouch Developer API Key (`AUTOTOUCH_API_KEY`) — generate one in **Settings -> Developer API Keys** at [app.autotouch.ai](https://app.autotouch.ai) (see the [Autotouch Documentation](https://www.autotouch.ai/docs))

```bash
export AUTOTOUCH_API_KEY="stk_your_api_key"
```

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "Autotouch-AI/autotouch.nvim",
  cmd = {
    "AutotouchStatus",
    "AutotouchSearch",
    "AutotouchEnroll",
    "AutotouchOpen",
  },
  opts = {
    -- Defaults to $AUTOTOUCH_API_KEY
    -- api_key = os.getenv("AUTOTOUCH_API_KEY"),
    open_win = "split", -- "split" | "vsplit" | "float"
  },
}
```

### [packer.nvim](https://github.com/wbthomason/packer.nvim)

```lua
use({
  "Autotouch-AI/autotouch.nvim",
  config = function()
    require("autotouch").setup()
  end,
})
```

### [vim-plug](https://github.com/junegunn/vim-plug)

```vim
Plug 'Autotouch-AI/autotouch.nvim'
```

Then in your `init.lua`:

```lua
require("autotouch").setup()
```

## Configuration

All options are optional and have sensible defaults:

```lua
require("autotouch").setup({
  api_key = nil,                             -- falls back to $AUTOTOUCH_API_KEY
  base_url = "https://app.autotouch.ai/api", -- overrideable via $AUTOTOUCH_API_URL
  app_url = "https://app.autotouch.ai",
  web_url = "https://www.autotouch.ai",
  cli_bin = "autotouch",                     -- optional Autotouch CLI binary
  curl_bin = "curl",
  timeout_ms = 15000,
  limit = 25,
  open_win = "split",                        -- "split" | "vsplit" | "float"
})
```

## Usage

### Commands

```vim
" Verify your API key and inspect granted scopes
:AutotouchStatus

" Search leads (default) or companies
:AutotouchSearch acme.com
:AutotouchSearch leads Ada
:AutotouchSearch companies Acme

" Create or enroll a lead (positional or key=value arguments)
:AutotouchEnroll ada@acme.com Ada Lovelace acme.com
:AutotouchEnroll email=ada@acme.com first_name=Ada last_name=Lovelace title=VP_Sales sequence=seq_123

" Open Autotouch web app or docs in your browser
:AutotouchOpen
:AutotouchOpen docs
:AutotouchOpen leads
```

Press `q` in any Autotouch result buffer to close it.

### Lua API

```lua
local autotouch = require("autotouch")

autotouch.setup({
  open_win = "float",
})

local status, err = autotouch.status({ silent = true })
local leads, lerr = autotouch.search("acme.com", "leads", { silent = true })
local lead, eerr = autotouch.enroll({
  email = "ada@acme.com",
  first_name = "Ada",
  last_name = "Lovelace",
  company_domain = "acme.com",
}, { silent = true })
```

## Development & Testing

Run the headless Neovim test suite:

```bash
nvim --headless -u NONE -l tests/run_tests.lua
```

## Links

- Website: [https://www.autotouch.ai](https://www.autotouch.ai)
- Documentation: [https://www.autotouch.ai/docs](https://www.autotouch.ai/docs)
- OpenAPI Spec: [https://github.com/Autotouch-AI/autotouch-openapi](https://github.com/Autotouch-AI/autotouch-openapi)
- Lua SDK: [https://github.com/Autotouch-AI/autotouch-lua](https://github.com/Autotouch-AI/autotouch-lua)

## License

MIT — see [LICENSE](LICENSE).
