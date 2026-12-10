-- 报告排版修正（通用，不依赖具体报告内容）。
--
-- 1. 图片：没有显式宽高时缩放到文本宽度，避免大图在 PDF 中溢出。
-- 2. 表格：按单元格内容估算列宽，长内容（模块名、testbench 名）拿到更多
--    宽度；同时在长标识符内部插入断行机会，避免 LaTeX 的 p{} 列无法断开
--    单个长单词、直接压到相邻列。
--
-- 只改排版属性，不改 Markdown 源文件；Markdown 里显式写出的图片宽高不会
-- 被覆盖。表格列宽：显式且不等宽的保留；等宽（包括 pandoc 按分隔线自动
-- 推出来的 1/n）会按内容重排。

local is_latex = FORMAT:match 'latex' ~= nil or FORMAT == 'beamer'
local is_html = FORMAT:match 'html' ~= nil

-- 短于这个长度的标识符不值得插入断行点。
local BREAK_MIN_LEN = 10

-- 表格里单个长标识符（tb_xxx、路径、模块名）在 LaTeX 的 p{} 列中不会
-- 自动断行。按 _ / / . - : 切开，在切口处插入零宽断行机会。
local BREAK_CHARS = {
  ['_'] = true, ['/'] = true, ['.'] = true, ['-'] = true, [':'] = true,
}

local function break_marker()
  if is_latex then
    return pandoc.RawInline('latex', '\\allowbreak{}')
  elseif is_html then
    return pandoc.RawInline('html', '<wbr>')
  end
  return nil
end

local function split_token(text)
  local pieces = {}
  local start = 1
  for i = 1, #text do
    local c = text:sub(i, i)
    if BREAK_CHARS[c] and i < #text then
      pieces[#pieces + 1] = text:sub(start, i)
      start = i + 1
    end
  end
  pieces[#pieces + 1] = text:sub(start)
  return pieces
end

local function escape_html(text)
  text = text:gsub('&', '&amp;')
  text = text:gsub('<', '&lt;')
  text = text:gsub('>', '&gt;')
  return text
end

-- 带 id/class 的 Code 不拆分：拆了会产生重复 id，也会破坏样式语义。
local function attr_is_default(attr)
  if attr == nil then
    return true
  end
  local id = attr.identifier
  local classes = attr.classes
  local attrs = attr.attributes
  if id ~= nil and id ~= '' then
    return false
  end
  if classes ~= nil and #classes > 0 then
    return false
  end
  if attrs ~= nil then
    for _ in pairs(attrs) do
      return false
    end
  end
  return true
end

-- 把一行 inline 内容里过长的 Str / Code 替换为“碎片 + 零宽断行点”。
-- HTML 的 Code 必须保持单个 <code>（主题 CSS 会给每个 code 加背景和圆角），
-- 因此改为一个 RawInline，把 <wbr> 放进 <code> 内部。
local function add_breaks(inlines)
  local marker = break_marker()
  if not marker then
    return inlines
  end

  local out = {}
  for _, il in ipairs(inlines) do
    local is_code = il.t == 'Code'
    local is_str = il.t == 'Str'
    local text = (is_code or is_str) and il.text or nil

    if text and #text >= BREAK_MIN_LEN then
      local pieces = split_token(text)
      if #pieces > 1 then
        if is_code and not attr_is_default(il.attr) then
          out[#out + 1] = il
        elseif is_code and is_html then
          local parts = {}
          for i, piece in ipairs(pieces) do
            parts[#parts + 1] = escape_html(piece)
            if i < #pieces then
              parts[#parts + 1] = '<wbr>'
            end
          end
          out[#out + 1] = pandoc.RawInline('html', '<code>' .. table.concat(parts) .. '</code>')
        else
          for i, piece in ipairs(pieces) do
            if piece ~= '' then
              if is_code then
                out[#out + 1] = pandoc.Code(piece, il.attr)
              else
                out[#out + 1] = pandoc.Str(piece)
              end
            end
            if i < #pieces then
              out[#out + 1] = marker
            end
          end
        end
      else
        out[#out + 1] = il
      end
    else
      out[#out + 1] = il
    end
  end
  return out
end

-- 估算一段 inline 内容的显示宽度：CJK 记 2，其余记 1（约为 0.5em/1em）。
local function display_units(text)
  local units = 0
  for _, code in utf8.codes(text) do
    if code >= 0x2E80 then
      units = units + 2
    else
      units = units + 1
    end
  end
  return units
end

local function inlines_units(inlines)
  local units = 0
  for _, il in ipairs(inlines) do
    if il.t == 'Str' or il.t == 'Code' or il.t == 'Math' then
      units = units + display_units(il.text)
    elseif il.t == 'Space' or il.t == 'SoftBreak' or il.t == 'LineBreak' then
      units = units + 1
    elseif il.t == 'Emph' or il.t == 'Strong' or il.t == 'Strikeout'
        or il.t == 'Superscript' or il.t == 'Subscript' or il.t == 'SmallCaps' then
      units = units + inlines_units(il.content)
    elseif il.t == 'Link' or il.t == 'Span' then
      units = units + inlines_units(il.content)
    end
  end
  return units
end

local function block_units(block)
  local content = block.content
  if not content then
    return 0
  end
  local best = 0
  -- 多段单元格取最长的一段；行内换行按断开处理。
  local current = 0
  for _, il in ipairs(content) do
    if il.t == 'LineBreak' then
      if current > best then best = current end
      current = 0
    elseif il.t == 'Str' or il.t == 'Code' or il.t == 'Math' then
      current = current + display_units(il.text)
    elseif il.t == 'Space' or il.t == 'SoftBreak' then
      current = current + 1
    elseif il.t == 'Emph' or il.t == 'Strong' or il.t == 'Strikeout'
        or il.t == 'Superscript' or il.t == 'Subscript' or il.t == 'SmallCaps'
        or il.t == 'Link' or il.t == 'Span' then
      current = current + inlines_units(il.content)
    end
  end
  if current > best then best = current end
  return best
end

local function cell_units(cell)
  local best = 0
  for _, block in ipairs(cell.contents or {}) do
    local units = block_units(block)
    if units > best then best = units end
  end
  return best
end

local function scan_rows(rows, units, n)
  for _, row in ipairs(rows) do
    for i, cell in ipairs(row.cells) do
      if i <= n then
        local u = cell_units(cell)
        if u > units[i] then units[i] = u end
      end
    end
  end
end

local function rows_have_spans(rows)
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      if (cell.col_span ~= nil and cell.col_span ~= 1)
          or (cell.row_span ~= nil and cell.row_span ~= 1) then
        return true
      end
    end
  end
  return false
end

local function table_has_spans(tbl)
  if rows_have_spans(tbl.head.rows) then
    return true
  end
  for _, body in ipairs(tbl.bodies) do
    if rows_have_spans(body.head) or rows_have_spans(body.body) then
      return true
    end
  end
  if tbl.foot and rows_have_spans(tbl.foot.rows) then
    return true
  end
  return false
end

-- 列宽按“内容显示宽度 + 列间距”分配：
--   score = 0.19cm/单位 × clamp(内容宽度, 7, 26) + 0.6cm（列间距与安全余量）
-- 7 的下限保证“层次/结果”这类两字表头不被挤成两行，26 的上限避免
-- 某一列（如“重点”）独占表格。
local function set_column_widths(tbl)
  local n = #tbl.colspecs
  if n == 0 then
    return
  end

  -- 单列的显式宽度保留，不做无意义的重算。
  if n == 1 and tbl.colspecs[1][2] ~= nil then
    return
  end

  -- 有跨行/跨列单元格时列索引与 colspecs 对不上，直接保留原宽度，
  -- 避免把宽度分到错误的列。
  if table_has_spans(tbl) then
    return
  end

  -- 显式且不等宽的列宽优先，不覆盖。pandoc 对超宽的 pipe table 会按
  -- 分隔线的短横长度自动推出一组等宽值（通常正好 1/n），那不是用户的
  -- 排版意图，仍然按内容重新分配。
  local explicit = false
  local firstWidth = tbl.colspecs[1][2]
  if type(firstWidth) ~= 'number' and firstWidth ~= nil then
    -- 旧版 pandoc 用 ColWidthDefault 对象表示“未指定”，也按未指定处理。
    explicit = false
  elseif firstWidth ~= nil then
    for i = 2, n do
      local w = tbl.colspecs[i][2]
      if type(w) ~= 'number' or math.abs(w - firstWidth) > 1e-6 then
        explicit = true
        break
      end
    end
  end
  if explicit then
    return
  end

  local units = {}
  for i = 1, n do units[i] = 0 end
  scan_rows(tbl.head.rows, units, n)
  for _, body in ipairs(tbl.bodies) do
    scan_rows(body.head, units, n)
    scan_rows(body.body, units, n)
  end
  if tbl.foot then
    scan_rows(tbl.foot.rows, units, n)
  end

  local scores = {}
  local total = 0
  for i = 1, n do
    local u = math.max(7, math.min(units[i], 26))
    local score = 0.19 * u + 0.6
    scores[i] = score
    total = total + score
  end
  if total <= 0 then
    return
  end
  for i = 1, n do
    tbl.colspecs[i][2] = scores[i] / total
  end
end

-- 表格单元格里的长标识符：插入断行点，防止压住相邻列。
local function make_cell_breakable(cell)
  for _, block in ipairs(cell.contents or {}) do
    if block.t == 'Plain' or block.t == 'Para' then
      block.content = add_breaks(block.content)
    end
  end
end

function Image(img)
  if img.attributes["width"] == nil and img.attributes["height"] == nil then
    img.attributes["width"] = "100%"
  end
  return img
end

local function process_rows(rows)
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      make_cell_breakable(cell)
    end
  end
end

function Table(tbl)
  set_column_widths(tbl)
  process_rows(tbl.head.rows)
  for _, body in ipairs(tbl.bodies) do
    process_rows(body.head)
    process_rows(body.body)
  end
  if tbl.foot then
    process_rows(tbl.foot.rows)
  end
  return tbl
end
