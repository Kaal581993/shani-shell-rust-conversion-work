.pragma library
// Comma-, semicolon- and tab-separated tables, for Quick Look. Quoted cells may
// hold separators, line breaks and doubled quotes. Plain JS: tests/test_csv.py.

// the separator the first line uses most, outside quotes
function separator(text) {
    const count = { ",": 0, ";": 0, "\t": 0, "|": 0 };
    let quoted = false;
    for (const ch of text) {
        if (ch === '"') quoted = !quoted;
        else if (!quoted && ch === "\n") break;
        else if (!quoted && ch in count) count[ch]++;
    }
    return Object.keys(count).reduce((a, b) => count[b] > count[a] ? b : a, ",");
}

// cut: the text is only the file's start, so its last line may be half of one
function parse(text, cut) {
    text = String(text || "").replace(/^\uFEFF/, "");
    const sep = separator(text), rows = [];
    let row = [], cell = "", quoted = false;
    const endRow = () => { row.push(cell); cell = ""; if (row.length > 1 || row[0] !== "") rows.push(row); row = []; };
    for (let i = 0; i < text.length; i++) {
        const ch = text[i];
        if (quoted) {
            if (ch !== '"') cell += ch;
            else if (text[i + 1] === '"') { cell += '"'; i++; }
            else quoted = false;
        } else if (ch === '"' && cell === "") quoted = true;
        else if (ch === sep) { row.push(cell); cell = ""; }
        else if (ch === "\n") endRow();
        else if (ch !== "\r") cell += ch;
    }
    if (!cut) endRow();
    const columns = rows.reduce((m, r) => Math.max(m, r.length), 0);
    return { rows: rows, columns: columns };
}

const NUMBER = /^\s*[-+]?[\d.,\u00a0 ]*\d\s*%?\s*$/;

// characters each column wants (between 4 and 40), and whether it holds numbers
function layout(table) {
    const out = [];
    for (let c = 0; c < table.columns; c++) {
        let chars = 4, numbers = 0, filled = 0;
        table.rows.forEach((r, i) => {
            const v = r[c] || "";
            for (const line of v.split("\n")) chars = Math.max(chars, line.length);
            if (i > 0 && v !== "") { filled++; if (NUMBER.test(v)) numbers++; }
        });
        out.push({ chars: Math.min(40, chars), number: filled > 0 && numbers === filled });
    }
    return out;
}
