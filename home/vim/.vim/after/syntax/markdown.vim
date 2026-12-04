vim9script

import autoload 'dot/markdown_actions.vim' as actions
import autoload 'dot/markdown_table.vim' as table

const task_prefix = '\%(' .. actions.TaskPrefix .. '\)\@<='
execute $'syntax match dotMarkdownTaskOpen /{task_prefix}\[ \]{actions.TaskSuffix}/ conceal cchar=☐'
execute $'syntax match dotMarkdownTaskDone /{task_prefix}\[[xX]\]{actions.TaskSuffix}/ conceal cchar=☑'

syntax match dotMarkdownBullet /-/ contained containedin=markdownListMarker conceal cchar=•
syntax match dotMarkdownQuote />/ contained containedin=markdownBlockquote conceal cchar=│
syntax match dotMarkdownRule /[-*_]/ contained containedin=markdownRule conceal cchar=─
syntax match dotMarkdownNote /\%(^ \{0,3}>\s*\)\@<=\[!NOTE\]/
syntax match dotMarkdownTip /\%(^ \{0,3}>\s*\)\@<=\[!TIP\]/
syntax match dotMarkdownWarning /\%(^ \{0,3}>\s*\)\@<=\[!\%(WARNING\|CAUTION\|IMPORTANT\)\]/

syntax clear markdownLink
syntax region markdownLink matchgroup=markdownLinkDelimiter start=/(/ skip=/\\./ end=/)/ oneline contained conceal contains=dotMarkdownLinkParentheses
syntax region dotMarkdownLinkParentheses matchgroup=markdownLinkDelimiter start=/(/ skip=/\\./ end=/)/ oneline contained conceal contains=dotMarkdownLinkParentheses
syntax match dotMarkdownFootnoteMarker /\[\^\|]:\|]/ contained containedin=markdownFootnote,markdownFootnoteDefinition

syntax match dotMarkdownTableRow /^ \{0,3}|.*|[ \t]*$/ contains=dotMarkdownTablePipe,@markdownInline
const table_row = ' \{0,3}' .. table.BlockStart .. '\@!\%(|\|\S.*|\).*'
execute $'syntax match dotMarkdownTableRow /^{table_row}$/ contained contains=dotMarkdownTablePipe,@markdownInline nextgroup=dotMarkdownTableRow skipnl'
execute $'syntax match dotMarkdownTableHeader /^{table_row}\ze\n{table.DividerPattern}/ contains=dotMarkdownTablePipe,@markdownInline nextgroup=dotMarkdownTableDivider skipnl'
execute $'syntax match dotMarkdownTableDivider /^{table.DividerPattern}/ contained nextgroup=dotMarkdownTableRow skipnl'
syntax match dotMarkdownTablePipe /\\\@<!|/ contained

const configured_languages = get(g:, 'markdown_fenced_languages', [])
var language_regions: list<dict<string>> = []
if empty(configured_languages)
    const current_syntax = b:current_syntax
    const saved_iskeyword = &l:iskeyword
    const saved_foldmethod = &l:foldmethod
    const language_vars = ['c_minlines', 'is_sh', 'is_bash', 'is_kornshell', 'is_dash', 'is_posix']
    const saved_vars = filter(copy(b:), (key, _) => index(language_vars, key) >= 0)
    unlet b:current_syntax
    syntax include @dotMarkdownC syntax/c.vim
    unlet! b:current_syntax
    syntax include @dotMarkdownShell syntax/sh.vim
    b:current_syntax = current_syntax
    &l:iskeyword = saved_iskeyword
    &l:foldmethod = saved_foldmethod
    for name in language_vars
        if has_key(saved_vars, name)
            b:[name] = saved_vars[name]
        else
            execute 'unlet! b:' .. name
        endif
    endfor

    # C and shell install sync rules for standalone files.
    syntax iskeyword clear
    syntax sync clear
    syntax sync fromstart
    syntax spell toplevel

    language_regions = [
        {name: 'markdownCodeBlock', cluster: '@dotMarkdownC', info: 'c\s*$'},
        {name: 'markdownCodeBlock', cluster: '@dotMarkdownShell', info: '\%(sh\|bash\)\s*$'},
    ]
else
    # Vim's Markdown syntax has already loaded these language clusters.
    for spec in configured_languages
        const alias = matchstr(spec, '^[^=]*')
        const filetype = matchstr(spec, '[^=]*$')
        add(language_regions, {
            name: 'markdownHighlight_' .. matchstr(filetype, '^[^.]*'),
            cluster: '@markdownHighlight_' .. tr(filetype, '.', '_'),
            info: '\%({.\{-}\.\)\=' .. escape(alias, '/') .. '}\=\S\@!.*$',
        })
    endfor
endif

const conceal_ends = has('conceal') && get(g:, 'markdown_syntax_conceal', 1) == 1 ? ' concealends' : ''
for marker in ['`', '\~']
    const opening = '^ \{0,3}\z(' .. marker .. '\{3,}\)[ \t]*'
    const closing = '^ \{0,3}\z1' .. marker .. '*\s*$'
    const region_end = $'end=/{closing}/ keepend{conceal_ends}'
    execute $'syntax region markdownCodeBlock matchgroup=markdownCodeDelimiter start=/{opening}/ {region_end} contains=dotMarkdownFenceLanguage'
    for region in language_regions
        execute $'syntax region {region.name} matchgroup=markdownCodeDelimiter start=/{opening}\ze{region.info}/ {region_end} contains={region.cluster},dotMarkdownFenceLanguage'
    endfor
endfor
syntax match dotMarkdownFenceLanguage /\%(^ \{0,3}\%(`\{3,}\|\~\{3,}\)\s*\%({\.\)\?\)\@<=[[:alnum:]_][[:alnum:]_+.#-]*/ contained
