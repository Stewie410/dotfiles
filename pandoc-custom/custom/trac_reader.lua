---@module "pandoc"

---Pandoc custom reader for TracWiki (Trac 1.0 syntax)
---
---Usage:
---  pandoc -f trac-reader.lua -t gfm input.trac -o output.md
---
---Requires Pandoc >= 2.14 (custom readers); tested on 3.1.
---
---Layout of this file:
---  utils            string helpers
---  parsers.inline   inline markup  (parsers.inline.parse)
---  parsers.code     `{{{ }}}` blocks
---  parsers.list     bullet, numbered and definition lists
---  parsers.table    `||` tables
---  parsers.block    block dispatcher (parsers.block.parse) and the per-block parsers
---  Reader           entry point
---
---Everything lives in tables and is looked up at call time, so the parsers can
---call each other (parse_blocks <-> parse_inlines, ...) regardless of definition order.

---@diagnostic disable-next-line: undefined-global
local pandoc = pandoc ---@type pandoc

---@alias trac.Inline table pandoc inline element
---@alias trac.Block table pandoc block element
---@alias trac.ListKind "bullet"|"ordered"|"def"

---Mutable state while scanning one run of inline text
---@class trac.InlineState
---@field src string text being parsed
---@field pos integer current (1-based) position in `src`
---@field out trac.Inline[] finished inline elements
---@field buf string[] pending plain-text fragments, not yet split into words

---Inline emphasis marker and the pandoc constructor it maps to
---@class trac.Marker
---@field mark string opening/closing delimiter
---@field wrap fun(inlines: trac.Inline[]): trac.Inline

---One line of a list (bullet, numbered, or definition)
---@class trac.ListItem
---@field indent integer leading whitespace width
---@field kind trac.ListKind
---@field text string text following the marker
---@field marker string? ordered-list marker ("1", "a", "iv", ...)
---@field term string? definition-list term
---@field lines string[] pending text lines, not yet converted to blocks
---@field blocks trac.Block[] content of the item

---Consecutive items of the same kind, on their way to becoming one pandoc list
---@class trac.ListGroup
---@field kind trac.ListKind
---@field entries table[]
---@field start integer? first number of an ordered list
---@field style string? pandoc list-number style

---@class trac.Heading
---@field level integer
---@field text string
---@field id string? explicit anchor, if one was given

---Block-level parser: appends to `blocks` and returns the next line index, or nil if the line is not its kind of block
---@alias trac.BlockParser fun(lines: string[], index: integer, line: string, blocks: trac.Block[]): integer?

---String helpers
---@class trac.Utils
local utils = {}

---Parsers, grouped by the kind of markup they read
---@class trac.Parsers
---@field inline table inline markup
---@field code table `{{{ }}}` blocks
---@field list table list blocks
---@field table table `||` tables
---@field block table block dispatcher and per-block parsers
local parsers = {
	inline = {},
	code = {},
	list = {},
	table = {},
	block = {},
}

-- ---------------------------------------------------------------------------
-- utils
-- ---------------------------------------------------------------------------

---Strip leading and trailing whitespace
---@param text string
---@return string
function utils.trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

---Width of the leading whitespace of a line
---@param line string
---@return integer
function utils.indent_of(line)
	local lead = line:match("^%s*")
	if lead == nil then
		return 0
	end
	return #lead
end

---Whether a line is empty or whitespace only
---@param line string
---@return boolean
function utils.is_blank(line)
	return line:match("^%s*$") ~= nil
end

---Split text into lines, normalising CRLF/CR line endings
---@param text string
---@return string[]
function utils.split_lines(text)
	local normalised = text:gsub("\r\n", "\n"):gsub("\r", "\n")
	local lines = {}
	for line in (normalised .. "\n"):gmatch("(.-)\n") do
		lines[#lines + 1] = line
	end
	return lines
end

---Remove the indentation shared by all non-blank lines
---@param lines string[]
---@return string[] stripped
function utils.strip_common_indent(lines)
	local smallest = math.huge
	for _, line in ipairs(lines) do
		if not utils.is_blank(line) then
			smallest = math.min(smallest, utils.indent_of(line))
		end
	end
	if smallest == math.huge then
		smallest = 0
	end

	local stripped = {}
	for index, line in ipairs(lines) do
		stripped[index] = line:sub(smallest + 1)
	end
	return stripped
end

---Append all of `source` to the end of `target`
---@param target table
---@param source table
function utils.append_all(target, source)
	for _, value in ipairs(source) do
		target[#target + 1] = value
	end
end

---Consume one whitespace run or one word of `text` starting at `pos`
---@param out trac.Inline[] destination for the Space/SoftBreak/Str element
---@param text string
---@param pos integer
---@return integer next_pos
function utils.add_text_token(out, text, pos)
	local _, newline_end = text:find("^%s*\n%s*", pos)
	if newline_end ~= nil then
		out[#out + 1] = pandoc.SoftBreak()
		return newline_end + 1
	end

	local _, space_end = text:find("^%s+", pos)
	if space_end ~= nil then
		out[#out + 1] = pandoc.Space()
		return space_end + 1
	end

	local _, word_end = text:find("^%S+", pos)
	if word_end == nil then
		return #text + 1
	end
	out[#out + 1] = pandoc.Str(text:sub(pos, word_end))
	return word_end + 1
end

---Split plain text into Str / Space / SoftBreak elements
---@param out trac.Inline[] destination
---@param text string
function utils.add_text(out, text)
	local pos = 1
	while pos <= #text do
		pos = utils.add_text_token(out, text, pos)
	end
end

-- ---------------------------------------------------------------------------
-- parsers.inline
-- ---------------------------------------------------------------------------

---Wrap inlines as bold-italic (the `'''''` marker)
---@param inlines trac.Inline[]
---@return trac.Inline
function parsers.inline.wrap_strong_emph(inlines)
	return pandoc.Strong({ pandoc.Emph(inlines) })
end

---Emphasis markers, longest first so `'''''` wins over `'''` and `''`
---@type trac.Marker[]
parsers.inline.MARKERS = {
	{ mark = "'''''", wrap = parsers.inline.wrap_strong_emph },
	{ mark = "'''",   wrap = pandoc.Strong },
	{ mark = "''",    wrap = pandoc.Emph },
	{ mark = "__",    wrap = pandoc.Underline },
	{ mark = "~~",    wrap = pandoc.Strikeout },
	{ mark = ",,",    wrap = pandoc.Subscript },
	{ mark = "^",     wrap = pandoc.Superscript },
	{ mark = "**",    wrap = pandoc.Strong }, -- WikiCreole style
	{ mark = "//",    wrap = pandoc.Emph },  -- WikiCreole style
}

---Find the closing marker; for `''`, skip `'''` runs since those belong to bold
---@param src string
---@param from integer where to start looking
---@param marker string
---@return integer? position
function parsers.inline.find_close(src, from, marker)
	local at = from
	while true do
		local found = src:find(marker, at, true)
		if found == nil then
			return nil
		end
		if marker ~= "''" then
			return found
		end

		local run = src:match("^'+", found)
		if run == nil or #run < 3 then
			return found
		end
		at = found + #run
	end
end

---Whether a bracket target looks like a link (scheme, path, anchor, or CamelCase page)
---@param target string
---@return boolean
function parsers.inline.is_link_target(target)
	if target:match("^%a[%w_+.-]*:") then
		return true
	end
	if target:match("^[/#%.]") then
		return true
	end
	return target:match("^%u%l+%u%l*%l[%w]*$") ~= nil
end

---Build a pandoc Link, translating `wiki:Page` into a plain page target
---@param target string
---@param label string? link text; defaults to the target
---@return trac.Inline
function parsers.inline.make_link(target, label)
	local link_target = utils.trim(target)
	local page = link_target:match('^wiki:"(.-)"$') or link_target:match("^wiki:(.+)$")
	if page ~= nil then
		link_target = page
	end

	if label == nil or label == "" then
		return pandoc.Link({ pandoc.Str(page or link_target) }, link_target)
	end
	return pandoc.Link(parsers.inline.parse(label), link_target)
end

---Split a comma-separated argument list
---@param text string
---@return string[]
function parsers.inline.split_commas(text)
	local parts = {}
	for part in (text .. ","):gmatch("%s*(.-)%s*,") do
		parts[#parts + 1] = part
	end
	return parts
end

---Build an Image from the arguments of `[[Image(src, title=..., ...)]]`
---@param args string text between the parentheses
---@return trac.Inline
function parsers.inline.make_image(args)
	local parts = parsers.inline.split_commas(args)
	local src = parts[1] or ""
	local title = ""
	for index = 2, #parts do
		local value = parts[index]:match("^title%s*=%s*(.*)$")
		if value ~= nil then
			title = value:gsub('^"(.*)"$', "%1")
		end
	end

	local alt = {}
	if title ~= "" then
		utils.add_text(alt, title)
	end
	return pandoc.Image(alt, src, title)
end

---Convert the content of `[[...]]` into an inline (break, image, link, or raw macro)
---@param content string text between the double brackets
---@return trac.Inline
function parsers.inline.make_macro(content)
	if content:lower() == "br" then
		return pandoc.LineBreak()
	end

	local image_args = content:match("^Image%((.*)%)$")
	if image_args ~= nil then
		return parsers.inline.make_image(image_args)
	end

	local target, label = content:match("^([^|%(]+)|(.*)$")
	if target ~= nil and label ~= nil then
		return parsers.inline.make_link(target, utils.trim(label))
	end

	if content:match("^%a[%w_+.-]*:[^%(%)]*$") then
		return parsers.inline.make_link(content, nil)
	end
	return pandoc.RawInline("tracwiki", "[[" .. content .. "]]")
end

---Split `target label` (the target may be a quoted `wiki:"Page Name"`)
---@param content string text between single brackets
---@return string? target
---@return string label empty when absent
function parsers.inline.split_link_content(content)
	local target, label = content:match('^(%a[%w_+.-]*:"[^"]*")%s*(.*)$')
	if target == nil then
		target, label = content:match("^(%S+)%s*(.*)$")
	end
	return target, label or ""
end

---Parse `[[...]]` at `pos`
---@param src string
---@param pos integer
---@return trac.Inline? node
---@return integer? next_pos
function parsers.inline.parse_double_bracket(src, pos)
	local close = src:find("]]", pos + 2, true)
	if close == nil then
		return nil, nil
	end
	return parsers.inline.make_macro(src:sub(pos + 2, close - 1)), close + 2
end

---Parse `[...]` at `pos` (link, or `[=#anchor label]`)
---@param src string
---@param pos integer
---@return trac.Inline? node
---@return integer? next_pos
function parsers.inline.parse_single_bracket(src, pos)
	local close = src:find("]", pos + 1, true)
	if close == nil then
		return nil, nil
	end
	local content = src:sub(pos + 1, close - 1)

	local anchor, anchor_label = content:match("^=#(%S+)%s*(.*)$")
	if anchor ~= nil then
		local inlines = {}
		if anchor_label ~= nil and anchor_label ~= "" then
			inlines = parsers.inline.parse(anchor_label)
		end
		return pandoc.Span(inlines, pandoc.Attr(anchor)), close + 1
	end

	local target, label = parsers.inline.split_link_content(content)
	if target == nil or not parsers.inline.is_link_target(target) then
		return nil, nil
	end
	return parsers.inline.make_link(target, label), close + 1
end

---Parse a bracket construct at `pos`
---@param src string
---@param pos integer
---@return trac.Inline? node
---@return integer? next_pos
function parsers.inline.parse_bracket(src, pos)
	if src:sub(pos, pos + 1) == "[[" then
		return parsers.inline.parse_double_bracket(src, pos)
	end
	return parsers.inline.parse_single_bracket(src, pos)
end

---Move pending plain text into the output as Str/Space/SoftBreak elements
---@param state trac.InlineState
function parsers.inline.flush_text(state)
	if #state.buf == 0 then
		return
	end
	utils.add_text(state.out, table.concat(state.buf))
	state.buf = {}
end

---Append a finished inline element, flushing pending text first
---@param state trac.InlineState
---@param node trac.Inline
function parsers.inline.emit(state, node)
	parsers.inline.flush_text(state)
	state.out[#state.out + 1] = node
end

---Remove sentence punctuation (and an unbalanced `)`) from the end of a bare URL
---@param url string
---@return string
function parsers.inline.trim_url(url)
	local trimmed = url:gsub("[%.,;:!%?'\"]+$", "")
	if not trimmed:find("(", 1, true) then
		trimmed = trimmed:gsub("%)+$", "")
	end
	return trimmed
end

---Inline handler: `!` escapes the next character (or run of the same markup character)
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_escape(state)
	local src, pos = state.src, state.pos
	if src:sub(pos, pos) ~= "!" then
		return false
	end

	local nxt = src:sub(pos + 1, pos + 1)
	if nxt == "" or nxt:match("%s") then
		return false
	end

	if not nxt:match("['_~,{|%*/%^]") then
		state.buf[#state.buf + 1] = nxt
		state.pos = pos + 2
		return true
	end

	local run = src:match("^%" .. nxt .. "+", pos + 1) or nxt
	state.buf[#state.buf + 1] = run
	state.pos = pos + 1 + #run
	return true
end

---Inline handler: `{{{raw text}}}`
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_brace_code(state)
	local src, pos = state.src, state.pos
	if src:sub(pos, pos + 2) ~= "{{{" then
		return false
	end

	local close = src:find("}}}", pos + 3, true)
	if close == nil then
		return false
	end
	parsers.inline.emit(state, pandoc.Code(src:sub(pos + 3, close - 1)))
	state.pos = close + 3
	return true
end

---Inline handler: `` `monospace` ``
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_backtick_code(state)
	local src, pos = state.src, state.pos
	if src:sub(pos, pos) ~= "`" then
		return false
	end

	local close = src:find("`", pos + 1, true)
	if close == nil or close == pos + 1 then
		return false
	end
	parsers.inline.emit(state, pandoc.Code(src:sub(pos + 1, close - 1)))
	state.pos = close + 1
	return true
end

---Inline handler: links, images, macros
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_bracket(state)
	if state.src:sub(state.pos, state.pos) ~= "[" then
		return false
	end

	local node, next_pos = parsers.inline.parse_bracket(state.src, state.pos)
	if node == nil or next_pos == nil then
		return false
	end
	parsers.inline.emit(state, node)
	state.pos = next_pos
	return true
end

---Inline handler: `\\` line break
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_line_break(state)
	if state.src:sub(state.pos, state.pos + 1) ~= "\\\\" then
		return false
	end
	parsers.inline.emit(state, pandoc.LineBreak())
	state.pos = state.pos + 2
	return true
end

---Inline handler: bare `http(s)://` and `ftp://` URLs
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_bare_url(state)
	local src, pos = state.src, state.pos
	local first = src:sub(pos, pos)
	if first ~= "h" and first ~= "f" then
		return false
	end
	if pos > 1 and src:sub(pos - 1, pos - 1):match("%w") then
		return false
	end

	local url = src:match("^https?://[^%s<>]+", pos) or src:match("^ftp://[^%s<>]+", pos)
	if url == nil then
		return false
	end

	url = parsers.inline.trim_url(url)
	parsers.inline.emit(state, pandoc.Link({ pandoc.Str(url) }, url))
	state.pos = pos + #url
	return true
end

---Find the emphasis marker that starts at `pos`
---@param src string
---@param pos integer
---@return trac.Marker?
function parsers.inline.marker_at(src, pos)
	for _, marker in ipairs(parsers.inline.MARKERS) do
		if src:sub(pos, pos + #marker.mark - 1) == marker.mark then
			return marker
		end
	end
	return nil
end

---Read the text between an opening marker at `pos` and its closer
---@param src string
---@param pos integer position of the opening marker
---@param mark string
---@return string? inner nil if the marker does not open a span
---@return integer? close position of the closing marker
function parsers.inline.read_marked(src, pos, mark)
	-- `//` right after `:` is part of a URL, not emphasis
	if mark == "//" and pos > 1 and src:sub(pos - 1, pos - 1) == ":" then
		return nil, nil
	end

	local close = parsers.inline.find_close(src, pos + #mark, mark)
	if close == nil then
		return nil, nil
	end

	local inner = src:sub(pos + #mark, close - 1)
	if inner == "" or inner:match("^%s") or inner:match("%s$") then
		return nil, nil
	end
	return inner, close
end

---Inline handler: bold, italic, underline, and the other paired markers
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.try_markup(state)
	local marker = parsers.inline.marker_at(state.src, state.pos)
	if marker == nil then
		return false
	end

	local inner, close = parsers.inline.read_marked(state.src, state.pos, marker.mark)
	if inner == nil or close == nil then
		-- unmatched marker: keep it as literal text
		state.buf[#state.buf + 1] = marker.mark
		state.pos = state.pos + #marker.mark
		return true
	end

	parsers.inline.emit(state, marker.wrap(parsers.inline.parse(inner)))
	state.pos = close + #marker.mark
	return true
end

---Inline handlers, tried in order; the first one that handles the position wins
---@type (fun(state: trac.InlineState): boolean)[]
parsers.inline.HANDLERS = {
	parsers.inline.try_escape,
	parsers.inline.try_brace_code,
	parsers.inline.try_backtick_code,
	parsers.inline.try_bracket,
	parsers.inline.try_line_break,
	parsers.inline.try_bare_url,
	parsers.inline.try_markup,
}

---Run the handlers at the current position
---@param state trac.InlineState
---@return boolean handled
function parsers.inline.run_handlers(state)
	for _, handler in ipairs(parsers.inline.HANDLERS) do
		if handler(state) then
			return true
		end
	end
	return false
end

---Parse Trac inline markup into pandoc inlines
---@param src string
---@return trac.Inline[]
function parsers.inline.parse(src)
	---@type trac.InlineState
	local state = { src = src, pos = 1, out = {}, buf = {} }

	while state.pos <= #src do
		if not parsers.inline.run_handlers(state) then
			state.buf[#state.buf + 1] = src:sub(state.pos, state.pos)
			state.pos = state.pos + 1
		end
	end

	parsers.inline.flush_text(state)
	return state.out
end

-- ---------------------------------------------------------------------------
-- parsers.code
-- ---------------------------------------------------------------------------

---Processors that mean "just show the text"
---@type table<string, boolean>
local PLAIN_PROCESSORS = { default = true, text = true, plain = true }

---Whether the line opens a `{{{` block
---@param line string
---@return boolean
function parsers.code.is_start(line)
	return line:match("^%s*{{{%s*$") ~= nil or line:match("^%s*{{{#!") ~= nil
end

---Whether the line closes a `{{{` block
---@param line string
---@return boolean
function parsers.code.is_end(line)
	return line:match("^%s*}}}%s*$") ~= nil
end

---Collect the lines of a (possibly nested) `{{{ ... }}}` block
---@param lines string[]
---@param first integer index of the opening line
---@return string[] content lines between the delimiters
---@return integer closing index of the closing line (or #lines + 1 if unterminated)
function parsers.code.scan(lines, first)
	local content = {}
	local depth = 1
	local current = first + 1

	while current <= #lines do
		local line = lines[current]
		if parsers.code.is_end(line) then
			depth = depth - 1
			if depth == 0 then
				break
			end
		elseif parsers.code.is_start(line) then
			depth = depth + 1
		end
		content[#content + 1] = line
		current = current + 1
	end

	return content, current
end

---Remove up to `indent` columns of leading whitespace from every line, in place
---@param lines string[]
---@param indent integer
function parsers.code.dedent(lines, indent)
	for index, line in ipairs(lines) do
		lines[index] = line:sub(math.min(utils.indent_of(line), indent) + 1)
	end
end

---Find the processor name from `{{{#!name` or from a `#!name` first content line
---@param opening string the `{{{` line
---@param content string[] content lines; the `#!name` line is removed if used
---@return string? processor
function parsers.code.detect_processor(opening, content)
	local processor = opening:match("^%s*{{{#!(%S+)")
	if processor ~= nil then
		return processor
	end

	local head = content[1]
	if head == nil then
		return nil
	end

	processor = head:match("^#!(%S+)")
	if processor ~= nil then
		table.remove(content, 1)
	end
	return processor
end

---Turn the content of a `{{{` block into the matching pandoc block
---@param processor string?
---@param content string[]
---@return trac.Block? block nil when the block is dropped (#!comment)
function parsers.code.make_block(processor, content)
	local text = table.concat(content, "\n")

	if processor == nil or PLAIN_PROCESSORS[processor] then
		return pandoc.CodeBlock(text)
	end
	if processor == "comment" then
		return nil
	end
	if processor == "html" then
		return pandoc.RawBlock("html", text)
	end
	if processor == "div" then
		return pandoc.Div(parsers.block.parse(utils.strip_common_indent(content)))
	end
	return pandoc.CodeBlock(text, pandoc.Attr("", { processor }))
end

---Parse the `{{{` block that starts at `lines[first]`
---@param lines string[]
---@param first integer
---@return trac.Block? block
---@return integer next_index
function parsers.code.parse(lines, first)
	local opening = lines[first] or ""
	local content, closing = parsers.code.scan(lines, first)
	parsers.code.dedent(content, utils.indent_of(opening))

	local processor = parsers.code.detect_processor(opening, content)
	return parsers.code.make_block(processor, content), closing + 1
end

-- ---------------------------------------------------------------------------
-- parsers.list
-- ---------------------------------------------------------------------------

---Patterns for numbered items: decimal, roman numeral, single letter
---@type string[]
local ORDERED_PATTERNS = {
	"^(%s*)(%d+)%.%s+(.*)$",
	"^(%s*)([ivxIVX][ivxIVX]?[ivxIVX]?[ivxIVX]?[ivxIVX]?)%.%s+(.*)$",
	"^(%s*)(%a)%.%s+(.*)$",
}

---Create a list item record
---@param indent integer
---@param kind trac.ListKind
---@param text string
---@param extra { marker: string?, term: string? }?
---@return trac.ListItem
function parsers.list.new_item(indent, kind, text, extra)
	local lines = {}
	if text ~= "" then
		lines[1] = text
	end

	return {
		indent = indent,
		kind = kind,
		text = text,
		marker = extra and extra.marker,
		term = extra and extra.term,
		lines = lines,
		blocks = {},
	}
end

---Match ` * item` / ` - item`
---@param line string
---@return trac.ListItem?
function parsers.list.match_bullet(line)
	local indent, text = line:match("^(%s*)[%*%-]%s+(.*)$")
	if indent == nil or text == nil then
		return nil
	end
	return parsers.list.new_item(#indent, "bullet", text)
end

---Match ` 1. item`, ` a. item`, ` iv. item`
---@param line string
---@return trac.ListItem?
function parsers.list.match_ordered(line)
	for _, pattern in ipairs(ORDERED_PATTERNS) do
		local indent, marker, text = line:match(pattern)
		if indent ~= nil and marker ~= nil and text ~= nil then
			return parsers.list.new_item(#indent, "ordered", text, { marker = marker })
		end
	end
	return nil
end

---Match ` term:: definition` (needs leading whitespace)
---@param line string
---@return trac.ListItem?
function parsers.list.match_definition(line)
	local indent, term, text = line:match("^(%s+)(.-)::%s+(.*)$")
	if indent == nil then
		indent, term = line:match("^(%s+)(.-)::$")
		text = ""
	end

	if indent == nil or term == nil or not term:match("%S") then
		return nil
	end
	return parsers.list.new_item(#indent, "def", text or "", { term = utils.trim(term) })
end

---Parse a list-item line, or return nil if the line is not one
---@param line string
---@return trac.ListItem?
function parsers.list.parse_item(line)
	local trimmed = line:gsub("%s+$", "")
	return parsers.list.match_bullet(trimmed)
			or parsers.list.match_ordered(trimmed)
			or parsers.list.match_definition(trimmed)
end

---Work out the start number and pandoc style of an ordered list from its marker
---@param marker string
---@return integer start
---@return string style
function parsers.list.ordered_attrs(marker)
	if marker:match("^%d+$") then
		return tonumber(marker) or 1, "Decimal"
	end
	if marker:match("^[ivx]+$") then
		return 1, "LowerRoman"
	end
	if marker:match("^[IVX]+$") then
		return 1, "UpperRoman"
	end
	if marker:match("^%l$") then
		return 1, "LowerAlpha"
	end
	return 1, "UpperAlpha"
end

---Move an item's pending text lines into a Plain block
---@param item trac.ListItem?
function parsers.list.flush_item_text(item)
	if item == nil or #item.lines == 0 then
		return
	end
	local text = table.concat(item.lines, "\n")
	item.blocks[#item.blocks + 1] = pandoc.Plain(parsers.inline.parse(text))
	item.lines = {}
end

---Try to attach a non-marker line to the current item (continuation text or code block)
---@param item trac.ListItem
---@param lines string[]
---@param index integer
---@return integer? next_index nil if the line does not belong to the item
function parsers.list.continue_item(item, lines, index)
	local line = lines[index]
	if line == nil or utils.indent_of(line) <= item.indent then
		return nil
	end

	if not parsers.code.is_start(line) then
		item.lines[#item.lines + 1] = utils.trim(line)
		return index + 1
	end

	parsers.list.flush_item_text(item)
	local block, next_index = parsers.code.parse(lines, index)
	if block ~= nil then
		item.blocks[#item.blocks + 1] = block
	end
	return next_index
end

---Collect the items of one list; a blank line or an unindented line ends it
---@param lines string[]
---@param first integer
---@return trac.ListItem[] items
---@return integer next_index
function parsers.list.collect_items(lines, first)
	local items = {}
	local current = nil
	local index = first

	while index <= #lines do
		local line = lines[index]
		if utils.is_blank(line) then
			break
		end

		local item = parsers.list.parse_item(line)
		if item ~= nil then
			parsers.list.flush_item_text(current)
			current = item
			items[#items + 1] = item
			index = index + 1
		else
			local next_index = nil
			if current ~= nil then
				next_index = parsers.list.continue_item(current, lines, index)
			end
			if next_index == nil then
				break
			end
			index = next_index
		end
	end

	parsers.list.flush_item_text(current)
	return items, index
end

---Turn a finished group of items into a pandoc list and append it to `blocks`
---@param group trac.ListGroup?
---@param blocks trac.Block[]
function parsers.list.close_group(group, blocks)
	if group == nil then
		return
	end

	if group.kind == "bullet" then
		blocks[#blocks + 1] = pandoc.BulletList(group.entries)
	elseif group.kind == "ordered" then
		local attrs = pandoc.ListAttributes(group.start or 1, group.style or "Decimal", "Period")
		blocks[#blocks + 1] = pandoc.OrderedList(group.entries, attrs)
	else
		blocks[#blocks + 1] = pandoc.DefinitionList(group.entries)
	end
end

---Return the group `item` belongs to: the current one, or a new one (closing the old)
---@param group trac.ListGroup?
---@param item trac.ListItem
---@param blocks trac.Block[]
---@return trac.ListGroup
function parsers.list.group_for(group, item, blocks)
	local start, style = nil, nil
	if item.kind == "ordered" then
		start, style = parsers.list.ordered_attrs(item.marker or "1")
	end

	if group ~= nil and group.kind == item.kind and group.style == style then
		return group
	end

	parsers.list.close_group(group, blocks)
	return { kind = item.kind, entries = {}, start = start, style = style }
end

---Add an item's content to a group
---@param group trac.ListGroup
---@param item trac.ListItem
function parsers.list.add_entry(group, item)
	if #item.blocks == 0 then
		item.blocks[1] = pandoc.Plain({})
	end

	if item.kind == "def" then
		group.entries[#group.entries + 1] = { parsers.inline.parse(item.term or ""), { item.blocks } }
		return
	end
	group.entries[#group.entries + 1] = item.blocks
end

---Build the more deeply indented list starting at `pos` and append it to `target`
---@param items trac.ListItem[]
---@param pos integer
---@param target trac.Block[] blocks of the parent item
---@return integer next_pos
function parsers.list.attach_nested(items, pos, target)
	local nested, next_pos = parsers.list.build(items, pos, items[pos].indent)
	utils.append_all(target, nested)
	return next_pos
end

---Build pandoc lists from `items[pos..]` that sit at indentation `base` or deeper
---@param items trac.ListItem[]
---@param pos integer
---@param base integer
---@return trac.Block[] blocks
---@return integer next_pos
function parsers.list.build(items, pos, base)
	local blocks = {}
	local group = nil
	local parent_blocks = nil -- blocks of the previous item; nested lists attach here

	while pos <= #items do
		local item = items[pos]
		if item.indent < base then
			break
		end

		if item.indent > base and parent_blocks ~= nil then
			pos = parsers.list.attach_nested(items, pos, parent_blocks)
		else
			group = parsers.list.group_for(group, item, blocks)
			parsers.list.add_entry(group, item)
			parent_blocks = item.blocks
			pos = pos + 1
		end
	end

	parsers.list.close_group(group, blocks)
	return blocks, pos
end

-- ---------------------------------------------------------------------------
-- parsers.table
-- ---------------------------------------------------------------------------

---Whether the line is (part of) a table row
---@param line string
---@return boolean
function parsers.table.is_line(line)
	return line:match("^%s*||") ~= nil
end

---Join table lines into logical rows, honouring `\` line continuations
---@param lines string[]
---@param first integer
---@return string[] rows
---@return integer next_index
function parsers.table.collect_rows(lines, first)
	local rows = {}
	local pending = nil -- text of an unfinished (backslash-continued) row
	local index = first

	while index <= #lines do
		local line = lines[index]
		if pending == nil and not parsers.table.is_line(line) then
			break
		end

		if pending ~= nil then
			line = line:gsub("^%s*||", "")
		end

		if line:match("\\%s*$") then
			pending = (pending or "") .. line:gsub("%s*\\%s*$", " ")
		else
			rows[#rows + 1] = (pending or "") .. line
			pending = nil
		end
		index = index + 1
	end

	if pending ~= nil then
		rows[#rows + 1] = pending
	end
	return rows, index
end

---Split a table row into raw cell strings
---@param row string
---@return string[]
function parsers.table.split_cells(row)
	local body = row:match("^%s*||(.*)$") or row
	body = body:gsub("||%s*$", "")

	local cells = {}
	local pos = 1
	while true do
		local sep = body:find("||", pos, true)
		if sep == nil then
			cells[#cells + 1] = body:sub(pos)
			return cells
		end
		cells[#cells + 1] = body:sub(pos, sep - 1)
		pos = sep + 2
	end
end

---Blocks for one cell's text (none for an empty cell)
---@param text string
---@return trac.Block[]
function parsers.table.cell_blocks(text)
	if text == "" then
		return {}
	end
	return { pandoc.Plain(parsers.inline.parse(text)) }
end

---Append `count` empty cells
---@param cells trac.Block[][]
---@param count integer
function parsers.table.append_empty_cells(cells, count)
	for _ = 1, count do
		cells[#cells + 1] = {}
	end
end

---Append one non-empty raw cell; `=text=` marks a header cell
---@param cells trac.Block[][]
---@param raw string
---@return boolean is_header
function parsers.table.append_cell(cells, raw)
	local header_text = raw:match("^=%s*(.-)%s*=$")
	cells[#cells + 1] = parsers.table.cell_blocks(utils.trim(header_text or raw))
	return header_text ~= nil
end

---Parse one row; a zero-length cell is a colspan, which becomes trailing empty cells
---@param row string
---@return trac.Block[][] cells
---@return boolean all_header whether every cell was a header cell
function parsers.table.parse_row(row)
	local cells = {}
	local pending = 0
	local all_header = true

	for _, raw in ipairs(parsers.table.split_cells(row)) do
		if raw == "" then
			pending = pending + 1
		else
			local is_header = parsers.table.append_cell(cells, raw)
			all_header = all_header and is_header
			parsers.table.append_empty_cells(cells, pending)
			pending = 0
		end
	end

	parsers.table.append_empty_cells(cells, pending)
	return cells, all_header
end

---Build a pandoc Table from raw row strings
---@param row_texts string[]
---@return trac.Block
function parsers.table.build(row_texts)
	local header = {}
	local rows = {}
	local width = 0

	for _, row_text in ipairs(row_texts) do
		local cells, all_header = parsers.table.parse_row(row_text)
		width = math.max(width, #cells)

		local is_header_row = #header == 0 and #rows == 0 and all_header and #cells > 0
		if is_header_row then
			header = cells
		else
			rows[#rows + 1] = cells
		end
	end

	local aligns, widths = {}, {}
	for column = 1, width do
		aligns[column] = "AlignDefault"
		widths[column] = 0
	end

	if #header > 0 then
		parsers.table.append_empty_cells(header, width - #header)
	end
	for _, row in ipairs(rows) do
		parsers.table.append_empty_cells(row, width - #row)
	end

	return pandoc.utils.from_simple_table(pandoc.SimpleTable({}, aligns, widths, header, rows))
end

-- ---------------------------------------------------------------------------
-- parsers.block: helpers
-- ---------------------------------------------------------------------------

---Parse `= Heading =` / `== Heading == #anchor`
---@param line string
---@return trac.Heading?
function parsers.block.read_heading(line)
	local marks, rest = line:match("^(=+)%s+(.-)%s*$")
	if marks == nil or rest == nil or #marks > 6 then
		return nil
	end

	local id = rest:match("%s+#([%w%-_:.]+)$")
	if id ~= nil then
		rest = rest:gsub("%s+#[%w%-_:.]+$", "")
	end
	rest = rest:gsub("%s*=+%s*$", "")

	return { level = #marks, text = utils.trim(rest), id = id }
end

---Whether the line is a horizontal rule (`----` or longer)
---@param line string
---@return boolean
function parsers.block.is_rule(line)
	return line:match("^%-%-%-%-+%s*$") ~= nil
end

---Whether the line is indented, non-blank, non-list text (a blockquote line)
---@param line string
---@return boolean
function parsers.block.is_quote_line(line)
	return line:match("^%s+%S") ~= nil and parsers.list.parse_item(line) == nil
end

---Whether a line starts something other than a paragraph continuation
---@param line string
---@return boolean
function parsers.block.starts_block(line)
	return parsers.block.read_heading(line) ~= nil
			or parsers.block.is_rule(line)
			or parsers.code.is_start(line)
			or parsers.table.is_line(line)
			or line:match("^>") ~= nil
			or parsers.list.parse_item(line) ~= nil
			or line:match("^%s+%S") ~= nil
end

-- ---------------------------------------------------------------------------
-- parsers.block: one parser per kind of block, tried in order by `consume`
--
-- Each takes (lines, index, line, blocks): it appends to `blocks` and returns
-- the index of the next unread line, or nil if `line` is not its kind of block.
-- ---------------------------------------------------------------------------

---Blank lines (consumed, no output)
---@param _ any all lines and output blocks (unused)
---@param index integer
---@param line string
---@return integer? next_index
function parsers.block.blank(_, index, line, _)
	if not utils.is_blank(line) then
		return nil
	end
	return index + 1
end

---`{{{ ... }}}` code blocks
---@param lines string[]
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.code(lines, index, line, blocks)
	if not parsers.code.is_start(line) then
		return nil
	end

	local block, next_index = parsers.code.parse(lines, index)
	if block ~= nil then
		blocks[#blocks + 1] = block
	end
	return next_index
end

---`= Heading =`
---@param _ string[] all lines (unused)
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.heading(_, index, line, blocks)
	local heading = parsers.block.read_heading(line)
	if heading == nil then
		return nil
	end

	local attr = pandoc.Attr(heading.id or "")
	blocks[#blocks + 1] = pandoc.Header(heading.level, parsers.inline.parse(heading.text), attr)
	return index + 1
end

---`----` horizontal rule
---@param _ string[] all lines (unused)
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.rule(_, index, line, blocks)
	if not parsers.block.is_rule(line) then
		return nil
	end
	blocks[#blocks + 1] = pandoc.HorizontalRule()
	return index + 1
end

---`||` tables
---@param lines string[]
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.table(lines, index, line, blocks)
	if not parsers.table.is_line(line) then
		return nil
	end

	local rows, next_index = parsers.table.collect_rows(lines, index)
	blocks[#blocks + 1] = parsers.table.build(rows)
	return next_index
end

---`> cited text` lines become a BlockQuote (nested `>` recurse)
---@param lines string[]
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.citation(lines, index, line, blocks)
	if not line:match("^>") then
		return nil
	end

	local inner = {}
	local current = index
	while current <= #lines and lines[current]:match("^>") do
		inner[#inner + 1] = lines[current]:gsub("^>%s?", "")
		current = current + 1
	end

	blocks[#blocks + 1] = pandoc.BlockQuote(parsers.block.parse(inner))
	return current
end

---Bullet, numbered and definition lists
---@param lines string[]
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.list(lines, index, line, blocks)
	if parsers.list.parse_item(line) == nil then
		return nil
	end

	local items, next_index = parsers.list.collect_items(lines, index)
	local pos = 1
	while pos <= #items do
		local built, next_pos = parsers.list.build(items, pos, items[pos].indent)
		utils.append_all(blocks, built)
		pos = math.max(next_pos, pos + 1)
	end
	return next_index
end

---Indented text that is not a list becomes a BlockQuote
---@param lines string[]
---@param index integer
---@param _ string current line (unused)
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.quote(lines, index, _, blocks)
	local inner = {}
	local current = index
	while current <= #lines and parsers.block.is_quote_line(lines[current]) do
		inner[#inner + 1] = lines[current]
		current = current + 1
	end

	if #inner == 0 then
		return nil
	end
	blocks[#blocks + 1] = pandoc.BlockQuote(parsers.block.parse(utils.strip_common_indent(inner)))
	return current
end

---Fallback: consecutive lines up to the next blank line or block start
---@param lines string[]
---@param index integer
---@param line string
---@param blocks trac.Block[]
---@return integer? next_index
function parsers.block.paragraph(lines, index, line, blocks)
	local paragraph = { line }
	local current = index + 1

	while current <= #lines do
		local candidate = lines[current]
		if utils.is_blank(candidate) or parsers.block.starts_block(candidate) then
			break
		end
		paragraph[#paragraph + 1] = candidate
		current = current + 1
	end

	blocks[#blocks + 1] = pandoc.Para(parsers.inline.parse(table.concat(paragraph, "\n")))
	return current
end

---Block parsers in priority order; `paragraph` always matches, so it must stay last
---@type trac.BlockParser[]
parsers.block.PARSERS = {
	parsers.block.blank,
	parsers.block.code,
	parsers.block.heading,
	parsers.block.rule,
	parsers.block.table,
	parsers.block.citation,
	parsers.block.list,
	parsers.block.quote,
	parsers.block.paragraph,
}

---Parse the block starting at `lines[index]`, appending to `blocks`
---@param lines string[]
---@param index integer
---@param blocks trac.Block[]
---@return integer next_index always greater than `index`
function parsers.block.consume(lines, index, blocks)
	local line = lines[index]
	if line == nil then
		return index + 1
	end

	for _, parser in ipairs(parsers.block.PARSERS) do
		local next_index = parser(lines, index, line, blocks)
		if next_index ~= nil then
			return math.max(next_index, index + 1)
		end
	end
	return index + 1
end

---Parse Trac block markup into pandoc blocks
---@param lines string[]
---@return trac.Block[]
function parsers.block.parse(lines)
	local blocks = {}
	local index = 1
	while index <= #lines do
		index = parsers.block.consume(lines, index, blocks)
	end
	return blocks
end

-- ---------------------------------------------------------------------------
-- Entry point
-- ---------------------------------------------------------------------------

---Pandoc custom-reader entry point
---@param input any list of sources; `tostring()` yields the text
---@param _ any reader options (unused)
---@return table pandoc.Pandoc
function Reader(input, _)
	local text = tostring(input)
	return pandoc.Pandoc(parsers.block.parse(utils.split_lines(text)))
end
