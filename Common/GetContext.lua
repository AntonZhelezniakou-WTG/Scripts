-- Converts the HTML and RTF texts of ediProd jobs to GitHub Markdown without the text that ediProd shows struck through.
-- GetContext runs it with "pandoc lua": stdin holds a JSON array of texts, each an HTML text or an object
-- { "format": "rtf", "text": RTF text }, and stdout gets a JSON array of the same length with an object for each:
-- { "markdown": text } or { "error": reason }.
-- The script reads and writes nothing else, and pandoc reads each text in a sandbox, without access to files or the
-- network (pandoc 3.7 and newer). The Markdown is for agents that read it as text, so it is not polished for display.

-- Each opening tag of p, li, or blockquote that strikes its text through gets an empty span with the attribute
-- data-getwi-struck="<tag name>" in front of its content, because pandoc drops the attributes of these elements.
-- GetContext adds the spans before the conversion; pandoc drops the "data-" of the attribute name. The tag name
-- tells a struck list item or quote from one that starts with a struck paragraph.
local struckMark = 'getwi-struck'

-- The format of the text that convert reads: html or rtf.
local currentFormat = 'html'

-- ediProd strikes text through with the style text-decoration-line: line-through; other editors use s, strike, or del,
-- which pandoc reads as Strikeout.
local function is_struck(attr)
	local style = attr and attr.attributes and attr.attributes.style
	return style ~= nil and style:lower():match('text%-decoration[%w%-]*%s*:[^;]*line%-through') ~= nil
end

-- Whether the blocks start with the mark of a struck element with this tag name.
local function starts_with_mark(blocks, tag)
	local first = blocks[1]
	if first == nil or (first.t ~= 'Para' and first.t ~= 'Plain') then return false end
	local inline = first.content[1]
	-- pandoc puts the content of an element with an id in a span, which then comes before the mark.
	while inline ~= nil and inline.t == 'Span' and inline.attributes[struckMark] == nil do inline = inline.content[1] end
	if inline == nil or inline.t ~= 'Span' then return false end
	local mark = inline.attributes[struckMark]
	return mark ~= nil and mark:lower() == tag
end

local function without_marked(items)
	return items:filter(function(item) return not starts_with_mark(item, 'li') end)
end

local function is_space(inline)
	return inline ~= nil and (inline.t == 'Space' or inline.t == 'SoftBreak')
end

-- Struck-out inline text goes. When it held a line break, a line break stays, so that the lines around it do not join;
-- when it starts or ends with a space, a space stays, so that the words around it do not join.
local function remove_struck(el)
	if el.t ~= 'Strikeout' and not is_struck(el.attr) then return nil end
	local lineBreak = false
	el:walk({ LineBreak = function() lineBreak = true end })
	if lineBreak then return pandoc.LineBreak() end
	local content = el.content
	if content ~= nil and (is_space(content[1]) or is_space(content[#content])) then return pandoc.Space() end
	return {}
end

local function is_blank(inline)
	return is_space(inline) or (inline ~= nil and inline.t == 'LineBreak')
end

-- The space or line break that removed text leaves at the start or the end of a paragraph goes.
local function trim_spaces(el)
	while is_blank(el.content[1]) do el.content:remove(1) end
	while is_blank(el.content[#el.content]) do el.content:remove(#el.content) end
	return el
end

-- Bold, italic, or underlined text that holds only spaces and line breaks, as removed text can leave, unwraps:
-- pandoc would write the marks around them.
local function unwrap_blank(el)
	for _, inline in ipairs(el.content) do
		if not is_blank(inline) then return nil end
	end
	return el.content
end

-- Whether a link shows anything: text, or an image.
local function is_visible(inlines)
	if pandoc.utils.stringify(inlines):match('%S') then return true end
	local image = false
	inlines:walk({ Image = function() image = true end })
	return image
end

-- Pass 1: struck-out blocks, list items, quotes, and table rows go, struck-out table cells lose their text, and headings
-- move down two levels, because the description follows "## Description".
local blockPass = {
	-- A div unwraps: pandoc would write one with a style as raw HTML.
	Div = function(el)
		if is_struck(el.attr) then return {} end
		return el.content
	end,
	CodeBlock = function(el) if is_struck(el.attr) then return {} end end,
	Header = function(el)
		if is_struck(el.attr) then return {} end
		el.level = math.min(6, el.level + 2)
		return el
	end,
	BlockQuote = function(el) if starts_with_mark(el.content, 'blockquote') then return {} end end,
	BulletList = function(el)
		el.content = without_marked(el.content)
		return el
	end,
	OrderedList = function(el)
		el.content = without_marked(el.content)
		return el
	end,
	Table = function(el)
		if is_struck(el.attr) then return {} end
		local groups = { el.head.rows, el.foot.rows }
		for _, body in ipairs(el.bodies) do
			table.insert(groups, body.head)
			table.insert(groups, body.body)
		end
		-- With a cell that spans rows, a removed row would move the cells below it to other columns, so a struck row
		-- only loses its text.
		local rowSpans = false
		for _, rows in ipairs(groups) do
			for _, row in ipairs(rows) do
				for _, cell in ipairs(row.cells) do
					if cell.row_span > 1 then rowSpans = true end
				end
			end
		end
		local function clean(rows)
			local kept = pandoc.List{}
			for _, row in ipairs(rows) do
				local struckRow = is_struck(row.attr)
				if not struckRow or rowSpans then
					for _, cell in ipairs(row.cells) do
						if struckRow or is_struck(cell.attr) then cell.contents = pandoc.Blocks{} end
					end
					kept:insert(row)
				end
			end
			return kept
		end
		el.head.rows = clean(el.head.rows)
		for _, body in ipairs(el.bodies) do
			body.head = clean(body.head)
			body.body = clean(body.body)
		end
		el.foot.rows = clean(el.foot.rows)
		return el
	end,
}

-- Pass 2: struck-out paragraphs go. They go after pass 1, which finds the marks of list items and quotes at the start
-- of their first paragraph.
local paragraphPass = {
	Para = function(el) if starts_with_mark({ el }, 'p') then return {} end end,
	Plain = function(el) if starts_with_mark({ el }, 'p') then return {} end end,
}

-- Pass 3: struck-out inline text goes. The other spans unwrap, and links, code, and images lose their attributes,
-- because their styles are noise, and pandoc would write an element with attributes as raw HTML. A link that shows
-- neither text nor an image, which the editor can leave behind, keeps only its line breaks, and an embedded image,
-- which would fill the file with base64 text, becomes its alternative text.
local inlinePass = {
	Strikeout = remove_struck,
	Span = function(el)
		if el.attributes[struckMark] ~= nil then return {} end
		return remove_struck(el) or el.content
	end,
	Link = function(el)
		local removed = remove_struck(el)
		if removed then return removed end
		if not is_visible(el.content) then return el.content end
		el.attr = pandoc.Attr()
		return el
	end,
	Code = function(el)
		local removed = remove_struck(el)
		if removed then return removed end
		el.attr = pandoc.Attr()
		return el
	end,
	Image = function(el)
		local removed = remove_struck(el)
		if removed then return removed end
		-- An image of an RTF text has no address that a reader can open, and pandoc gives it the text "image".
		if currentFormat ~= 'html' then return pandoc.Str('[image]') end
		if el.src:match('^data:') then
			local alt = pandoc.utils.stringify(el.caption)
			return pandoc.Str(alt ~= '' and ('[image: ' .. alt .. ']') or '[image]')
		end
		el.attr = pandoc.Attr()
		return el
	end,
	Strong = unwrap_blank,
	Emph = unwrap_blank,
	Underline = unwrap_blank,
	-- pandoc runs the functions for blocks after those for inline elements.
	Para = trim_spaces,
	Plain = trim_spaces,
	-- A heading whose text was all struck out goes.
	Header = function(el)
		trim_spaces(el)
		if #el.content == 0 then return {} end
		return el
	end,
}

local function convert(text, format)
	currentFormat = format
	-- An empty list of files runs the reader in a sandbox.
	local doc = pandoc.read(text, format, {}, {})
	doc = doc:walk(blockPass)
	doc = doc:walk(paragraphPass)
	doc = doc:walk(inlinePass)
	return pandoc.write(doc, 'gfm', { wrap_text = 'none' })
end

local texts = pandoc.json.decode(io.read('a'), false)
local results = {}
for index, item in ipairs(texts) do
	local format, text = 'html', item
	if type(item) == 'table' then format, text = item.format, item.text end
	local ok, result = pcall(convert, text, format)
	if ok then
		results[index] = { markdown = result }
	else
		results[index] = { error = tostring(result) }
	end
end
io.write(pandoc.json.encode(results))
