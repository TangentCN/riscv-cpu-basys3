-- 把 pandoc 生成的浮动 figure 强制为 [H]（当前位置），
-- 避免图片被 LaTeX 浮动到无关章节（例如综合图跑到仿真波形页）。
-- 仅作用于 LaTeX/PDF 输出，HTML 不受影响。

function Figure(fig)
  if not FORMAT:match('latex') then
    return nil
  end
  local body = pandoc.write(pandoc.Pandoc(fig.content), 'latex')
  local caption = pandoc.write(pandoc.Pandoc(fig.caption.long), 'latex')
  caption = caption:gsub('\n', ' ')
  return pandoc.RawBlock('latex',
    '\\begin{figure}[H]\n\\centering\n' .. body ..
    '\\caption{' .. caption .. '}\n\\end{figure}')
end
