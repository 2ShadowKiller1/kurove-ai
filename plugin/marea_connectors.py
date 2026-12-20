#!/usr/bin/env python3
"""Kurove AI ecosystem connectors, external conversation reference scanner, and knowledge graph builder."""

from __future__ import annotations

import base64
import datetime as dt
import hashlib
import json
import os
import re
import struct
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any, Callable

VALID_ECOSYSTEMS = ("omarchy", "apple", "google")
MAX_CALENDAR_EVENTS = 120
MAX_CONTACTS = 300
MAX_PHOTOS = 400
MAX_EXT_CONVERSATIONS = 80
PHOTO_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif"}


def default_connectors_config() -> dict[str, Any]:
    """Return a clean default connectors configuration without personal data."""
    return {
        "version": 1,
        "ecosystem": "omarchy",
        "context": {
            "indexCodexSessions": False,
            "linkedPaths": [],
        },
        "calendar": {
            "enabled": False,
            "icsPaths": [],
            "caldavUrl": "",
            "username": "",
            "lastSyncAt": "",
            "status": "Sin configurar",
            "localEvents": [],
            "events": [],
        },
        "contacts": {
            "enabled": False,
            "vcfPaths": [],
            "carddavUrl": "",
            "username": "",
            "lastSyncAt": "",
            "status": "Sin configurar",
            "items": [],
        },
        "photos": {
            "enabled": False,
            "folders": [],
            "lastSyncAt": "",
            "status": "Sin configurar",
            "items": [],
        },
        "runtimes": {
            "defaultRuntime": "auto",
            "authorized": {
                "codex": True,
                "claude": True,
                "opencode": True,
                "gemini": True,
                "local": False,
            },
            "executionMode": "isolated",
        },
    }


def normalize_connectors_config(raw: Any) -> dict[str, Any]:
    """Normalize loaded connectors.json safely."""
    cfg = default_connectors_config()
    if not isinstance(raw, dict):
        return cfg

    eco = str(raw.get("ecosystem") or "omarchy").strip().lower()
    cfg["ecosystem"] = eco if eco in VALID_ECOSYSTEMS else "omarchy"

    ctx_raw = raw.get("context")
    if isinstance(ctx_raw, dict):
        cfg["context"]["indexCodexSessions"] = bool(ctx_raw.get("indexCodexSessions", False))
        cfg["context"]["linkedPaths"] = [
            str(p).strip()[:512]
            for p in (ctx_raw.get("linkedPaths") or [])
            if str(p).strip()
        ][:24]

    cal_raw = raw.get("calendar")
    if isinstance(cal_raw, dict):
        cfg["calendar"]["enabled"] = bool(cal_raw.get("enabled", False))
        cfg["calendar"]["icsPaths"] = [
            str(p).strip()[:512] for p in (cal_raw.get("icsPaths") or []) if str(p).strip()
        ][:16]
        cfg["calendar"]["caldavUrl"] = str(cal_raw.get("caldavUrl") or "").strip()[:512]
        cfg["calendar"]["username"] = str(cal_raw.get("username") or "").strip()[:160]
        cfg["calendar"]["lastSyncAt"] = str(cal_raw.get("lastSyncAt") or "")[:40]
        cfg["calendar"]["status"] = str(cal_raw.get("status") or "Sin configurar")[:180]
        if isinstance(cal_raw.get("localEvents"), list):
            cfg["calendar"]["localEvents"] = cal_raw["localEvents"][:MAX_CALENDAR_EVENTS]
        if isinstance(cal_raw.get("events"), list):
            cfg["calendar"]["events"] = cal_raw["events"][:MAX_CALENDAR_EVENTS]

    cnt_raw = raw.get("contacts")
    if isinstance(cnt_raw, dict):
        cfg["contacts"]["enabled"] = bool(cnt_raw.get("enabled", False))
        cfg["contacts"]["vcfPaths"] = [
            str(p).strip()[:512] for p in (cnt_raw.get("vcfPaths") or []) if str(p).strip()
        ][:16]
        cfg["contacts"]["carddavUrl"] = str(cnt_raw.get("carddavUrl") or "").strip()[:512]
        cfg["contacts"]["username"] = str(cnt_raw.get("username") or "").strip()[:160]
        cfg["contacts"]["lastSyncAt"] = str(cnt_raw.get("lastSyncAt") or "")[:40]
        cfg["contacts"]["status"] = str(cnt_raw.get("status") or "Sin configurar")[:180]
        if isinstance(cnt_raw.get("items"), list):
            cfg["contacts"]["items"] = cnt_raw["items"][:MAX_CONTACTS]

    pho_raw = raw.get("photos")
    if isinstance(pho_raw, dict):
        cfg["photos"]["enabled"] = bool(pho_raw.get("enabled", False))
        cfg["photos"]["folders"] = [
            str(p).strip()[:512] for p in (pho_raw.get("folders") or []) if str(p).strip()
        ][:16]
        cfg["photos"]["lastSyncAt"] = str(pho_raw.get("lastSyncAt") or "")[:40]
        cfg["photos"]["status"] = str(pho_raw.get("status") or "Sin configurar")[:180]
        if isinstance(pho_raw.get("items"), list):
            cfg["photos"]["items"] = pho_raw["items"][:MAX_PHOTOS]

    rt_raw = raw.get("runtimes")
    if isinstance(rt_raw, dict):
        drt = str(rt_raw.get("defaultRuntime") or "auto").strip().lower()
        if drt in ("auto", "codex", "claude", "opencode", "gemini", "local"):
            cfg["runtimes"]["defaultRuntime"] = drt
        auth_raw = rt_raw.get("authorized")
        if isinstance(auth_raw, dict):
            for key in ("codex", "claude", "opencode", "gemini", "local"):
                if key in auth_raw:
                    cfg["runtimes"]["authorized"][key] = bool(auth_raw[key])
        emode = str(rt_raw.get("executionMode") or "isolated").strip().lower()
        if emode in ("isolated", "workspace"):
            cfg["runtimes"]["executionMode"] = emode

    return cfg


def _unfold_rfc_lines(text: str) -> list[str]:
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    out: list[str] = []
    for line in lines:
        if (line.startswith(" ") or line.startswith("\t")) and out:
            out[-1] += line[1:]
        else:
            out.append(line)
    return out


def _unescape_rfc(val: str) -> str:
    return (
        val.replace("\\n", "\n")
        .replace("\\N", "\n")
        .replace("\\,", ",")
        .replace("\\;", ";")
        .replace("\\\\", "\\")
        .strip()
    )


def _parse_ics_dt(raw: str) -> tuple[str, str]:
    clean = raw.strip().rstrip("Z")
    m = re.match(r"^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2}))?", clean)
    if not m:
        return "", ""
    iso_date = f"{m.group(1)}-{m.group(2)}-{m.group(3)}"
    time_str = f"{m.group(4)}:{m.group(5)}" if m.group(4) and m.group(5) else ""
    return iso_date, time_str


def parse_ics_text(text: str, source_label: str = "ICS") -> list[dict[str, Any]]:
    """Parse VEVENT entries from an iCalendar (.ics) string."""
    events: list[dict[str, Any]] = []
    cur: dict[str, str] | None = None
    for line in _unfold_rfc_lines(text):
        upper = line.strip().upper()
        if upper == "BEGIN:VEVENT":
            cur = {}
        elif upper == "END:VEVENT" and cur is not None:
            summary = _unescape_rfc(cur.get("SUMMARY") or "")
            iso_date, start_time = _parse_ics_dt(cur.get("DTSTART") or "")
            if summary and iso_date:
                uid = (cur.get("UID") or "").strip()
                eid = uid or hashlib.sha1(f"{source_label}:{iso_date}:{start_time}:{summary}".encode()).hexdigest()[:12]
                events.append(
                    {
                        "id": f"ev-{eid[:24]}",
                        "title": summary[:160],
                        "date": iso_date,
                        "time": start_time,
                        "location": _unescape_rfc(cur.get("LOCATION") or "")[:120],
                        "description": _unescape_rfc(cur.get("DESCRIPTION") or "")[:300],
                        "source": source_label[:60],
                    }
                )
            cur = None
        elif cur is not None and ":" in line:
            key_part, val = line.split(":", 1)
            prop = key_part.split(";", 1)[0].strip().upper()
            if prop in ("SUMMARY", "DTSTART", "DTEND", "LOCATION", "DESCRIPTION", "UID"):
                cur[prop] = val
        if len(events) >= MAX_CALENDAR_EVENTS:
            break
    events.sort(key=lambda e: (e.get("date") or "", e.get("time") or ""))
    return events


def parse_vcf_text(text: str, source_label: str = "vCard") -> list[dict[str, Any]]:
    """Parse VCARD entries from a .vcf string."""
    contacts: list[dict[str, Any]] = []
    cur: dict[str, Any] | None = None
    for line in _unfold_rfc_lines(text):
        upper = line.strip().upper()
        if upper == "BEGIN:VCARD":
            cur = {"phones": [], "emails": []}
        elif upper == "END:VCARD" and cur is not None:
            name = _unescape_rfc(cur.get("FN") or cur.get("N") or "").replace(";", " ").strip()
            if name:
                cid = hashlib.sha1(f"{source_label}:{name}:{','.join(cur['phones'])}".encode()).hexdigest()[:12]
                contacts.append(
                    {
                        "id": f"ct-{cid}",
                        "name": name[:120],
                        "phones": [p[:48] for p in cur["phones"][:4]],
                        "emails": [e[:120] for e in cur["emails"][:4]],
                        "org": _unescape_rfc(cur.get("ORG") or "").replace(";", " · ")[:120],
                        "note": _unescape_rfc(cur.get("NOTE") or "")[:240],
                        "source": source_label[:60],
                    }
                )
            cur = None
        elif cur is not None and ":" in line:
            key_part, val = line.split(":", 1)
            prop = key_part.split(";", 1)[0].strip().upper()
            clean_val = _unescape_rfc(val)
            if not clean_val:
                continue
            if prop == "TEL":
                cur["phones"].append(clean_val)
            elif prop == "EMAIL":
                cur["emails"].append(clean_val)
            elif prop in ("FN", "N", "ORG", "NOTE"):
                cur[prop] = clean_val
        if len(contacts) >= MAX_CONTACTS:
            break
    contacts.sort(key=lambda c: c["name"].lower())
    return contacts


def _dav_request(url: str, method: str, username: str, password: str, body: str, depth: str = "1") -> str:
    if not url.startswith("https://"):
        raise ValueError("Por seguridad, CalDAV/CardDAV solo acepta URLs https://.")
    req = urllib.request.Request(url, data=body.encode("utf-8"), method=method)
    req.add_header("Content-Type", "application/xml; charset=utf-8")
    req.add_header("Depth", depth)
    if username or password:
        token = base64.b64encode(f"{username}:{password}".encode("utf-8")).decode("ascii")
        req.add_header("Authorization", f"Basic {token}")
    with urllib.request.urlopen(req, timeout=15) as resp:
        return resp.read().decode("utf-8", errors="replace")


def fetch_caldav_events(url: str, username: str, password: str) -> list[dict[str, Any]]:
    """Query CalDAV calendar-query REPORT explicitly and parse returned VEVENT payloads."""
    query_xml = (
        '<?xml version="1.0" encoding="utf-8" ?>'
        '<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">'
        "<D:prop><D:getetag/><C:calendar-data/></D:prop>"
        '<C:filter><C:comp-filter name="VCALENDAR"><C:comp-filter name="VEVENT"/></C:comp-filter></C:filter>'
        "</C:calendar-query>"
    )
    xml_text = _dav_request(url, "REPORT", username, password, query_xml, depth="1")
    root = ET.fromstring(xml_text)
    events: list[dict[str, Any]] = []
    for elem in root.iter():
        if elem.tag.endswith("calendar-data") and elem.text:
            events.extend(parse_ics_text(elem.text, source_label="CalDAV"))
            if len(events) >= MAX_CALENDAR_EVENTS:
                break
    return events[:MAX_CALENDAR_EVENTS]


def fetch_carddav_contacts(url: str, username: str, password: str) -> list[dict[str, Any]]:
    """Query CardDAV addressbook-query REPORT explicitly and parse returned VCARD payloads."""
    query_xml = (
        '<?xml version="1.0" encoding="utf-8" ?>'
        '<C:addressbook-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:carddav">'
        "<D:prop><D:getetag/><C:address-data/></D:prop>"
        "</C:addressbook-query>"
    )
    xml_text = _dav_request(url, "REPORT", username, password, query_xml, depth="1")
    root = ET.fromstring(xml_text)
    contacts: list[dict[str, Any]] = []
    for elem in root.iter():
        if elem.tag.endswith("address-data") and elem.text:
            contacts.extend(parse_vcf_text(elem.text, source_label="CardDAV"))
            if len(contacts) >= MAX_CONTACTS:
                break
    return contacts[:MAX_CONTACTS]


def _extract_jpeg_exif(path: Path) -> dict[str, Any]:
    """Read minimal JPEG APP1 EXIF date, camera, and GPS coordinates using stdlib only."""
    meta: dict[str, Any] = {"date": "", "camera": "", "lat": None, "lon": None}
    try:
        with open(path, "rb") as fh:
            if fh.read(2) != b"\xff\xd8":
                return meta
            for _ in range(32):
                marker = fh.read(2)
                if len(marker) < 2 or marker[0] != 0xFF:
                    break
                if marker[1] == 0xDA:
                    break
                seg_len_raw = fh.read(2)
                if len(seg_len_raw) < 2:
                    break
                seg_len = struct.unpack(">H", seg_len_raw)[0]
                if seg_len < 2 or seg_len > 256 * 1024:
                    break
                data = fh.read(seg_len - 2)
                if marker[1] == 0xE1 and data.startswith(b"Exif\x00\x00"):
                    _parse_tiff_exif(data[6:], meta)
                    break
    except OSError:
        return meta
    return meta


def _parse_tiff_exif(tiff: bytes, meta: dict[str, Any]) -> None:
    if len(tiff) < 8:
        return
    endian = "<" if tiff[:2] == b"II" else ">" if tiff[:2] == b"MM" else ""
    if not endian:
        return

    def u16(off: int) -> int:
        return struct.unpack(endian + "H", tiff[off : off + 2])[0]

    def u32(off: int) -> int:
        return struct.unpack(endian + "I", tiff[off : off + 4])[0]

    def read_ifd(ifd_off: int) -> dict[int, tuple[int, int, bytes]]:
        out: dict[int, tuple[int, int, bytes]] = {}
        if ifd_off <= 0 or ifd_off + 2 > len(tiff):
            return out
        count = u16(ifd_off)
        for idx in range(min(count, 128)):
            base = ifd_off + 2 + idx * 12
            if base + 12 > len(tiff):
                break
            tag, typ, cnt = struct.unpack(endian + "HHI", tiff[base : base + 8])
            val_field = tiff[base + 8 : base + 12]
            type_sizes = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1}
            total = cnt * type_sizes.get(typ, 1)
            if total <= 4:
                payload = val_field[:total]
            else:
                off = u32(base + 8)
                payload = tiff[off : off + total] if off + total <= len(tiff) else b""
            out[tag] = (typ, cnt, payload)
        return out

    def read_ascii(entry: tuple[int, int, bytes] | None) -> str:
        if not entry:
            return ""
        return entry[2].split(b"\x00", 1)[0].decode("utf-8", errors="replace").strip()

    def read_rationals(entry: tuple[int, int, bytes] | None) -> list[float]:
        if not entry or len(entry[2]) < 8:
            return []
        vals: list[float] = []
        for i in range(0, len(entry[2]) - 7, 8):
            num, den = struct.unpack(endian + "II", entry[2][i : i + 8])
            vals.append(num / den if den else 0.0)
        return vals

    try:
        first_ifd = u32(4)
        ifd0 = read_ifd(first_ifd)
        make = read_ascii(ifd0.get(0x010F))
        model = read_ascii(ifd0.get(0x0110))
        meta["camera"] = f"{make} {model}".strip()[:80]
        dt_str = read_ascii(ifd0.get(0x0132))
        if 0x8769 in ifd0 and len(ifd0[0x8769][2]) >= 4:
            exif_off = struct.unpack(endian + "I", ifd0[0x8769][2][:4])[0]
            exif_ifd = read_ifd(exif_off)
            dt_orig = read_ascii(exif_ifd.get(0x9003)) or dt_str
            dt_str = dt_orig
        if dt_str:
            m = re.match(r"^(\d{4}):(\d{2}):(\d{2})\s+(\d{2}):(\d{2})", dt_str)
            if m:
                meta["date"] = f"{m.group(1)}-{m.group(2)}-{m.group(3)} {m.group(4)}:{m.group(5)}"
        if 0x8825 in ifd0 and len(ifd0[0x8825][2]) >= 4:
            gps_off = struct.unpack(endian + "I", ifd0[0x8825][2][:4])[0]
            gps_ifd = read_ifd(gps_off)
            lat_ref = read_ascii(gps_ifd.get(0x0001))
            lat_dms = read_rationals(gps_ifd.get(0x0002))
            lon_ref = read_ascii(gps_ifd.get(0x0003))
            lon_dms = read_rationals(gps_ifd.get(0x0004))
            if len(lat_dms) >= 3 and len(lon_dms) >= 3:
                lat = lat_dms[0] + lat_dms[1] / 60.0 + lat_dms[2] / 3600.0
                lon = lon_dms[0] + lon_dms[1] / 60.0 + lon_dms[2] / 3600.0
                if lat_ref.upper() == "S":
                    lat = -lat
                if lon_ref.upper() == "W":
                    lon = -lon
                meta["lat"] = round(lat, 5)
                meta["lon"] = round(lon, 5)
    except (OSError, struct.error, IndexError):
        pass


def scan_photo_folders(
    folders: list[str],
    is_blocked_fn: Callable[[Path], str],
    home_fn: Callable[[], Path],
) -> tuple[list[dict[str, Any]], list[str]]:
    """Index photo metadata by reference (zero file copies) from explicitly authorized folders."""
    items: list[dict[str, Any]] = []
    warnings: list[str] = []
    seen_paths: set[str] = set()

    for raw in folders:
        cand = Path(raw).expanduser()
        if not cand.is_absolute():
            cand = home_fn() / cand
        try:
            resolved = cand.resolve(strict=True)
        except OSError:
            warnings.append(f"Carpeta no accesible: {raw}")
            continue
        blocked = is_blocked_fn(resolved)
        if blocked or not resolved.is_dir():
            warnings.append(blocked or f"No es carpeta válida: {raw}")
            continue

        for root, dirs, files in os.walk(resolved):
            dirs[:] = sorted(d for d in dirs if not d.startswith("."))[:40]
            for fname in sorted(files):
                if fname.startswith("."):
                    continue
                fpath = Path(root) / fname
                if fpath.suffix.lower() not in PHOTO_EXTENSIONS:
                    continue
                try:
                    res_f = fpath.resolve(strict=True)
                except OSError:
                    continue
                if is_blocked_fn(res_f) or str(res_f) in seen_paths:
                    continue
                seen_paths.add(str(res_f))
                exif = _extract_jpeg_exif(res_f) if res_f.suffix.lower() in (".jpg", ".jpeg") else {"date": "", "camera": "", "lat": None, "lon": None}
                date_str = exif["date"]
                if not date_str:
                    try:
                        mtime = dt.datetime.fromtimestamp(res_f.stat().st_mtime)
                        date_str = mtime.strftime("%Y-%m-%d %H:%M")
                    except OSError:
                        date_str = ""
                items.append(
                    {
                        "id": "ph-" + hashlib.sha1(str(res_f).encode()).hexdigest()[:10],
                        "name": res_f.name[:120],
                        "path": str(res_f)[:512],
                        "folder": res_f.parent.name[:80],
                        "date": date_str,
                        "takenAt": date_str[:10],
                        "camera": exif["camera"],
                        "lat": exif["lat"],
                        "lon": exif["lon"],
                    }
                )
                if len(items) >= MAX_PHOTOS:
                    return items, warnings
    items.sort(key=lambda p: p.get("date") or "", reverse=True)
    return items, warnings


def parse_codex_session_summary(path: Path) -> dict[str, Any] | None:
    """Extract lightweight title/excerpt/timestamp from a Codex session .jsonl by reference."""
    try:
        st = path.stat()
    except OSError:
        return None
    title = ""
    excerpt_parts: list[str] = []
    timestamp = dt.datetime.fromtimestamp(st.st_mtime).astimezone().isoformat(timespec="seconds")
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for idx, line in enumerate(fh):
                if idx > 220:
                    break
                line = line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if not isinstance(obj, dict):
                    continue
                if obj.get("timestamp") and idx < 3:
                    timestamp = str(obj["timestamp"])[:32]
                payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else obj
                role = str(payload.get("role") or "")
                txt = ""
                content = payload.get("content")
                if isinstance(content, list):
                    for part in content:
                        if isinstance(part, dict) and part.get("text"):
                            txt += str(part["text"]) + " "
                elif isinstance(payload.get("text"), str):
                    txt = payload["text"]
                elif isinstance(payload.get("message"), str):
                    txt = payload["message"]
                clean = re.sub(r"\s+", " ", txt).strip()
                if not clean:
                    continue
                if role == "user" and not title:
                    title = clean[:90]
                if len(excerpt_parts) < 6:
                    label = "Usuario" if role == "user" else "Agente"
                    excerpt_parts.append(f"{label}: {clean[:220]}")
    except OSError:
        return None

    if not title and not excerpt_parts:
        return None
    return {
        "id": "codex-" + hashlib.sha1(str(path).encode()).hexdigest()[:10],
        "kind": "codex",
        "origin": "codex",
        "title": title or path.stem[:80],
        "path": str(path),
        "updatedAt": timestamp,
        "excerpt": "\n".join(excerpt_parts)[:1400],
        "messageCount": len(excerpt_parts),
        "turnCount": len(excerpt_parts),
        "sourceLabel": f"Codex · {path.name}",
    }


def list_codex_sessions_by_reference(limit: int = 30) -> list[dict[str, Any]]:
    """List local Codex CLI sessions read-only by reference without copying files."""
    codex_home = Path(os.environ.get("CODEX_HOME") or (Path.home() / ".codex")).expanduser()
    sess_root = codex_home / "sessions"
    if not sess_root.is_dir():
        return []
    candidates: list[tuple[float, Path]] = []
    for p in sess_root.rglob("*.jsonl"):
        try:
            candidates.append((p.stat().st_mtime, p))
        except OSError:
            continue
    candidates.sort(key=lambda pair: pair[0], reverse=True)
    out: list[dict[str, Any]] = []
    for _, path in candidates[: max(1, min(limit, MAX_EXT_CONVERSATIONS))]:
        parsed = parse_codex_session_summary(path)
        if parsed:
            out.append(parsed)
    return out


def build_knowledge_graph(
    state: dict[str, Any],
    notes: list[dict[str, Any]],
    connectors: dict[str, Any],
    ext_conversations: list[dict[str, Any]],
) -> dict[str, Any]:
    """Build an Obsidian-style interactive node-link graph from sessions, sources, notes, roles, and connectors."""
    nodes: list[dict[str, Any]] = []
    edges: list[dict[str, Any]] = []
    node_ids: set[str] = set()
    edge_keys: set[tuple[str, str, str]] = set()

    def add_node(nid: str, kind: str, label: str, subtitle: str = "", summary: str = "", attach_kind: str = "", attach_id: str = "") -> None:
        if nid in node_ids:
            return
        node_ids.add(nid)
        nodes.append(
            {
                "id": nid,
                "kind": kind,
                "label": label[:48],
                "subtitle": subtitle[:80],
                "summary": summary[:360],
                "attachKind": attach_kind,
                "attachId": attach_id,
            }
        )

    def add_edge(src: str, dst: str, rel: str) -> None:
        if src == dst or src not in node_ids or dst not in node_ids:
            return
        key = (src, dst, rel)
        if key in edge_keys:
            return
        edge_keys.add(key)
        edges.append({"from": src, "to": dst, "rel": rel})

    roles_by_id = {str(r.get("id") or ""): r for r in state.get("roles", [])}
    for r in state.get("roles", []):
        add_node(
            f"role:{r['id']}",
            "role",
            f"{r.get('glyph', '✦')} {r.get('name', 'Rol')}",
            str(r.get("title") or ""),
            str(r.get("instructions") or "")[:240],
        )

    sources_by_id = {str(s.get("id") or ""): s for s in state.get("sources", [])}
    sources_by_name = {str(s.get("name") or ""): s for s in state.get("sources", [])}
    for s in state.get("sources", []):
        add_node(
            f"source:{s['id']}",
            "source",
            str(s.get("name") or "Fuente"),
            str(s.get("path") or ""),
            f"Archivo local ({s.get('sizeBytes', 0)} B)",
            attach_kind="source",
            attach_id=str(s["id"]),
        )

    notes_by_name = {str(n.get("name") or ""): n for n in notes}
    for n in notes[:24]:
        add_node(
            f"note:{n['name']}",
            "note",
            str(n["name"]),
            "Nota guardada en Kurove AI",
            str(n.get("preview") or n.get("excerpt") or ""),
            attach_kind="note",
            attach_id=str(n.get("path") or ""),
        )

    for sess in state.get("sessions", [])[:20]:
        sid = str(sess.get("id") or "")
        snid = f"session:{sid}"
        msgs = sess.get("messages") or []
        role = roles_by_id.get(str(sess.get("roleId") or ""))
        last_txt = str(msgs[-1].get("text") or "")[:240] if msgs else "Sesión sin mensajes todavía."
        add_node(
            snid,
            "session",
            str(sess.get("name") or "Sesión"),
            f"{len(msgs)} mensajes · {role.get('name', 'Kurove AI') if role else 'Kurove AI'}",
            last_txt,
            attach_kind="conversation",
            attach_id=sid,
        )
        if role:
            add_edge(snid, f"role:{role['id']}", "rol")
        for src_id in sess.get("attachedSourceIds") or []:
            if src_id in sources_by_id:
                add_edge(snid, f"source:{src_id}", "contexto")
        for ref in sess.get("attachedConversationRefs") or []:
            ref_id = str(ref.get("id") or "")
            if ref.get("kind") == "marea":
                add_edge(snid, f"session:{ref_id}", "acumulada")
            elif ref.get("kind") == "codex":
                add_edge(snid, f"ext:{ref_id}", "acumulada")
        for msg in msgs:
            for cite in msg.get("citedSources") or []:
                cname = str(cite.get("name") or "")
                if cname in sources_by_name:
                    add_edge(snid, f"source:{sources_by_name[cname]['id']}", "cita")
                if cname in notes_by_name:
                    add_edge(snid, f"note:{cname}", "cita")

    for ext in ext_conversations[:16]:
        eid = f"ext:{ext['id']}"
        add_node(
            eid,
            "agent_conv",
            str(ext.get("title") or "Sesión Codex"),
            str(ext.get("sourceLabel") or "Codex CLI"),
            str(ext.get("excerpt") or ""),
            attach_kind="codex",
            attach_id=str(ext.get("path") or ""),
        )
        # Link to sessions sharing attachment or matching top source filename.
        for sess in state.get("sessions", [])[:20]:
            for ref in sess.get("attachedConversationRefs") or []:
                if ref.get("id") == ext["id"]:
                    add_edge(f"session:{sess['id']}", eid, "contexto")

    cal = connectors.get("calendar") or {}
    if cal.get("enabled") and cal.get("events"):
        add_node(
            "conn:calendar",
            "connector",
            f"Calendario ({len(cal['events'])})",
            str(cal.get("status") or ""),
            " · ".join(f"{e['date']} {e['title']}" for e in cal["events"][:4]),
        )
    cnt = connectors.get("contacts") or {}
    if cnt.get("enabled") and cnt.get("items"):
        add_node(
            "conn:contacts",
            "connector",
            f"Contactos ({len(cnt['items'])})",
            str(cnt.get("status") or ""),
            " · ".join(c["name"] for c in cnt["items"][:5]),
        )
    pho = connectors.get("photos") or {}
    if pho.get("enabled") and pho.get("items"):
        add_node(
            "conn:photos",
            "connector",
            f"Fotos EXIF ({len(pho['items'])})",
            str(pho.get("status") or ""),
            " · ".join(p["name"] for p in pho["items"][:4]),
        )

    return {"nodes": nodes, "edges": edges}
