import Foundation

/// Paste of formatted text (a web page, Google Docs, Word): the HTML on the clipboard becomes markdown.
/// The script runs in the hidden page of `Mermaid`. `DOMParser` does not run scripts of the HTML.
enum Paste {
    /// `done(nil)`: the HTML has no formatting (or it is code from an editor). Then the plain text is the better paste.
    static func markdown(html: String, done: @escaping (String?) -> Void) {
        Mermaid.shared.run(script, ["html": html]) { done(($0 as? String).flatMap { $0.isEmpty ? nil : $0 }) }
    }

    // ponytail: no escape of markdown characters in the text ("*" or "_" in a word can make marks), and Word lists are only one level. Bundle a full converter (Turndown) if this hurts.
    static let script = #"""
    const doc = new DOMParser().parseFromString(html, 'text/html');
    doc.querySelectorAll('script,style,meta,link,title,head').forEach(e => e.remove());
    const root = doc.body;
    // Code from an editor (VS Code): each line is a div in a "white-space: pre" box. The plain text keeps its lines and spaces.
    if (root.firstElementChild && root.firstElementChild.style.whiteSpace === 'pre') return '';
    const BLOCKS = 'p,div,h1,h2,h3,h4,h5,h6,ul,ol,li,pre,blockquote,table,hr,section,article,header,footer,main,figure,dl,dt,dd';
    const isBlock = n => n.nodeType === 1 && (n.matches(BLOCKS) || !!n.querySelector(BLOCKS));
    // Spaces at the two ends stay outside the marks.
    const wrap = (m, s) => { const t = s.trim(); return t ? s.replace(t, () => m + t + m) : s; };
    let marks = 0;

    function inline(n) {
      if (n.nodeType === 3) return n.nodeValue.replace(/[\s ]+/g, ' ');
      if (n.nodeType !== 1) return '';
      const tag = n.tagName, st = n.style;
      if (tag === 'BR') return '\n';
      if (tag === 'IMG') { const src = n.getAttribute('src') || ''; if (!/^https?:/i.test(src)) return ''; marks++; return '![' + (n.getAttribute('alt') || '') + '](' + src + ')'; }
      if (tag === 'INPUT') return '';
      if (tag === 'CODE' || tag === 'KBD' || tag === 'TT') { marks++; return '`' + n.textContent + '`'; }
      let s = '';
      n.childNodes.forEach(c => { s += inline(c); });
      if (!s.trim()) return s;
      const w = st.fontWeight;
      const bold = tag === 'B' || tag === 'STRONG' ? !(w === 'normal' || w === '400') : (w === 'bold' || +w >= 600); // Google Docs: <b style="font-weight:normal"> around all
      const italic = tag === 'I' || tag === 'EM' ? st.fontStyle !== 'normal' : st.fontStyle === 'italic';
      const strike = tag === 'S' || tag === 'DEL' || tag === 'STRIKE' || /line-through/.test(st.textDecoration + st.textDecorationLine);
      if (tag === 'SUB' || st.verticalAlign === 'sub') s = '<sub>' + s + '</sub>';
      if (tag === 'SUP' || st.verticalAlign === 'super') s = '<sup>' + s + '</sup>';
      if (strike) s = wrap('~~', s);
      if (italic) s = wrap('_', s);
      if (bold) s = wrap('**', s);
      const href = tag === 'A' ? n.getAttribute('href') : null;
      const link = href && !/^\s*javascript:/i.test(href);
      if (link) { const t = s.trim(); s = s.replace(t, () => '[' + t + '](' + href + ')'); }
      if (strike || italic || bold || link) marks++;
      return s;
    }

    function list(el, indent) {
      const numbered = el.tagName === 'OL', lines = [];
      let k = +(el.getAttribute('start') || 1);
      [...el.children].forEach(li => {
        if (li.matches('ul,ol')) { lines.push(list(li, indent + '    ')); return; } // Google Docs puts a nested list next to the items
        if (li.tagName !== 'LI') return;
        let run = '';
        const nested = [];
        li.childNodes.forEach(c => { if (c.nodeType === 1 && c.matches('ul,ol')) nested.push(list(c, indent + '    ')); else run += inline(c) + (isBlock(c) ? '\n' : ''); });
        const box = [...li.querySelectorAll('input[type=checkbox]')].find(b => b.closest('li') === li);
        const todo = box ? (box.checked ? '[x] ' : '[ ] ') : '';
        lines.push(indent + (numbered ? (k++) + '. ' : '- ') + todo + run.trim().replace(/\s*\n\s*/g, ' '));
        nested.forEach(x => lines.push(x));
      });
      marks++;
      return lines.join('\n');
    }

    function table(el) {
      const rows = [...el.querySelectorAll('tr')].filter(tr => tr.closest('table') === el).map(tr =>
        [...tr.children].filter(c => c.matches('td,th')).map(c => { const out = []; blocks(c, out); return out.join('<br>').replace(/\n/g, '<br>').replace(/\|/g, '\\|'); }));
      const width = Math.max(0, ...rows.map(r => r.length));
      if (!width) return '';
      const line = r => '| ' + Array.from({ length: width }, (_, i) => r[i] || ' ').join(' | ') + ' |';
      marks++;
      return [line(rows[0]), line(Array(width).fill('---')), ...rows.slice(1).map(line)].join('\n');
    }

    function one(n, out) {
      const tag = n.tagName;
      if (/^H[1-6]$/.test(tag)) {
        const t = inline(n).replace(/\*\*/g, '').replace(/\s*\n\s*/g, ' ').trim();
        if (t) { out.push('#'.repeat(+tag[1]) + ' ' + t); marks++; }
      } else if (tag === 'UL' || tag === 'OL') out.push(list(n, ''));
      else if (tag === 'PRE') {
        const lang = ((n.querySelector('code') || n).className.match(/language-([\w+#-]+)/) || [])[1] || '';
        out.push('```' + lang + '\n' + n.textContent.replace(/\n$/, '') + '\n```'); marks++;
      } else if (tag === 'BLOCKQUOTE') {
        const sub = []; blocks(n, sub);
        if (sub.length) { out.push(sub.join('\n\n').split('\n').map(l => l ? '> ' + l : '>').join('\n')); marks++; }
      } else if (tag === 'TABLE') { const t = table(n); if (t) out.push(t); }
      else if (tag === 'HR') { out.push('---'); marks++; }
      else if (tag === 'P' && /mso-list/i.test(n.getAttribute('style') || '')) {
        // Word: a list item is a paragraph. Its bullet or number is text in a span with "mso-list:Ignore".
        n.querySelectorAll('span').forEach(s => { if (/mso-list:\s*ignore/i.test(s.getAttribute('style') || '')) s.remove(); });
        out.push('- ' + inline(n).trim()); marks++;
      } else blocks(n, out);
    }

    function blocks(n, out) {
      let run = '';
      const flush = () => { const t = run.replace(/[ \t]*\n[ \t]*/g, '\n').trim(); if (t) out.push(t); run = ''; };
      n.childNodes.forEach(c => { if (isBlock(c)) { flush(); one(c, out); } else run += inline(c); });
      flush();
    }

    const out = [];
    blocks(root, out);
    if (!marks) return ''; // no formatting: the plain text is the better paste
    // Items of one Word list are separate blocks: no empty line between them.
    return out.join('\n\n').replace(/^(- .*)\n\n(?=- )/gm, '$1\n').replace(/\n{3,}/g, '\n\n').trim();
    """#
}
