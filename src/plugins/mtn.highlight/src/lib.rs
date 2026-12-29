//! Syntax highlighting for the viewer and the editor on top of syntect (Sublime syntaxes).
//!
//! The host asks for one line at a time together with the parser state at the start of the line
//! (0 = start of the file) and gets back the colored spans and the state at the end of the
//! line, so block comments and multi-line strings carry over. A state is a small integer that
//! names a parser snapshot kept here; the same snapshot always has the same number while the
//! table lasts, so equal states compare equal on the host side.

use std::collections::{HashMap, HashSet};

use syntect::parsing::{ParseState, Scope, ScopeStack, SyntaxSet};

#[link(wasm_import_module = "mtn_host")]
extern "C" {
    fn register_highlighter_state(
        ext_ptr: i32,
        ext_len: i32,
        export_ptr: i32,
        export_len: i32,
        lang: i32,
    ) -> i32;
}

const ABI_VERSION: i64 = 1;
const SPAN_BYTES: usize = 12;
const MAX_STATES: usize = 2048;

const COMMENT: u8 = 1;
const STRING: u8 = 2;
const NUMBER: u8 = 3;
const KEYWORD: u8 = 4;
const TYPE: u8 = 5;
const FUNCTION: u8 = 6;
const OPERATOR: u8 = 7;
const PREPROCESSOR: u8 = 8;
const CONSTANT: u8 = 9;
const KEY: u8 = 10;
const ERROR: u8 = 11;

/// Extensions read as plain text, colored by `plain_line` instead of a syntax.
const PLAIN_EXTENSIONS: &str = "txt;log;text;nfo";

static mut SCRATCH: [u8; 32768] = [0; 32768];

struct Entry {
    lang: usize,
    parse: ParseState,
    stack: ScopeStack,
}

struct Engine {
    set: SyntaxSet,
    fresh: Vec<Option<ParseState>>,
    states: Vec<Entry>,
    generation: u32,
    classes: HashMap<Scope, Option<u8>>,
    mapping_keys: HashMap<Scope, bool>,
}

static mut ENGINE: Option<Engine> = None;

fn engine() -> &'static mut Engine {
    unsafe {
        let slot = &mut *std::ptr::addr_of_mut!(ENGINE);
        slot.get_or_insert_with(|| {
            let set = SyntaxSet::load_defaults_newlines();
            let n = set.syntaxes().len();
            Engine {
                set,
                fresh: (0..n).map(|_| None).collect(),
                states: Vec::new(),
                generation: 1,
                classes: HashMap::new(),
                mapping_keys: HashMap::new(),
            }
        })
    }
}

/// The class of the text a scope names, `None` when the scope says nothing about color.
fn classify(name: &str) -> Option<u8> {
    let starts = |p: &str| name.starts_with(p);
    if starts("comment") {
        return Some(COMMENT);
    }
    if starts("string") || starts("markup.raw") {
        return Some(STRING);
    }
    if starts("constant.numeric") {
        return Some(NUMBER);
    }
    if starts("constant") || starts("support.constant") {
        return Some(CONSTANT);
    }
    if starts("keyword.operator") {
        return Some(OPERATOR);
    }
    if starts("meta.preprocessor")
        || starts("keyword.control.import")
        || starts("keyword.control.directive")
        || starts("keyword.other.preprocessor")
        || starts("punctuation.definition.directive")
    {
        return Some(PREPROCESSOR);
    }
    if starts("storage.type") {
        const DECL: [&str; 13] = [
            "function", "class", "struct", "enum", "interface", "trait", "impl", "namespace",
            "module", "let", "var", "const", "def",
        ];
        return Some(if DECL.iter().any(|d| name.contains(d)) { KEYWORD } else { TYPE });
    }
    if starts("storage") || starts("keyword") {
        return Some(KEYWORD);
    }
    if starts("entity.name.function") || starts("support.function") || starts("variable.function") {
        return Some(FUNCTION);
    }
    if starts("entity.name.type")
        || starts("entity.name.class")
        || starts("entity.name.struct")
        || starts("entity.name.enum")
        || starts("entity.name.trait")
        || starts("entity.name.namespace")
        || starts("entity.other.inherited-class")
        || starts("support.type")
        || starts("support.class")
    {
        return Some(TYPE);
    }
    if starts("entity.name.tag") || starts("markup.heading") {
        return Some(KEYWORD);
    }
    if starts("entity.other.attribute-name") || starts("support.type.property-name") {
        return Some(KEY);
    }
    if starts("invalid") {
        return Some(ERROR);
    }
    None
}

/// The class of the innermost scope of the stack that has one, 0 for plain text.
fn class_of(eng: &mut Engine, stack: &ScopeStack) -> u8 {
    let scopes = stack.as_slice();
    let mut found = 0u8;
    for scope in scopes.iter().rev() {
        let cls = *eng
            .classes
            .entry(*scope)
            .or_insert_with(|| classify(&scope.build_string()));
        if let Some(c) = cls {
            found = c;
            break;
        }
    }
    // A quoted key of a mapping (JSON) is a key, not a string.
    if found == STRING {
        for scope in scopes.iter() {
            let is_key = *eng.mapping_keys.entry(*scope).or_insert_with(|| {
                let name = scope.build_string();
                name.starts_with("meta.mapping.key") || name.starts_with("meta.property-name")
            });
            if is_key {
                return KEY;
            }
        }
    }
    found
}

fn state_id(generation: u32, index: usize) -> i32 {
    (((generation & 0x7fff) << 16) | (index as u32 + 1)) as i32
}

fn intern(eng: &mut Engine, lang: usize, parse: ParseState, stack: ScopeStack) -> i32 {
    if stack.is_empty() {
        let fresh = eng.fresh[lang]
            .get_or_insert_with(|| ParseState::new(&eng.set.syntaxes()[lang]));
        if *fresh == parse {
            return 0;
        }
    }
    for (i, e) in eng.states.iter().enumerate() {
        if e.lang == lang && e.stack == stack && e.parse == parse {
            return state_id(eng.generation, i);
        }
    }
    if eng.states.len() >= MAX_STATES {
        eng.states.clear();
        eng.generation += 1;
    }
    eng.states.push(Entry { lang, parse, stack });
    state_id(eng.generation, eng.states.len() - 1)
}

fn push_span(spans: &mut Vec<(usize, usize, u8)>, visible: usize, from: usize, to: usize, cls: u8) {
    let to = to.min(visible);
    if cls == 0 || to <= from {
        return;
    }
    if let Some(last) = spans.last_mut() {
        if last.2 == cls && last.0 + last.1 == from {
            last.1 += to - from;
            return;
        }
    }
    spans.push((from, to - from, cls));
}

/// Colors one line. Layout of the output buffer: the state at the end of the line (i32), then
/// up to `out_cap` spans of three i32 (start byte, byte length, class). Returns the number of
/// spans, or -1 when `state_in` is not a state this module knows (the host then starts over).
#[no_mangle]
pub extern "C" fn hl_line(
    line_ptr: i32,
    line_len: i32,
    lang: i32,
    state_in: i32,
    out_ptr: i32,
    out_cap: i32,
) -> i32 {
    let eng = engine();
    let lang = lang as usize;
    let syntax_count = eng.set.syntaxes().len();
    if lang == syntax_count {
        let bytes = unsafe {
            std::slice::from_raw_parts(line_ptr as usize as *const u8, line_len as usize)
        };
        let spans = plain_line(&String::from_utf8_lossy(bytes));
        return write_out(out_ptr, out_cap, 0, &spans);
    }
    if lang == syntax_count + 1 {
        let bytes = unsafe {
            std::slice::from_raw_parts(line_ptr as usize as *const u8, line_len as usize)
        };
        let (state_out, spans) = markdown_line(&String::from_utf8_lossy(bytes), state_in);
        return write_out(out_ptr, out_cap, state_out, &spans);
    }
    if lang > syntax_count + 1 {
        return -1;
    }
    let (mut parse, mut stack) = if state_in == 0 {
        let fresh = eng.fresh[lang]
            .get_or_insert_with(|| ParseState::new(&eng.set.syntaxes()[lang]));
        (fresh.clone(), ScopeStack::new())
    } else {
        let idx = (state_in as u32 & 0xffff) as usize;
        let gen = (state_in as u32 >> 16) & 0x7fff;
        if gen != (eng.generation & 0x7fff) || idx == 0 || idx > eng.states.len() {
            return -1;
        }
        let e = &eng.states[idx - 1];
        if e.lang != lang {
            return -1;
        }
        (e.parse.clone(), e.stack.clone())
    };

    let bytes =
        unsafe { std::slice::from_raw_parts(line_ptr as usize as *const u8, line_len as usize) };
    let mut text = String::from_utf8_lossy(bytes).into_owned();
    let visible = text.len();
    text.push('\n');

    let ops = match parse.parse_line(&text, &eng.set) {
        Ok(ops) => ops,
        Err(_) => return write_out(out_ptr, out_cap, state_in, &[]),
    };
    let mut spans: Vec<(usize, usize, u8)> = Vec::new();
    let mut prev = 0usize;
    for (pos, op) in ops {
        if pos > prev {
            let cls = class_of(eng, &stack);
            push_span(&mut spans, visible, prev, pos, cls);
        }
        prev = pos;
        if stack.apply(&op).is_err() {
            break;
        }
    }
    if prev < visible {
        let cls = class_of(eng, &stack);
        push_span(&mut spans, visible, prev, visible, cls);
    }

    let state_out = intern(eng, lang, parse, stack);
    write_out(out_ptr, out_cap, state_out, &spans)
}

/// Fast stateful Markdown lexer: avoids syntect's heavy regex-fancy Markdown grammar
/// while coloring headings, fences, math blocks, HTML comments, quotes, lists, tables,
/// inline code, links, emphasis and URLs in linear time.
const MD_NORMAL: i32 = 0;
const MD_FENCE_TICK: i32 = 1;
const MD_FENCE_TILDE: i32 = 2;
const MD_MATH_BLOCK: i32 = 3;
const MD_HTML_COMMENT: i32 = 4;

fn is_md_fence_close(trimmed: &str, ch: u8) -> bool {
    let b = trimmed.as_bytes();
    let mut n = 0usize;
    while n < b.len() && b[n] == ch {
        n += 1;
    }
    n >= 3 && b[n..].iter().all(|&x| x == b' ' || x == b'\t')
}

fn is_md_thematic_break(trimmed: &str) -> bool {
    let b = trimmed.as_bytes();
    if b.is_empty() {
        return false;
    }
    let ch = b[0];
    if !matches!(ch, b'-' | b'*' | b'_') {
        return false;
    }
    let mut count = 0usize;
    for &x in b {
        if x == ch {
            count += 1;
        } else if x != b' ' && x != b'\t' {
            return false;
        }
    }
    count >= 3
}

fn scan_md_inline(line: &str, start: usize, spans: &mut Vec<(usize, usize, u8)>) -> i32 {
    let bytes = line.as_bytes();
    let n = bytes.len();
    let mut i = start;
    while i < n {
        let rest = &line[i..];
        // HTML comment
        if rest.starts_with("<!--") {
            if let Some(end) = rest[4..].find("-->") {
                let to = i + 4 + end + 3;
                push_span(spans, n, i, to, COMMENT);
                i = to;
                continue;
            } else {
                push_span(spans, n, i, n, COMMENT);
                return MD_HTML_COMMENT;
            }
        }
        let b = bytes[i];
        // Inline code: `...` or ``...``
        if b == b'`' {
            let mut ticks = 0usize;
            while i + ticks < n && bytes[i + ticks] == b'`' {
                ticks += 1;
            }
            let pat = &line[i..i + ticks];
            if let Some(rel) = line[i + ticks..].find(pat) {
                let to = i + ticks + rel + ticks;
                push_span(spans, n, i, to, STRING);
                i = to;
                continue;
            }
            push_span(spans, n, i, i + ticks, OPERATOR);
            i += ticks;
            continue;
        }
        // Wikilink [[...]]
        if rest.starts_with("[[") {
            if let Some(rel) = rest[2..].find("]]") {
                push_span(spans, n, i, i + 2, OPERATOR);
                push_span(spans, n, i + 2, i + 2 + rel, CONSTANT);
                push_span(spans, n, i + 2 + rel, i + 4 + rel, OPERATOR);
                i += 4 + rel;
                continue;
            }
        }
        // Image or link: ![text](url) or [text](url)
        if b == b'[' || (b == b'!' && i + 1 < n && bytes[i + 1] == b'[') {
            let lb = if b == b'!' { i + 1 } else { i };
            if let Some(rb_rel) = line[lb + 1..].find(']') {
                let rb = lb + 1 + rb_rel;
                if rb + 1 < n && bytes[rb + 1] == b'(' {
                    if let Some(rp_rel) = line[rb + 2..].find(')') {
                        let rp = rb + 2 + rp_rel;
                        push_span(spans, n, i, lb + 1, OPERATOR);
                        push_span(spans, n, lb + 1, rb, FUNCTION);
                        push_span(spans, n, rb, rb + 2, OPERATOR);
                        push_span(spans, n, rb + 2, rp, CONSTANT);
                        push_span(spans, n, rp, rp + 1, OPERATOR);
                        i = rp + 1;
                        continue;
                    }
                }
            }
        }
        // Bare URLs
        let at_word = i == 0 || !bytes[i - 1].is_ascii_alphanumeric();
        if at_word
            && (rest.starts_with("http://")
                || rest.starts_with("https://")
                || rest.starts_with("ftp://")
                || rest.starts_with("www."))
        {
            let len = rest
                .find(|ch: char| ch.is_whitespace() || matches!(ch, '<' | '>' | '"' | '\'' | ')'))
                .unwrap_or(rest.len());
            let trimmed = rest[..len].trim_end_matches(|ch| matches!(ch, '.' | ',' | ';' | ':' | '!' | '?'));
            let step = trimmed.len().max(1);
            push_span(spans, n, i, i + step, CONSTANT);
            i += step;
            continue;
        }
        // Bold spans (double asterisk or double underscore)
        if rest.starts_with("**") || rest.starts_with("__") {
            let delim = &line[i..i + 2];
            if let Some(rel) = line[i + 2..].find(delim) {
                if rel > 0 {
                    let to = i + 4 + rel;
                    push_span(spans, n, i, to, TYPE);
                    i = to;
                    continue;
                }
            }
        }
        // Inline math $...$
        if b == b'$' && i + 1 < n && bytes[i + 1] != b' ' && bytes[i + 1] != b'$' {
            if let Some(rel) = line[i + 1..].find('$') {
                if rel > 0 && bytes[i + rel] != b' ' {
                    let to = i + 2 + rel;
                    push_span(spans, n, i, to, CONSTANT);
                    i = to;
                    continue;
                }
            }
        }
        // Table column separator
        if b == b'|' {
            push_span(spans, n, i, i + 1, OPERATOR);
            i += 1;
            continue;
        }
        // Simple HTML tag <tag ...> or </tag>
        if b == b'<' && i + 1 < n && (bytes[i + 1].is_ascii_alphabetic() || bytes[i + 1] == b'/') {
            if let Some(gt_rel) = line[i + 1..].find('>') {
                let to = i + 2 + gt_rel;
                push_span(spans, n, i, to, KEYWORD);
                i = to;
                continue;
            }
        }
        // Advance one UTF-8 character safely.
        let ch_len = rest.chars().next().map(|c| c.len_utf8()).unwrap_or(1);
        i += ch_len;
    }
    MD_NORMAL
}

fn markdown_line(line: &str, state_in: i32) -> (i32, Vec<(usize, usize, u8)>) {
    let n = line.len();
    let mut spans: Vec<(usize, usize, u8)> = Vec::new();
    if n == 0 {
        return (state_in, spans);
    }
    let bytes = line.as_bytes();
    let mut indent = 0usize;
    while indent < n && (bytes[indent] == b' ' || bytes[indent] == b'\t') {
        indent += 1;
    }
    let trimmed = &line[indent..];

    match state_in {
        MD_FENCE_TICK => {
            if indent <= 3 && is_md_fence_close(trimmed, b'`') {
                push_span(&mut spans, n, indent, n, PREPROCESSOR);
                return (MD_NORMAL, spans);
            }
            push_span(&mut spans, n, 0, n, STRING);
            return (MD_FENCE_TICK, spans);
        }
        MD_FENCE_TILDE => {
            if indent <= 3 && is_md_fence_close(trimmed, b'~') {
                push_span(&mut spans, n, indent, n, PREPROCESSOR);
                return (MD_NORMAL, spans);
            }
            push_span(&mut spans, n, 0, n, STRING);
            return (MD_FENCE_TILDE, spans);
        }
        MD_MATH_BLOCK => {
            push_span(&mut spans, n, 0, n, CONSTANT);
            if trimmed.contains("$$") {
                return (MD_NORMAL, spans);
            }
            return (MD_MATH_BLOCK, spans);
        }
        MD_HTML_COMMENT => {
            if let Some(end) = line.find("-->") {
                let to = end + 3;
                push_span(&mut spans, n, 0, to, COMMENT);
                let out = scan_md_inline(line, to, &mut spans);
                return (out, spans);
            }
            push_span(&mut spans, n, 0, n, COMMENT);
            return (MD_HTML_COMMENT, spans);
        }
        _ => {}
    }

    // Opening fenced code block
    if indent <= 3 && trimmed.starts_with("```") {
        push_span(&mut spans, n, indent, n, PREPROCESSOR);
        return (MD_FENCE_TICK, spans);
    }
    if indent <= 3 && trimmed.starts_with("~~~") {
        push_span(&mut spans, n, indent, n, PREPROCESSOR);
        return (MD_FENCE_TILDE, spans);
    }
    // Display math block $$
    if trimmed.starts_with("$$") {
        push_span(&mut spans, n, indent, n, CONSTANT);
        if trimmed[2..].contains("$$") {
            return (MD_NORMAL, spans);
        }
        return (MD_MATH_BLOCK, spans);
    }
    // ATX heading: # .. ######
    if indent <= 3 && trimmed.starts_with('#') {
        let mut hashes = 0usize;
        while hashes < trimmed.len() && hashes < 6 && trimmed.as_bytes()[hashes] == b'#' {
            hashes += 1;
        }
        if hashes == trimmed.len()
            || matches!(trimmed.as_bytes()[hashes], b' ' | b'\t')
        {
            push_span(&mut spans, n, indent, n, KEYWORD);
            return (MD_NORMAL, spans);
        }
    }
    // Thematic break: --- / *** / ___
    if indent <= 3 && is_md_thematic_break(trimmed) {
        push_span(&mut spans, n, indent, n, OPERATOR);
        return (MD_NORMAL, spans);
    }
    // Blockquote: > ...
    if trimmed.starts_with('>') {
        let mut pos = indent;
        while pos < n && matches!(bytes[pos], b'>' | b' ' | b'\t') {
            pos += 1;
        }
        push_span(&mut spans, n, indent, pos, OPERATOR);
        push_span(&mut spans, n, pos, n, COMMENT);
        return (MD_NORMAL, spans);
    }
    // Unordered or ordered list marker
    let mut inline_from = indent;
    let tb = trimmed.as_bytes();
    if tb.len() >= 2 && matches!(tb[0], b'-' | b'*' | b'+') && matches!(tb[1], b' ' | b'\t') {
        push_span(&mut spans, n, indent, indent + 1, OPERATOR);
        inline_from = indent + 2;
        // Task list checkbox: [ ] or [x]
        if inline_from + 3 <= n
            && bytes[inline_from] == b'['
            && bytes[inline_from + 2] == b']'
            && matches!(bytes[inline_from + 1], b' ' | b'x' | b'X')
        {
            push_span(&mut spans, n, inline_from, inline_from + 3, KEYWORD);
            inline_from += 3;
        }
    } else if !tb.is_empty() && tb[0].is_ascii_digit() {
        let mut d = 0usize;
        while d < tb.len() && tb[d].is_ascii_digit() {
            d += 1;
        }
        if d > 0 && d + 1 < tb.len() && matches!(tb[d], b'.' | b')') && matches!(tb[d + 1], b' ' | b'\t') {
            push_span(&mut spans, n, indent, indent + d + 1, NUMBER);
            inline_from = indent + d + 2;
        }
    }

    let state_out = scan_md_inline(line, inline_from, &mut spans);
    (state_out, spans)
}

/// Colors plain text: numbers, punctuation and links. Spans are byte ranges of the line.
fn plain_line(line: &str) -> Vec<(usize, usize, u8)> {
    let bytes = line.as_bytes();
    let mut spans: Vec<(usize, usize, u8)> = Vec::new();
    let mut i = 0usize;
    while i < bytes.len() {
        let c = bytes[i];
        let at_word_start = i == 0 || !bytes[i - 1].is_ascii_alphanumeric();
        let rest = &line[i..];
        let link = at_word_start
            && (rest.starts_with("http://")
                || rest.starts_with("https://")
                || rest.starts_with("ftp://")
                || rest.starts_with("www."));
        if link {
            let len = rest
                .find(|ch: char| ch.is_whitespace() || matches!(ch, '<' | '>' | '"' | '\''))
                .unwrap_or(rest.len());
            // Trailing sentence punctuation is not part of the link.
            let trimmed = rest[..len].trim_end_matches(|ch| matches!(ch, '.' | ',' | ';' | ':' | '!' | '?' | ')'));
            spans.push((i, trimmed.len(), CONSTANT));
            i += trimmed.len().max(1);
        } else if c.is_ascii_digit() && at_word_start {
            let mut j = i;
            while j < bytes.len()
                && (bytes[j].is_ascii_alphanumeric()
                    || (matches!(bytes[j], b'.' | b',' | b':')
                        && j + 1 < bytes.len()
                        && bytes[j + 1].is_ascii_digit()))
            {
                j += 1;
            }
            spans.push((i, j - i, NUMBER));
            i = j;
        } else if c.is_ascii_punctuation() {
            spans.push((i, 1, OPERATOR));
            i += 1;
        } else {
            i += 1;
        }
    }
    spans
}

fn write_out(out_ptr: i32, out_cap: i32, state: i32, spans: &[(usize, usize, u8)]) -> i32 {
    let n = spans.len().min(out_cap.max(0) as usize);
    let out = unsafe {
        std::slice::from_raw_parts_mut(out_ptr as usize as *mut u8, 4 + n * SPAN_BYTES)
    };
    out[0..4].copy_from_slice(&state.to_le_bytes());
    for (i, (start, len, cls)) in spans.iter().take(n).enumerate() {
        let at = 4 + i * SPAN_BYTES;
        out[at..at + 4].copy_from_slice(&(*start as i32).to_le_bytes());
        out[at + 4..at + 8].copy_from_slice(&(*len as i32).to_le_bytes());
        out[at + 8..at + 12].copy_from_slice(&(*cls as i32).to_le_bytes());
    }
    n as i32
}

#[no_mangle]
pub extern "C" fn mtn_plugin_get_abi_version() -> i64 {
    ABI_VERSION
}

#[no_mangle]
pub extern "C" fn mtn_scratch_ptr() -> i32 {
    std::ptr::addr_of_mut!(SCRATCH) as usize as i32
}

#[no_mangle]
pub extern "C" fn mtn_plugin_init() -> i32 {
    let eng = engine();
    let export = b"hl_line";
    let mut order: Vec<usize> = (0..eng.set.syntaxes().len()).collect();
    // C++ before C and Objective-C: a header (.h) is read as C++.
    order.sort_by_key(|&i| if eng.set.syntaxes()[i].name == "C++" { 0 } else { 1 });
    let markdown_lang = (eng.set.syntaxes().len() + 1) as i32;
    let mut claimed: HashSet<String> = HashSet::new();
    for idx in order {
        let syn = &eng.set.syntaxes()[idx];
        if syn.hidden || syn.name == "Plain Text" {
            continue;
        }
        let mut exts: Vec<String> = Vec::new();
        for e in &syn.file_extensions {
            if claimed.insert(e.to_lowercase()) {
                exts.push(e.clone());
            }
        }
        if exts.is_empty() {
            continue;
        }
        let joined = exts.join(";");
        let lang_id = if syn.name == "Markdown" {
            markdown_lang
        } else {
            idx as i32
        };
        unsafe {
            register_highlighter_state(
                joined.as_ptr() as usize as i32,
                joined.len() as i32,
                export.as_ptr() as usize as i32,
                export.len() as i32,
                lang_id,
            );
        }
    }
    let plain = eng.set.syntaxes().len() as i32;
    unsafe {
        register_highlighter_state(
            PLAIN_EXTENSIONS.as_ptr() as usize as i32,
            PLAIN_EXTENSIONS.len() as i32,
            export.as_ptr() as usize as i32,
            export.len() as i32,
            plain,
        );
    }
    0
}

#[no_mangle]
pub extern "C" fn mtn_plugin_shutdown() {}
