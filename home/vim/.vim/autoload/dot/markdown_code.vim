vim9script

const code_panel_group = 'DotMarkdownCodePanel'
const fence_pattern = '^ \{0,3}\zs\%(`\{3,}\|\~\{3,}\)'

export def Refresh(reset: bool = false)
    const buffer = bufnr()
    if get(b:, 'current_syntax', '') !=# 'markdown'
        if exists('b:dot_markdown_panel_tick')
            sign_unplace(code_panel_group, {buffer: buffer})
            unlet b:dot_markdown_panel_tick
        endif
        return
    endif
    if !reset && get(b:, 'dot_markdown_panel_tick', -1) == b:changedtick
        return
    endif
    b:dot_markdown_panel_tick = b:changedtick

    var signs: list<dict<any>> = []
    var fence = ''
    var front_matter = getline(1) ==# '---' && get(b:, 'markdown_yaml_head', get(g:, 'markdown_yaml_head', true))
    for [index, text] in items(getline(1, '$'))
        const lnum = index + 1
        if front_matter
            front_matter = lnum == 1 || text !~# '^\%(---\|\.\.\.\)\s*$'
            continue
        endif
        if empty(fence)
            const [marker, start, _] = matchstrpos(text, fence_pattern)
            if empty(marker) || synIDattr(synID(lnum, start + 1, 1), 'name') !=# 'markdownCodeDelimiter'
                continue
            endif
            fence = marker
        elseif text =~# '^ \{0,3}' .. escape(fence[0], '~') .. '\{' .. len(fence) .. ',}\s*$'
            fence = ''
        endif
        add(signs, {buffer: buffer, group: code_panel_group, name: code_panel_group, lnum: lnum, priority: 1})
    endfor
    sign_unplace(code_panel_group, {buffer: buffer})
    if !empty(signs)
        sign_define(code_panel_group, {linehl: 'dotMarkdownCodePanel'})
        sign_placelist(signs)
    endif
enddef

export def Clear()
    autocmd! DotMarkdownCodePanels Syntax,BufWinEnter,TextChanged,InsertLeave <buffer>
    sign_unplace(code_panel_group, {buffer: bufnr()})
    unlet! b:dot_markdown_panel_tick
enddef
