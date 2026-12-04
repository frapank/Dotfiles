vim9script

const padding_type = 'dotMarkdownTablePadding'
const divider_type = 'dotMarkdownTableDividerPadding'
const property_types = [padding_type, divider_type]

const divider_cell = ':\=-\+:\='
export const DividerPattern = ' \{0,3}\%(|[ \t]*\)\?' .. divider_cell
    .. '\%([ \t]*|[ \t]*' .. divider_cell .. '\)*[ \t]*|\=[ \t]*$'
const thematic_break = '\%(\%(- *\)\{3,}\|\%(\* *\)\{3,}\|\%(_ *\)\{3,}\)$'
export const BlockStart = '\%(>\|#\{1,6}\%(\s\|$\)\|[-+*]\s\|\d\{1,9}[.)]\s'
    .. '\|\x60\{3,}\|\~\{3,}\|\[.\{-}\]:\|' .. thematic_break .. '\)'

def Pipes(text: string): list<number>
    const first = match(text, '\S')
    if first < 0 || first > 3 || text =~# '\t'
        return []
    endif
    var pipes: list<number> = []
    var offset = first
    var ticks = 0
    while offset < strlen(text)
        const pattern = ticks == 0 ? '\\.\|`\+\||' : '`\+\||'
        const [token, start, end] = matchstrpos(text, pattern, offset)
        if start < 0
            break
        endif
        offset = end
        if token =~# '^`'
            if strlen(token) == ticks
                ticks = 0
            elseif ticks == 0 && match(text, '`\@<!' .. token .. '`\@!', end) >= 0
                ticks = strlen(token)
            endif
        elseif token ==# '|' && ticks == 0
            add(pipes, start)
        endif
    endwhile
    # Use byte offsets just outside the cells when either edge pipe is omitted.
    const end = match(text, ' *$')
    if empty(pipes) || pipes[0] != first
        insert(pipes, first - 1)
    endif
    if pipes[-1] != end - 1 || len(pipes) == 1
        add(pipes, end)
    endif
    return pipes
enddef

def CellWidth(text: string, lnum: number, col: number): number
    if &l:conceallevel == 0
        return strdisplaywidth(text)
    endif
    var visible = ''
    var previous = -1
    var bytecol = col
    for char in split(text, '\zs')
        const [hidden, replacement, id] = synconcealed(lnum, bytecol)
        if !hidden
            visible ..= char
            previous = -1
        elseif id != previous
            visible ..= replacement
            previous = id
        endif
        bytecol += strlen(char)
    endfor
    return strdisplaywidth(visible)
enddef

def AddPadding(lnum: number, col: number, text: string, type: string = padding_type)
    if !empty(text)
        const after_line = col > strlen(getline(lnum))
        var props: dict<any> = {type: type, text: text}
        if after_line
            props.text_wrap = 'wrap'
        endif
        prop_add(lnum, after_line ? 0 : col, props)
    endif
enddef

def AlignTable(rows: list<dict<any>>)
    const columns = len(rows[0].pipes) - 1
    const first_cell = max(mapnew(rows, (_, row) => row.pipes[0] + 1))
    for column in range(columns)
        var cells: list<dict<any>> = []
        var content_width = 0
        var left_margin = 0
        var right_margin = 0
        for [index, row] in items(rows)
            const start = row.pipes[column] + 1
            const end = row.pipes[column + 1]
            const text = strpart(row.text, start, end - start)
            const visible = CellWidth(text, row.lnum, start + 1)
            const lead = strlen(matchstr(text, '^ *'))
            const trail = min([strlen(matchstr(text, ' *$')), strlen(text) - lead])
            if index != 1
                content_width = max([content_width, visible - lead - trail])
            endif
            left_margin = max([left_margin, lead])
            right_margin = max([right_margin, trail])
            add(cells, {lnum: row.lnum, start: start, end: end, text: text, width: visible, lead: lead, trail: trail})
        endfor
        const width = max([cells[1].width, left_margin + content_width + right_margin])

        const alignment = trim(cells[1].text)
        for [index, cell] in items(cells)
            const extra = width - cell.width
            const prefix = column == 0 ? first_cell - cell.start : 0
            if index == 1
                const dash = match(cell.text, '-')
                const padding = repeat('-', extra)
                if dash == 0
                    AddPadding(cell.lnum, cell.start + 1, repeat(' ', prefix) .. padding, divider_type)
                else
                    AddPadding(cell.lnum, cell.start + 1, repeat(' ', prefix))
                    AddPadding(cell.lnum, cell.start + dash + 1, padding, divider_type)
                endif
            else
                const room = width - left_margin - right_margin - (cell.width - cell.lead - cell.trail)
                var left = left_margin - cell.lead
                if alignment =~# ':$'
                    left += alignment =~# '^:' ? room / 2 : room
                endif
                AddPadding(cell.lnum, cell.start + 1, repeat(' ', prefix + left))
                AddPadding(cell.lnum, cell.end + 1, repeat(' ', extra - left))
            endif
        endfor
    endfor
enddef

def FindTables(): dict<any>
    var tables: list<list<dict<any>>> = []
    var by_line: dict<number> = {}
    const lines = getline(1, '$')
    var index = 0
    while index + 1 < len(lines)
        const divider = lines[index + 1]
        if divider !~# '^' .. DividerPattern
                || synIDattr(synID(index + 2, match(divider, '\S') + 1, 1), 'name') !=# 'dotMarkdownTableDivider'
            index += 1
            continue
        endif
        const header = Pipes(lines[index])
        const separators = Pipes(divider)
        if empty(header) || len(header) != len(separators)
            index += 1
            continue
        endif

        var rows: list<dict<any>> = [
            {lnum: index + 1, text: lines[index], pipes: header},
            {lnum: index + 2, text: divider, pipes: separators},
        ]
        index += 2
        while index < len(lines)
            const text = lines[index]
            const pipes = Pipes(text)
            if len(pipes) != len(header) || text =~# '^ \{0,3}' .. BlockStart
                break
            endif
            add(rows, {lnum: index + 1, text: text, pipes: pipes})
            index += 1
        endwhile
        for row in rows
            by_line[string(row.lnum)] = len(tables)
        endfor
        add(tables, rows)
    endwhile
    return {tables: tables, by_line: by_line}
enddef

export def Refresh(reset: bool = false, closing_window: number = 0)
    if get(b:, 'current_syntax', '') !=# 'markdown' || get(b:, 'dot_markdown_table_disabled', false)
        if exists('b:dot_markdown_table_tick')
            prop_remove({types: property_types, all: true})
            unlet b:dot_markdown_table_tick
        endif
        return
    endif
    if empty(prop_type_get(padding_type, {bufnr: bufnr()}))
        prop_type_add(padding_type, {bufnr: bufnr()})
        prop_type_add(divider_type, {bufnr: bufnr(), highlight: 'dotMarkdownTableDivider'})
    endif

    const structure_changed = reset || get(b:, 'dot_markdown_table_tick', -1) != b:changedtick
    if structure_changed
        b:dot_markdown_tables = FindTables()
        b:dot_markdown_table_tick = b:changedtick
    endif
    const layout = b:dot_markdown_tables
    const windows = win_findbuf(bufnr())->filter((_, win) => win != closing_window)
    const active = len(windows) > 1 ? -1 : get(layout.by_line, string(line('.')), -1)
    const previous = get(b:, 'dot_markdown_table_active', -1)
    if structure_changed || get(b:, 'dot_markdown_table_conceal', -1) != &l:conceallevel
        b:dot_markdown_table_conceal = &l:conceallevel
        prop_remove({types: property_types, all: true})
        for [index, rows] in items(layout.tables)
            if index != active
                AlignTable(rows)
            endif
        endfor
    elseif active != previous
        if previous >= 0
            AlignTable(layout.tables[previous])
        endif
        if active >= 0
            const rows = layout.tables[active]
            prop_remove({types: property_types, all: true}, rows[0].lnum, rows[-1].lnum)
        endif
    endif
    b:dot_markdown_table_active = active
enddef

export def WindowClosed(closing_window: number)
    const windows = win_findbuf(winbufnr(closing_window))->filter((_, win) => win != closing_window)
    if len(windows) == 1
        win_execute(windows[0], $'call {expand("<SID>")}Refresh(false, {closing_window})')
    endif
enddef

export def Toggle()
    b:dot_markdown_table_disabled = !get(b:, 'dot_markdown_table_disabled', false)
    Refresh()
enddef

export def Clear()
    autocmd! DotMarkdownTables * <buffer>
    if !empty(prop_type_get(padding_type, {bufnr: bufnr()}))
        prop_remove({types: property_types, all: true})
        prop_type_delete(padding_type, {bufnr: bufnr()})
        prop_type_delete(divider_type, {bufnr: bufnr()})
    endif
    unlet! b:dot_markdown_table_active b:dot_markdown_table_tick b:dot_markdown_table_conceal b:dot_markdown_tables b:dot_markdown_table_disabled
enddef
