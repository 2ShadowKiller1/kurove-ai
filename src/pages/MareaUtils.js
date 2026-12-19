.pragma library

function mixColor(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1.0)
}

function srgbLum(c) {
    const lin = function (v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
}

function contrastRatio(a, b) {
    const l1 = srgbLum(a)
    const l2 = srgbLum(b)
    return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
}

function readableInk(candidate, bgColor, fallbackInk) {
    if (contrastRatio(candidate, bgColor) >= 4.5)
        return candidate
    for (let step = 0.2; step <= 1.0; step += 0.2) {
        const mixed = mixColor(candidate, fallbackInk, step)
        if (contrastRatio(mixed, bgColor) >= 4.5)
            return mixed
    }
    return fallbackInk
}

function monthYearEs(d) {
    const months = ["Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio",
                    "Julio", "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre"]
    return months[d.getMonth()] + " " + d.getFullYear()
}

function weekdayShortEs(d) {
    const days = ["Dom", "Lun", "Mar", "Mié", "Jue", "Vie", "Sáb"]
    return days[d.getDay()]
}
