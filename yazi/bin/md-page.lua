-- pandoc filter for pretty-render md-page.
-- Typst resolves image paths from the .typ file, which lives in a temp folder: make them absolute.
-- Mermaid, D2 and Graphviz blocks become pictures through pretty-render.
-- Remote pictures (Typst cannot fetch) become their alt text. A missing local picture says so.
local dir = os.getenv("MDPAGE_DIR") or "."
local W = os.getenv("MDPAGE_W") or "1400"

function Image(img)
  local s = img.src
  if s:match("^%a[%w+.-]*://") then
    return pandoc.Emph(img.caption)
  end
  if s:sub(1, 1) ~= "/" then
    img.src = dir .. "/" .. s
  end
  local f = io.open(img.src, "r")
  if not f then return pandoc.Strong({ pandoc.Str("[missing picture: " .. s .. "]") }) end
  f:close()
  img.attributes.width = "100%"
  return img
end

-- Fenced block language -> pretty-render kind and file suffix. presenterm writes "d2 +render";
-- pandoc keeps the first word as the class.
local DIAGRAM = {
  mermaid = { "mermaid", ".mmd" },
  d2 = { "d2", ".d2" },
  dot = { "dot", ".dot" },
  graphviz = { "dot", ".dot" },
}

function CodeBlock(cb)
  local k = DIAGRAM[cb.classes[1] or ""]
  if not k then return nil end
  -- The temp file goes in the yazi session folder, which yazi-session deletes on exit.
  local tmp = (os.getenv("YAZI_PRETTY_SESSION") or "/tmp") .. "/blk." .. tostring(os.time()) .. tostring(math.random(1e9)) .. k[2]
  local f = io.open(tmp, "w"); f:write(cb.text); f:close()
  local ok, out = pcall(pandoc.pipe, "pretty-render", { k[1], tmp, W, tostring(math.floor(tonumber(W) * 0.8)) }, "")
  os.remove(tmp)
  if not ok then return nil end
  local path = out:gsub("%s+$", "")
  -- A small diagram keeps its drawn size (pretty-render enlarges at most 3x): width as a share of
  -- the text width, read from the PNG header. Forcing 100% blew a two-node graph up past the page.
  local pct = 100
  local png = io.open(path, "rb")
  if png then
    local h = png:read(24); png:close()
    if h and #h == 24 then
      local w = ((h:byte(17) * 256 + h:byte(18)) * 256 + h:byte(19)) * 256 + h:byte(20)
      pct = math.max(5, math.min(100, math.floor(w * 100 / tonumber(W) + 0.5)))
    end
  end
  return pandoc.Para({ pandoc.Image({}, path, "", { width = pct .. "%" }) })
end

-- presenterm comment commands.
--   end_slide: a new page, so J/K in yazi turns slides.
--   column_layout: [2, 3] / column: N / reset_layout: a Typst grid with those width weights.
--   Others (pause, ...) are dropped.
local cols, open = nil, false
local function typst(s) return pandoc.RawBlock("typst", s) end

function RawBlock(rb)
  if rb.format ~= "html" then return nil end
  local body = rb.text:match("^<!%-%-%s*(.-)%s*%-%->%s*$")
  if not body then return nil end
  local layout = body:match("^column_layout:%s*%[(.-)%]")
  if layout then
    local parts = {}
    for n in layout:gmatch("%d+") do parts[#parts + 1] = n .. "fr" end
    cols, open = "(" .. table.concat(parts, ", ") .. ")", false
    return {}
  end
  if body:match("^column:%s*%d+") and cols then
    if open then return typst("], [") end
    open = true
    return typst("#grid(columns: " .. cols .. ", gutter: 1.5em, [")
  end
  local close = open and "])" or nil
  if body:match("^reset_layout") then
    cols, open = nil, false
    return close and typst(close) or {}
  end
  if body:match("^end_slide") then
    cols, open = nil, false
    return typst((close and (close .. "\n") or "") .. "#pagebreak()")
  end
  return {}
end
