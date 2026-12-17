.pragma library

function escapeHtml(text) {
  return String(text || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;")
}

function formatInline(escaped, accentHex, codeBgHex) {
  let out = escaped
  out = out.replace(/\[Fuente:\s*([^\]]{1,120})\]/g, function(_m, name) {
    return '<span style="color:' + accentHex + '; font-weight:600;">[Fuente: ' + name + "]</span>"
  })
  out = out.replace(/`([^`\n]{1,160})`/g, function(_m, code) {
    return '<code style="background-color:' + codeBgHex + '; font-family:monospace;">&nbsp;' + code + "&nbsp;</code>"
  })
  out = out.replace(/\*\*([^\*\n]{1,200})\*\*/g, "<b>$1</b>")
  return out
}

// Convert arbitrary text into safe Qt RichText HTML (input is strictly HTML-escaped first).
function toSafeRichText(rawText, accentHex, mutedHex, codeBgHex) {
  const safeAccent = accentHex || "#7aa2f7"
  const safeMuted = mutedHex || "#8892a0"
  const safeCodeBg = codeBgHex || "#20242c"
  const lines = String(rawText || "").slice(0, 12000).split(/\r?\n/)
  const html = []
  let inCode = false
  let codeLines = []

  function flushCode() {
    if (!codeLines.length) return
    html.push(
      '<pre style="margin:4px 0; padding:6px 8px; background-color:' +
      safeCodeBg +
      '; font-family:monospace; white-space:pre-wrap;">' +
      escapeHtml(codeLines.join("\n")) +
      "</pre>"
    )
    codeLines = []
  }

  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i]
    const trimmed = raw.trim()
    if (trimmed.indexOf("```") === 0) {
      if (inCode) {
        flushCode()
        inCode = false
      } else {
        inCode = true
      }
      continue
    }
    if (inCode) {
      codeLines.push(raw)
      continue
    }
    if (trimmed === "") {
      html.push('<div style="height:4px;"></div>')
      continue
    }
    const headingMatch = trimmed.match(/^(#{1,3})\s+(.*)$/)
    if (headingMatch) {
      const lvl = headingMatch[1].length
      const sz = lvl === 1 ? "112%" : "104%"
      html.push(
        '<p style="margin:4px 0 2px 0; font-size:' + sz + '; font-weight:700;">' +
        formatInline(escapeHtml(headingMatch[2]), safeAccent, safeCodeBg) +
        "</p>"
      )
      continue
    }
    const bulletMatch = trimmed.match(/^[-*•]\s+(.*)$/)
    if (bulletMatch) {
      html.push(
        '<p style="margin:2px 0 2px 6px;"><span style="color:' + safeAccent + ';">•</span> ' +
        formatInline(escapeHtml(bulletMatch[1]), safeAccent, safeCodeBg) +
        "</p>"
      )
      continue
    }
    const numMatch = trimmed.match(/^(\d+\.)\s+(.*)$/)
    if (numMatch) {
      html.push(
        '<p style="margin:2px 0 2px 6px;"><span style="color:' + safeMuted + '; font-weight:600;">' +
        escapeHtml(numMatch[1]) +
        "</span> " +
        formatInline(escapeHtml(numMatch[2]), safeAccent, safeCodeBg) +
        "</p>"
      )
      continue
    }
    html.push('<p style="margin:2px 0;">' + formatInline(escapeHtml(raw), safeAccent, safeCodeBg) + "</p>")
  }
  if (inCode) flushCode()
  return html.join("")
}

function formatSeconds(sec) {
  const n = Math.max(0, Math.floor(Number(sec || 0)))
  const m = Math.floor(n / 60)
  const s = n % 60
  return m + ":" + (s < 10 ? "0" + s : "" + s)
}
