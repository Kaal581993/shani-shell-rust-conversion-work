.pragma library
// What a scanned QR code or barcode says, and what a person would do with it.
// Plain JS: tests/test_code_text.py. zbarimg prints "TYPE:text", and a contact's
// text runs over several lines.

const TYPE = /^(QR-Code|SQ-Code|PDF417|EAN-\d+|UPC-[AE]|ISBN-1[03]|CODE-\d+|I2\/5|DataBar|DataBar-Exp|Codabar|Composite):/;

function split(output) {
    const out = [];
    for (const line of String(output || "").replace(/\n$/, "").split("\n")) {
        if (TYPE.test(line)) out.push(line.replace(TYPE, ""));
        else if (out.length) out[out.length - 1] += "\n" + line;
    }
    return out.filter((c, i) => c.trim() !== "" && out.indexOf(c) === i);
}

// WIFI:T:WPA;S:name;P:secret;H:true;; — with \ before ; , : " and \
function wifi(text) {
    const f = {}, body = text.slice(5);
    let key = "", cur = "", inValue = false;
    for (let i = 0; i < body.length; i++) {
        const ch = body[i];
        if (ch === "\\" && i + 1 < body.length) cur += body[++i];
        else if (ch === ":" && !inValue) { key = cur.toUpperCase(); cur = ""; inValue = true; }
        else if (ch === ";") { if (inValue) f[key] = cur; cur = ""; inValue = false; }
        else cur += ch;
    }
    if (inValue) f[key] = cur;
    return f.S ? { kind: "wifi", name: f.S, password: f.P || "", hidden: f.H === "true",
                   work: /EAP/i.test(f.T || "") || !!f.E } : null;
}

// kind: wifi | web | mail | phone | contact | place | signin | text
function read(text) {
    const t = String(text).trim();
    if (/^WIFI:/i.test(t)) { const w = wifi(t); if (w) return w; }
    if (/^https?:\/\/\S+$/i.test(t)) return { kind: "web", name: t, url: t };
    if (/^mailto:/i.test(t)) return { kind: "mail", name: t.slice(7).split("?")[0], url: t };
    if (/^(tel|sms|smsto):/i.test(t)) return { kind: "phone", name: t.split(":")[1], url: "tel:" + t.split(":")[1] };
    if (/^BEGIN:VCARD/i.test(t)) return { kind: "contact", name: ((/^FN[^:]*:(.*)$/im.exec(t) || /^N[^:]*:(.*)$/im.exec(t) || [])[1] || "").replace(/;+/g, " ").trim() };
    if (/^MECARD:/i.test(t)) return { kind: "contact", name: ((/[:;]N:([^;]*)/i.exec(t) || [])[1] || "").trim() };
    if (/^geo:/i.test(t)) return { kind: "place", name: t.slice(4), url: t };
    // the secret of a two-step sign-in: named, never shown in full
    if (/^otpauth:/i.test(t)) { let n = t.replace(/^otpauth:\/\/\w+\//i, "").split("?")[0]; try { n = decodeURIComponent(n); } catch (e) {} return { kind: "signin", name: n }; }
    return { kind: "text", name: t };
}
