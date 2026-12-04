vim9script

const list_marker = '\%([-+*]\|\d\{1,9}[.)]\)'
const checkbox_marker = '\[[ xX]\]\%([ \t]\+\|$\)'
const heading_marker = '^ \{0,3}\zs#\{1,6}\ze\%([ \t]\|$\)'

export const TaskPrefix = '^[ \t]*' .. list_marker .. '[ \t]\+'
export const TaskSuffix = '\ze\%([ \t]\|$\)'

const label_pattern = '\[\%([^][\\]\|\\.\|\[[^][\\]*\]\)*\]'
const definition_pattern = '^ \{0,3}\(' .. label_pattern .. '\):[ \t]*'
const title_pattern = '\%("\%([^"\\]\|\\.\)*"\|''\%([^''\\]\|\\.\)*''\|(\%([^()\\]\|\\.\)*)\)'

def LiteralAt(lnum: number, col: number): bool
    for id in synstack(lnum, col)
        const group = synIDattr(id, 'name')
        if group =~# '^\%(markdownCode\|markdownHighlight_\|markdownYamlHead$\|htmlComment\)'
            return true
        endif
    endfor
    return false
enddef

def IsHeadingUnderline(lnum: number): bool
    return getline(lnum) =~# '^\%(=\+\|-\+\)$'
        && synIDattr(synID(lnum, 1, 1), 'name') ==# 'markdownHeadingRule'
enddef

export def HeadingLevel(lnum: number): number
    const text = getline(lnum)
    const marker = matchstr(text, heading_marker)
    if !empty(marker) && !LiteralAt(lnum, match(text, '\S') + 1)
        return strlen(marker)
    elseif text =~# '\S' && IsHeadingUnderline(lnum + 1)
        return getline(lnum + 1)[0] ==# '=' ? 1 : 2
    endif
    return 0
enddef

def Unescape(text: string): string
    return substitute(text, '\\\([[:punct:]]\)', '\1', 'g')
enddef

def LabelKey(label: string): string
    return tolower(substitute(trim(Unescape(label)), '\s\+', ' ', 'g'))
enddef

# Read destinations in angle brackets or with balanced parentheses.
def Destination(text: string, start: number): list<any>
    const first = match(text, '\S', start)
    if first < 0
        return ['', -1]
    endif
    if text[first] ==# '<'
        const [angle, _, end] = matchstrpos(text, '^<\%([^<>\\]\|\\.\)*>', first)
        return empty(angle) ? ['', -1] : [strpart(angle, 1, len(angle) - 2), end]
    endif

    var depth = 0
    var offset = first
    while true
        const [token, pos, end] = matchstrpos(text, '\\.\|[()<>"[:space:]]', offset)
        if pos < 0 || token =~# '^[<>"[:space:]]$' || (token ==# ')' && depth == 0)
            const stop = pos < 0 ? strlen(text) : pos
            return depth == 0 ? [strpart(text, first, stop - first), stop] : ['', -1]
        endif
        if token ==# '('
            depth += 1
        elseif token ==# ')'
            depth -= 1
        endif
        offset = end
    endwhile
    return ['', -1]
enddef

def Definition(label: string): dict<any>
    const key = LabelKey(label)
    for [index, text] in items(getline(1, '$'))
        const fields = matchlist(text, definition_pattern)
        if !empty(fields) && LabelKey(fields[1][1 : -2]) ==# key && !LiteralAt(index + 1, match(text, '\S') + 1)
            const tail = strpart(text, strlen(fields[0]))
            const source = empty(tail) ? getline(index + 2) : tail
            const [target, _] = Destination(source, 0)
            return {lnum: index + 1, target: target}
        endif
    endfor
    return {}
enddef

def BracketLink(text: string, start: number): dict<any>
    const [brackets, _, label_end] = matchstrpos(text, '^' .. label_pattern, start)
    if empty(brackets) || (text =~# definition_pattern && start == match(text, '\S'))
        return {}
    endif
    const label = brackets[1 : -2]
    if text[label_end] ==# '('
        const [target, dest_end] = Destination(text, label_end + 1)
        if dest_end < 0
            return {}
        endif
        const end = matchend(text, '^\%(\s\+' .. title_pattern .. '\)\?\s*)', dest_end)
        return end < 0 ? {} : {end: end, target: target}
    endif
    if label =~# '^\^.'
        return {end: label_end, label: label, footnote: true}
    endif

    const [reference, _, ref_end] = matchstrpos(text, '^' .. label_pattern, label_end)
    return {
        end: empty(reference) ? label_end : ref_end,
        label: empty(reference) || reference ==# '[]' ? label : reference[1 : -2],
        footnote: false,
    }
enddef

def LinkAt(text: string, col: number): dict<any>
    var offset = 0
    while offset <= col
        const [token, start, end] = matchstrpos(text, '\\.\|\[\|<\|\chttps\?://', offset)
        if start < 0 || start > col
            break
        endif
        offset = end
        if token[0] ==# '\' || LiteralAt(line('.'), start + 1)
            continue
        endif
        var link: dict<any>
        if token ==# '['
            link = BracketLink(text, start)
        elseif token ==# '<'
            const uri = matchstr(text, '^<\zs[^<>[:space:]]\+\ze>', start)
            if uri =~? '^\%(https\?://\|mailto:\)'
                link = {end: start + strlen(uri) + 2, target: uri}
            elseif uri =~# '^[^@]\+@[^@]\+\.[^@]\+$'
                link = {end: start + strlen(uri) + 2, target: 'mailto:' .. uri}
            endif
        else
            const [url, _] = Destination(text, start)
            const target = substitute(url, '[.,;:!?]\+$', '', '')
            link = {end: start + strlen(target), target: target}
        endif
        if !empty(link) && col < link.end
            if !has_key(link, 'label')
                return link
            endif
            const definition = Definition(link.label)
            if !empty(definition)
                return link.footnote ? {lnum: definition.lnum} : {target: definition.target}
            endif
        endif
        offset = get(link, 'end', offset)
    endwhile
    return {}
enddef

def PercentDecode(text: string): string
    return substitute(text, '%\(\x\x\)', (m) => printf('%c', str2nr(m[1], 16)), 'g')
enddef

def Jump(lnum: number)
    normal! m'
    cursor(lnum, match(getline(lnum), '\S') + 1)
    normal! zv
enddef

def JumpToAnchor(anchor: string)
    var used: dict<bool> = {}
    for [index, text] in items(getline(1, '$'))
        if HeadingLevel(index + 1) == 0
            continue
        endif
        var heading = substitute(text, '^ \{0,3}#\{1,6}\%([ \t]\+\|$\)', '', '')
            ->substitute('\s\+#\+\s*$', '', '')
        heading = substitute(heading, '\[\([^]]*\)\]([^)]*)', '\1', 'g')
        heading = substitute(heading, '\%(^\|\s\)\zs_\([^_]\+\)_\ze\%(\s\|$\)', '\1', 'g')
        const base = tolower(trim(heading))
            ->substitute('[[:punct:]\t]\&[^_-]', '', 'g')
            ->substitute(' ', '-', 'g')
        var slug = base
        var suffix = 1
        while has_key(used, slug)
            slug = $'{base}-{suffix}'
            suffix += 1
        endwhile
        if slug ==# anchor
            Jump(index + 1)
            return
        endif
        used[slug] = true
    endfor
    echomsg 'Markdown heading not found: #' .. anchor
enddef

def Follow(destination: string)
    const target = Unescape(destination)
    if target =~? '^\%(https\?://\|mailto:\)'
        if executable('xdg-open')
            job_start(['xdg-open', target], {in_io: 'null', out_io: 'null', err_io: 'null'})
        else
            echomsg 'xdg-open is unavailable'
        endif
        return
    endif
    if target =~# '^\a[[:alnum:]+.-]*:'
        echomsg 'Unsupported Markdown link: ' .. target
        return
    endif
    const fragment = stridx(target, '#')
    const file = PercentDecode(fragment >= 0 ? strpart(target, 0, fragment) : target)
    if !empty(file)
        const path = file[0] ==# '/' ? file : expand('%:p:h') .. '/' .. file
        if !filereadable(path)
            echomsg 'Markdown file not found: ' .. file
            return
        endif
        normal! m'
        execute 'edit ' .. fnameescape(path)
    endif
    if fragment >= 0 && fragment + 1 < strlen(target)
        JumpToAnchor(PercentDecode(strpart(target, fragment + 1)))
    endif
enddef

export def Enter()
    if get(b:, 'current_syntax', '') ==# 'markdown'
        const lnum = line('.')
        const text = getline(lnum)
        const col = col('.') - 1
        const folding = &l:foldmethod ==# 'expr'
        if folding && foldclosed(lnum) == lnum && HeadingLevel(lnum) > 0
            normal! zo
            return
        endif
        const [task, start, end] = matchstrpos(text, TaskPrefix .. '\zs\[[ xX]\]' .. TaskSuffix)
        const checkbox = !empty(task) && !LiteralAt(lnum, start + 1)
        const link = checkbox && col >= start && col < end ? {} : LinkAt(text, col)
        if has_key(link, 'lnum')
            Jump(link.lnum)
            return
        elseif has_key(link, 'target')
            Follow(link.target)
            return
        elseif checkbox && &l:modifiable
            const state = task[1] ==# ' ' ? 'x' : ' '
            setline(lnum, strpart(text, 0, start + 1) .. state .. strpart(text, start + 2))
            return
        elseif folding && (HeadingLevel(lnum) > 0 || IsHeadingUnderline(lnum))
            silent! normal! za
            return
        endif
    endif
    execute $'normal! {v:count1}+'
enddef

export def InsertEnter(): string
    if get(b:, 'current_syntax', '') !=# 'markdown' || pumvisible()
        return "\<CR>"
    endif

    const lnum = line('.')
    const text = getline(lnum)
    const item = matchlist(text, '^\([ \t]*\)\(' .. list_marker .. '\)\%([ \t]\+\|$\)')
    if empty(item) || LiteralAt(lnum, strlen(item[1]) + 1) || IsHeadingUnderline(lnum)
        return "\<CR>"
    endif
    const group = synIDattr(synID(lnum, strlen(item[1]) + 1, 1), 'name')
    if group ==# 'markdownRule' || group ==# 'dotMarkdownRule'
        return "\<CR>"
    endif

    const task = matchstr(text, '^' .. checkbox_marker, strlen(item[0]))
    const start = strlen(item[0]) + strlen(task)
    const body = strpart(text, start)
    if empty(trim(body))
        return "\<C-O>0\<C-O>\"_D"
    endif
    const split_at = col('.') - 1
    if split_at <= start || strpart(text, start, split_at - start) !~# '\S'
        return "\<CR>"
    endif

    var marker = item[2]
    if marker =~# '^\d'
        const digits = strlen(marker) - 1
        const number = str2nr(strpart(marker, 0, digits), 10) + 1
        if number > 999999999
            return "\<CR>"
        endif
        marker = printf('%0*d%s', digits, number, marker[-1 :])
    endif
    const indent = substitute(item[1], "\t", "\<C-V>\<Tab>", 'g')
    # Reset Vim's automatic indentation before inserting the exact list prefix.
    return "\<CR>0\<C-D>" .. indent .. marker .. (empty(task) ? ' ' : ' [ ] ')
enddef
