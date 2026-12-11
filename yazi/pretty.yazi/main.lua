--- @since 26.9.1
-- pretty: preview a source file as the picture it describes (Graphviz, D2, Mermaid, gnuplot,
-- Markdown pages, presenterm slides, a frame of a video or GIF). Rendering is done by
-- `pretty-render KIND FILE W H PAGE CELL_H`, which writes the PNG into the yazi session folder
-- (deleted when yazi exits; no persistent cache). The PNG goes through yazi's own image path.
-- Each PNG is sized to the preview area in pixels, since yazi never enlarges a picture.
--
-- Kinds (previewer args): dot, d2, mermaid, gnuplot, gpdata, md-page, md, video.
--   md: a Markdown file with a picture, a Mermaid block or presenterm slide breaks becomes a page
--       picture (md-page); any other Markdown keeps the mcat text preview through piper.
-- J/K (seek) turns pages for md-page, steps 10% through a video, scrolls text for the mcat preview.
-- On a render failure: the file's text, and the error in a yazi notification.

local M = {}

local MCAT = 'mcat -c -P -f --silent --theme nord --sc "${w}x${h}" "$1"'

local function px(job)
	local cw, ch = rt.term.cell_size()
	if not cw then
		cw, ch = 11, 23 -- Jason's retina pane, measured in findings/yazi-fit.md
	end
	return math.floor(job.area.w * cw), math.floor(job.area.h * ch), math.floor(ch)
end

local PAGED = { ["md-page"] = true, video = true }

-- The job is a plain table (yazi-runner/src/previewer/job.rs); built-in previewers read it with raw_get.
local function with(job, t)
	-- Copy every field: yazi main added one (a Scope) that piper needs; a fixed list broke there.
	local n = {}
	for k, v in pairs(job) do
		n[k] = v
	end
	for k, v in pairs(t) do
		n[k] = v
	end
	return n
end

local function rich_md(path)
	local f = io.open(path, "r")
	if not f then
		return false
	end
	local s = f:read(256 * 1024) or ""
	f:close()
	return s:find("```mermaid", 1, true) ~= nil
		or s:find("<!%-%-%s*end_slide%s*%-%->") ~= nil
		or s:find("!%[[^%]]*%]%([^%)]+%)") ~= nil
end

-- yazi draws a preview only if its area is the whole preview area (yazi-fm/src/mgr/preview.rs:21),
-- so the error cannot share the area with the text: it goes to a notification, the source fills the area.
local function fallback(job, msg)
	ya.notify { title = "preview: " .. tostring(job.file.name), content = msg, level = "warn", timeout = 6 }
	require("code"):peek(job)
end

local function kind_of(job)
	-- A seek job carries no args (yazi-runner/src/previewer/job.rs, SeekJob): go by the name.
	local kind = job.args and job.args[1]
	if not kind then
		local mime = tostring(job.mime or "")
		local name = tostring(job.file.name):lower()
		kind = (name:match("%.md$") and "md") or ((mime:match("^video/") or mime == "image/gif") and "video") or nil
	end
	if kind == "md" then
		return rich_md(tostring(job.file.path)) and "md-page" or "md-text"
	end
	return kind
end

function M:peek(job)
	local kind = kind_of(job)
	if kind == "md-text" then
		return require("piper"):peek(with(job, { args = { MCAT } }))
	end

	local W, H, CH = px(job)
	local page = PAGED[kind] and job.skip or 0
	local out, err = Command("pretty-render")
		:arg({ kind, tostring(job.file.path), tostring(W), tostring(H), tostring(page), tostring(CH) })
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:output()

	if not out then
		return fallback(job, "pretty-render did not start: " .. tostring(err))
	end
	if out.status.code == 3 and page > 0 then
		return ya.emit("peek", { page - 1, only_if = job.file.url, upper_bound = true })
	end
	local path = out.stdout:gsub("%s+$", "")
	if not out.status.success or path == "" then
		local msg = out.stderr:gsub("%s+$", ""):gsub("\n.*", "")
		return fallback(job, msg ~= "" and msg or ("pretty-render exit " .. tostring(out.status.code)))
	end

	local _, e = ya.image_show(Url(path), job.area)
	ya.preview_widget(job, e)
end

function M:seek(job)
	local kind = kind_of(job)
	if kind == "md-text" then
		return require("code"):seek(job)
	elseif not PAGED[kind] then
		return
	end
	local h = cx.active.current.hovered
	if h and h.url == job.file.url then
		ya.emit("peek", { math.max(0, cx.active.preview.skip + (job.units > 0 and 1 or -1)), only_if = job.file.url })
	end
end

return M
