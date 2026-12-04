vim9script

import autoload 'dot/markdown_code.vim' as code
import autoload 'dot/markdown_table.vim' as table
import autoload 'dot/markdown_actions.vim' as actions

setlocal wrap linebreak breakindent breakindentopt=list:-1
setlocal conceallevel=2 concealcursor=
setlocal spelllang=en
if !empty(globpath(&runtimepath, 'spell/it.utf-8.spl'))
    setlocal spelllang+=it
endif

nnoremap <silent><buffer> <CR> <ScriptCmd>actions.Enter()<CR>
# Evaluate the expression after any preceding insert keys have been applied.
inoremap <buffer> <CR> <Ignore><Plug>(DotMarkdownInsertEnter)
inoremap <expr><buffer> <Plug>(DotMarkdownInsertEnter) actions.InsertEnter()
b:undo_ftplugin ..= '|silent! nunmap <buffer> <CR>|silent! iunmap <buffer> <CR>'
    .. '|silent! iunmap <buffer> <Plug>(DotMarkdownInsertEnter)'

def SectionLabel(): string
    const heading = getline(v:foldstart)->substitute('^\s*#\+\s\+', '', '')
        ->substitute('\s\+#\+\s*$', '', '')
    const lines = v:foldend - v:foldstart + 1
    return $'▸  {heading} · {lines}'
enddef

def SectionFold(): any
    const level = actions.HeadingLevel(v:lnum)
    return level > 0 ? '>' .. level : '='
enddef

def ClearCodePanels()
    code.Clear()
enddef

def ClearTableAlignment()
    table.Clear()
enddef

if &l:syntax !=# 'OFF' && !get(b:, 'large_file', false)
    setlocal foldexpr=<SID>SectionFold() foldtext=<SID>SectionLabel() foldmethod=expr
    if has('textprop')
        command! -buffer MarkdownTableToggle call table.Toggle()
        augroup DotMarkdownTables
            autocmd! * <buffer>
            autocmd Syntax <buffer> table.Refresh(true)
            autocmd BufEnter,BufWinEnter,WinEnter,CursorMoved,InsertLeave,TextChanged,TextChangedI <buffer> table.Refresh()
            autocmd WinClosed <buffer> table.WindowClosed(str2nr(expand('<amatch>')))
        augroup END
        b:undo_ftplugin ..= '|delcommand -buffer MarkdownTableToggle|call ' .. expand('<SID>') .. 'ClearTableAlignment()'
    endif
    if has('signs')
        if &l:signcolumn ==# 'auto'
            setlocal signcolumn=no
            b:undo_ftplugin ..= '|setlocal signcolumn<'
        endif
        augroup DotMarkdownCodePanels
            autocmd! * <buffer>
            autocmd Syntax <buffer> code.Refresh(true)
            autocmd BufWinEnter,TextChanged,InsertLeave <buffer> code.Refresh()
        augroup END
        b:undo_ftplugin ..= '|call ' .. expand('<SID>') .. 'ClearCodePanels()'
    endif
endif

b:undo_ftplugin ..= '|setlocal wrap< linebreak< breakindent< breakindentopt< conceallevel< concealcursor< spelllang<'
    .. ' foldmethod< foldexpr< foldtext<'
