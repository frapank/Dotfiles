vim9script

def Fzf(spec: dict<any>)
    fzf#run(fzf#wrap(spec))
enddef

export def Buffers()
    var buffers: list<string>
    for b in getbufinfo({buflisted: 1})
        if b.bufnr != bufnr()
            add(buffers, b.bufnr .. "\t" .. (empty(b.name) ? '[No Name]' : fnamemodify(b.name, ':~:.')))
        endif
    endfor
    Fzf({
        source: buffers,
        options: ['--prompt', 'buffers> ', '--delimiter', "\t", '--with-nth', '2'],
        sink: (line) => execute('buffer ' .. matchstr(line, '^\d\+')),
    })
enddef

# Live grep: rg runs again at every key
const grep_command = "rg --column --line-number --no-heading --color=always --smart-case --glob '!.git/*' -- "
export def Grep()
    Fzf({
        source: grep_command .. "''",
        options: [
            '--prompt', 'rg> ', '--ansi', '--disabled',
            '--delimiter', ':',
            '--bind', 'change:reload:' .. grep_command .. '{q} || true',
            '--preview', 'bat -p --color=always --highlight-line {2} {1} 2>/dev/null || cat {1}',
            '--preview-window', '+{2}-/2',
        ],
        sink: (line) => GrepOpen(line),
    })
enddef

def GrepOpen(line: string)
    var m = matchlist(line, '^\(.\{-}\):\(\d\+\):\(\d\+\):')
    if empty(m)
        return
    endif
    execute 'edit ' .. fnameescape(m[1])
    cursor(str2nr(m[2]), str2nr(m[3]))
enddef
