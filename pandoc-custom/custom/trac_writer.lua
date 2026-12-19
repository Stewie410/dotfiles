---@module "pandoc"

---Pandoc custom writer producing TracWiki (Trac 1.0 syntax)
---
---Usage:
---  pandoc -f gfm -t trac-writer.lua input.md -o output.txt
---
---Environment:
---  TRAC_HEADING_IDS  if set, emit Pandoc's heading ids as explicit `= Heading = #id` anchors
---
---This uses the classic custom-writer interface: Pandoc looks up one global function per AST element
---(`Para`, `Str`, ...), each receiving already-rendered child content as strings.

---@class trac.ItemRender
---@field lines string[] lines of the list item being rendered
---@field out string[] rendered lines
---@field in_code boolean whether the cursor is inside a `{{{ }}}` block
---@field marker string prefix of the first line (e.g. " * ")
---@field pad string prefix of every following line

---Pandoc attribute table as passed to classic writers
---@class trac.Attr
---@field id string?
---@field class string? space-separated class names

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

---Split text into lines (an empty string yields one empty line)
---@param text string
---@return string[]
local function split_lines(text)
	local lines = {}
	for line in (text .. "\n"):gmatch("(.-)\n") do
		lines[#lines + 1] = line
	end
	return lines
end

---Whether a rendered line starts a list item or a code block
---@param line string
---@return boolean
local function is_block_start(line)
	return line:match("^%s*[%*%-]%s") ~= nil
			or line:match("^%s*%d+%.%s") ~= nil
			or line:match("^%s*%a%.%s") ~= nil
			or line:match("^%s*{{{") ~= nil
end

---Escape a CamelCase word so Trac does not turn it into a wiki link
---@param word string
---@return string
local function escape_camel_case(word)
	return "!" .. word
end

---Trac markup that is escaped with `!`, as { lua pattern, replacement } pairs applied in order
---@type { [1]: string, [2]: string|fun(match: string): string }[]
local ESCAPE_RULES = {
	{ "''",                    "!''" },
	{ "__",                    "!__" },
	{ "~~",                    "!~~" },
	{ ",,",                    "!,," },
	{ "{{{",                   "!{{{" },
	{ "%*%*",                  "!**" },
	{ "//",                    "!//" },
	{ "%^",                    "!^" },
	{ "%[",                    "![" },
	{ "#(%d)",                 "!#%1" },           -- #123 ticket links
	{ "%f[%w]r(%d+)%f[%W]",    "!r%1" },           -- r123 changeset links
	{ "%f[%w]%u%l+%u%l+[%w]*", escape_camel_case }, -- WikiPageNames
}

---Escape Trac markup in running text
---@param text string
---@return string
local function escape_text(text)
	local escaped = text
	for _, rule in ipairs(ESCAPE_RULES) do
		escaped = escaped:gsub(rule[1], rule[2])
	end
	return escaped
end

---Whether a link target has a scheme (`http:`), or starts with a path or anchor character
---@param target string
---@return boolean
local function is_explicit_target(target)
	return target:match("^%a[%w+.-]*:") ~= nil or target:match("^[/#%.]") ~= nil
end

---Format `[prefix+target label]`, or `[prefix+target]` when the label repeats the target
---@param label string rendered link text
---@param plain string link text with escapes removed
---@param target string
---@param prefix string "" or "wiki:"
---@return string
local function format_link(label, plain, target, prefix)
	if plain == target then
		return "[" .. prefix .. target .. "]"
	end
	return "[" .. prefix .. target .. " " .. label .. "]"
end

---First language class of a code block's attributes
---@param attr trac.Attr?
---@return string?
local function code_language(attr)
	if attr == nil or attr.class == nil then
		return nil
	end
	return attr.class:match("%S+")
end

-- ---------------------------------------------------------------------------
-- List-item rendering
--
-- A blank line would terminate a Trac list, so blank lines inside an item are
-- either dropped (before nested lists / code) or replaced by [[BR]]s, and the
-- contents of `{{{ }}}` blocks are left untouched.
-- ---------------------------------------------------------------------------

---Render a line that is inside a `{{{ }}}` block
---@param render trac.ItemRender
---@param line string
local function render_code_line(render, line)
	if not line:match("^%s*}}}%s*$") then
		render.out[#render.out + 1] = line
		return
	end

	render.in_code = false
	render.out[#render.out + 1] = render.pad .. line
end

---Render a blank line: drop it, or fold it into a [[BR]][[BR]] at the end of the previous line
---@param render trac.ItemRender
---@param index integer index of the blank line in `render.lines`
local function render_blank_line(render, index)
	local following = render.lines[index + 1]
	if following == nil or is_block_start(following) then
		return
	end

	local last = render.out[#render.out]
	if last == nil or last:match("^%s*}}}%s*$") then
		return
	end
	render.out[#render.out] = last .. " [[BR]][[BR]]"
end

---Render an ordinary text line
---@param render trac.ItemRender
---@param line string
local function render_text_line(render, line)
	local prefix = render.pad
	if #render.out == 0 then
		prefix = render.marker
	end
	render.out[#render.out + 1] = prefix .. line

	if line:match("^%s*{{{%s*$") or line:match("^%s*{{{#!") then
		render.in_code = true
	end
end

---Indent a rendered list item: `marker` before the first line, `pad` before the rest
---@param text string rendered item
---@param marker string
---@param pad string
---@return string
local function indent_item(text, marker, pad)
	---@type trac.ItemRender
	local render = { lines = split_lines(text), out = {}, in_code = false, marker = marker, pad = pad }

	for index, line in ipairs(render.lines) do
		if render.in_code then
			render_code_line(render, line)
		elseif line == "" then
			render_blank_line(render, index)
		else
			render_text_line(render, line)
		end
	end

	return table.concat(render.out, "\n")
end

-- ---------------------------------------------------------------------------
-- Document
-- ---------------------------------------------------------------------------

---Assemble the document
---@param body string
---@param _ any metadata and template variables (unused)
---@return string
function Doc(body, _, _)
	return body .. "\n"
end

---Separator between blocks
---@return string
function Blocksep()
	return "\n\n"
end

-- ---------------------------------------------------------------------------
-- Inline elements
-- ---------------------------------------------------------------------------

---@param s string
---@return string
function Str(s)
	return escape_text(s)
end

---@return string
function Space()
	return " "
end

---@return string
function SoftBreak()
	return "\n"
end

---@return string
function LineBreak()
	return "[[BR]]"
end

---@param s string
---@return string
function Emph(s)
	return "''" .. s .. "''"
end

---@param s string
---@return string
function Strong(s)
	return "'''" .. s .. "'''"
end

---@param s string
---@return string
function Underline(s)
	return "__" .. s .. "__"
end

---@param s string
---@return string
function Strikeout(s)
	return "~~" .. s .. "~~"
end

---@param s string
---@return string
function Subscript(s)
	return ",," .. s .. ",,"
end

---@param s string
---@return string
function Superscript(s)
	return "^" .. s .. "^"
end

---Trac has no small caps
---@param s string
---@return string
function SmallCaps(s)
	return s
end

---Trac has no spans
---@param s string
---@param _ any attributes (unused)
---@return string
function Span(s, _)
	return s
end

---Citations are rendered as their text
---@param s string
---@param _ any citation list (unused)
---@return string
function Cite(s, _)
	return s
end

---@param quotetype "SingleQuote"|"DoubleQuote"
---@param s string
---@return string
function Quoted(quotetype, s)
	if quotetype == "DoubleQuote" then
		return '"' .. s .. '"'
	end
	return "'" .. s .. "'"
end

---Inline code; falls back to `{{{ }}}` when the text contains a backtick
---@param s string
---@param _ any attributes (unused)
---@return string
function Code(s, _)
	if s:find("`", 1, true) then
		return "{{{" .. s .. "}}}"
	end
	return "`" .. s .. "`"
end

---@param s string
---@return string
function InlineMath(s)
	return "`" .. s .. "`"
end

---@param s string
---@return string
function DisplayMath(s)
	return "`" .. s .. "`"
end

---Trac has no footnotes, so the note is inlined in parentheses
---@param s string
---@return string
function Note(s)
	return " (" .. s .. ")"
end

---Raw `tracwiki`/`trac` content passes through; everything else is dropped
---@param format string
---@param str string
---@return string
function RawInline(format, str)
	if format == "tracwiki" or format == "trac" then
		return str
	end
	return ""
end

---@param s string rendered link text
---@param tgt string
---@param _ any title and attributes (unused; Trac links have neither)
---@return string
function Link(s, tgt, _, _)
	local plain = s:gsub("!", "")
	local target = tgt:gsub(" ", "%%20")

	-- <http://example.com> style autolinks need no brackets
	local is_autolink = plain == target and target:match("^%a[%w+.-]*://") ~= nil
	if is_autolink or ("mailto:" .. plain) == target then
		return target
	end

	if is_explicit_target(target) then
		return format_link(s, plain, target, "")
	end
	return format_link(s, plain, target, "wiki:")
end

---@param s string alt text
---@param src string
---@param tit string? title
---@param _ any attributes (unused)
---@return string
function Image(s, src, tit, _)
	local title = tit
	if title == nil or title == "" then
		title = s:gsub("\n", " ")
	end

	if title == "" then
		return "[[Image(" .. src .. ")]]"
	end
	return "[[Image(" .. src .. ", title=" .. title .. ")]]"
end

-- ---------------------------------------------------------------------------
-- Block elements
-- ---------------------------------------------------------------------------

---A paragraph holding only an image becomes a figure; older Pandoc calls CaptionedImage for it
---@param src string
---@param tit string?
---@param caption string
---@param attr trac.Attr?
---@return string
function CaptionedImage(src, tit, caption, attr)
	return Image(caption, src, tit, attr)
end

---Newer Pandoc calls Figure instead of CaptionedImage
---@param body string
---@param _ any caption and attributes (unused)
---@return string
function Figure(body, _, _)
	return body
end

---@param s string
---@return string
function Plain(s)
	return s
end

---@param s string
---@return string
function Para(s)
	return s
end

---@param s string
---@param _ any attributes (unused)
---@return string
function Div(s, _)
	return s
end

---Raw `tracwiki`/`trac` content passes through; everything else is dropped
---@param format string
---@param str string
---@return string
function RawBlock(format, str)
	if format == "tracwiki" or format == "trac" then
		return str
	end
	return ""
end

---Trac generates heading ids itself; TRAC_HEADING_IDS emits Pandoc's as explicit anchors
local WANT_HEADING_IDS = os.getenv("TRAC_HEADING_IDS") ~= nil

---@param lvl integer
---@param s string
---@param attr trac.Attr?
---@return string
function Header(lvl, s, attr)
	local marks = string.rep("=", math.min(lvl, 6))
	local line = marks .. " " .. s .. " " .. marks

	if not WANT_HEADING_IDS or attr == nil or attr.id == nil or attr.id == "" then
		return line
	end
	return line .. " #" .. attr.id
end

---@return string
function HorizontalRule()
	return "----"
end

---Rendered as `>` citations, which nest and can hold any wiki markup
---@param s string
---@return string
function BlockQuote(s)
	local out = {}
	for _, line in ipairs(split_lines(s)) do
		if line == "" then
			out[#out + 1] = ">"
		else
			out[#out + 1] = "> " .. line
		end
	end
	return table.concat(out, "\n")
end

---@param s string
---@param attr trac.Attr?
---@return string
function CodeBlock(s, attr)
	local lang = code_language(attr)
	local opening = "{{{"
	if lang ~= nil then
		opening = "{{{#!" .. lang
	end
	return opening .. "\n" .. s .. "\n}}}"
end

---@param items string[]
---@return string
function BulletList(items)
	local out = {}
	for _, item in ipairs(items) do
		out[#out + 1] = indent_item(item, " * ", "   ")
	end
	return table.concat(out, "\n")
end

---Trac list-marker character for each Pandoc number style
---@type table<string, string>
local STYLE_MARKS = {
	Decimal = "1",
	DefaultStyle = "1",
	Example = "1",
	LowerAlpha = "a",
	UpperAlpha = "A",
	LowerRoman = "i",
	UpperRoman = "I",
}

---@param items string[]
---@param num integer? first number
---@param sty string? Pandoc number style
---@param _ any delimiter style (unused)
---@return string
function OrderedList(items, num, sty, _)
	local start = tonumber(num) or 1
	local mark = STYLE_MARKS[sty or "Decimal"] or "1"

	local out = {}
	for index, item in ipairs(items) do
		local label = mark
		if mark == "1" then
			label = tostring(start + index - 1)
		end
		out[#out + 1] = indent_item(item, " " .. label .. ". ", "    ")
	end
	return table.concat(out, "\n")
end

---Render one term with its definitions
---@param term string
---@param defs string[]
---@return string
local function render_definition(term, defs)
	local out = { " " .. term .. "::" }
	for _, def in ipairs(defs) do
		out[#out + 1] = indent_item(def, "   ", "   ")
	end
	return table.concat(out, "\n")
end

---@param items table<string, string[]>[] each item maps one term to its definitions
---@return string
function DefinitionList(items)
	local out = {}
	for _, item in ipairs(items) do
		for term, defs in pairs(item) do
			out[#out + 1] = render_definition(term, defs)
		end
	end
	return table.concat(out, "\n")
end

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

---Make cell content single-line: paragraph breaks become [[BR]], soft breaks become spaces
---@param text string
---@return string
local function flatten_cell(text)
	local flat = text:gsub("\n\n+", " [[BR]] ")
	flat = flat:gsub("\n", " ")
	return flat
end

---Whether any header cell has content
---@param headers string[]
---@return boolean
local function has_header(headers)
	for _, header in ipairs(headers) do
		if header ~= "" then
			return true
		end
	end
	return false
end

---Render the header row: `||= a =||= b =||`
---@param headers string[]
---@return string
local function render_header_row(headers)
	local cells = {}
	for _, header in ipairs(headers) do
		if header == "" then
			cells[#cells + 1] = " "
		else
			cells[#cells + 1] = "= " .. flatten_cell(header) .. " ="
		end
	end
	return "||" .. table.concat(cells, "||") .. "||"
end

---Render a body row; an empty cell is padded because an empty `||||` means colspan in Trac
---@param row string[]
---@return string
local function render_body_row(row)
	local cells = {}
	for _, cell in ipairs(row) do
		cells[#cells + 1] = " " .. flatten_cell(cell) .. " "
	end
	return "||" .. table.concat(cells, "||") .. "||"
end

---@param caption string?
---@param _ any column alignments and widths (unused; Trac 1.0 has neither)
---@param headers string[]
---@param rows string[][]
---@return string
function Table(caption, _, _, headers, rows)
	local out = {}
	if caption ~= nil and caption ~= "" then
		out[#out + 1] = "'''" .. caption .. "'''\n"
	end

	if has_header(headers) then
		out[#out + 1] = render_header_row(headers)
	end
	for _, row in ipairs(rows) do
		out[#out + 1] = render_body_row(row)
	end
	return table.concat(out, "\n")
end

-- ---------------------------------------------------------------------------
-- Fallback for elements this writer does not know
-- ---------------------------------------------------------------------------

---Build a handler that reports an unsupported element and renders nothing
---@param key string element name
---@return fun(): string
local function make_unknown_handler(key)
	return function()
		io.stderr:write("trac-writer: unknown element type: " .. key .. "\n")
		return ""
	end
end

---`__index` for the global table: any undefined global looked up by Pandoc becomes a handler
---@param _ table
---@param key string
---@return fun(): string
local function lookup_unknown(_, key)
	return make_unknown_handler(key)
end

setmetatable(_G, { __index = lookup_unknown })
