#!/usr/bin/env python3
"""Marea local workspace core: hardened Codex runtime, state store, context, rooms, canvas, routines, and approvals."""

from __future__ import annotations

import argparse
import datetime as dt
import fcntl
import hashlib
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import tomllib
import uuid
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Callable

MAX_PROMPT_CHARS = 4000
MAX_HISTORY_MESSAGES_FOR_PROMPT = 16
MAX_MESSAGES_PER_SESSION = 120
MAX_SOURCE_FILE_BYTES = 512 * 1024
MAX_SOURCE_EXCERPT_CHARS = 8000
MAX_TOTAL_CONTEXT_CHARS = 20000
MAX_RESPONSE_CHARS = 24000
DEFAULT_TIMEOUT_SEC = 120

ACTION_TAG_RE = re.compile(r"<marea_action>\s*(\{.*?\})\s*</marea_action>", re.DOTALL)
CANVAS_TAG_RE = re.compile(r"<marea_canvas>\s*(\{.*?\})\s*</marea_canvas>", re.DOTALL)
CITE_RE = re.compile(r"\[Fuente:\s*([^\]\n]{1,120})\]")

BLOCKED_PREFIXES = (
    "/proc",
    "/sys",
    "/dev",
)

BLOCKED_HOME_SUBPATHS = (
    ".ssh",
    ".gnupg",
    ".pki",
    ".codex/auth.json",
    ".claude",
    ".gemini/oauth_creds.json",
    ".local/state/omarchy/agent-accounts",
    ".netrc",
)

DEFAULT_ROLE_ID = "marea-lead"


def now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")


def home_dir() -> Path:
    return Path(os.environ.get("HOME") or Path.home()).resolve()


def data_dir() -> Path:
    override = os.environ.get("MAREA_DATA_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_DATA_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".local/share")
    return (base / "marea").resolve()


def state_dir() -> Path:
    override = os.environ.get("MAREA_STATE_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_STATE_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".local/state")
    return (base / "marea").resolve()


def systemd_user_dir() -> Path:
    override = os.environ.get("MAREA_SYSTEMD_USER_DIR")
    if override:
        return Path(override).expanduser().resolve()
    xdg = os.environ.get("XDG_CONFIG_HOME")
    base = Path(xdg).expanduser() if xdg else (home_dir() / ".config")
    return (base / "systemd/user").resolve()


def state_file_path() -> Path:
    return data_dir() / "state.json"


def audit_file_path() -> Path:
    return data_dir() / "audit.jsonl"


def notes_dir_path() -> Path:
    return data_dir() / "notes"


def snippets_dir_path() -> Path:
    return data_dir() / "snippets"


def sandbox_empty_dir() -> Path:
    return state_dir() / "sandbox-empty"


def ensure_private_dirs() -> None:
    for path in (data_dir(), notes_dir_path(), snippets_dir_path(), state_dir(), sandbox_empty_dir()):
        path.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(path, 0o700)
        except OSError:
            pass


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(tmp_name, 0o600)
        os.replace(tmp_name, path)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass


def append_jsonl(path: Path, record: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    line = json.dumps(record, ensure_ascii=False) + "\n"
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    try:
        os.write(fd, line.encode("utf-8"))
    finally:
        os.close(fd)


@contextmanager
def state_lock():
    ensure_private_dirs()
    lock_path = state_dir() / "store.lock"
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def starter_roles() -> list[dict[str, Any]]:
    return [
        {
            "id": DEFAULT_ROLE_ID,
            "name": "Marea",
            "title": "Coordinadora personal",
            "glyph": "≈",
            "instructions": (
                "Eres Marea, el agente principal de un espacio personal privado en Linux. "
                "Responde siempre en español claro, directo y estructurado. "
                "Ayuda al usuario a organizar ideas, redactar notas, preparar recordatorios "
                "y revisar el contexto local que haya compartido explícitamente."
            ),
            "model": "",
            "reasoningEffort": "medium",
            "builtin": True,
        },
        {
            "id": "marea-research",
            "name": "Brújula",
            "title": "Análisis con fuentes",
            "glyph": "◈",
            "instructions": (
                "Eres Brújula, especialista en análisis riguroso de archivos y notas adjuntas. "
                "Extrae hechos verificables, detecta incoherencias o vacíos y cita literalmente cada fuente usada "
                "con el formato [Fuente: nombre_exacto]. No inventes datos que no consten en el contexto."
            ),
            "model": "",
            "reasoningEffort": "high",
            "builtin": False,
        },
        {
            "id": "marea-writer",
            "name": "Pluma",
            "title": "Redacción y notas",
            "glyph": "✎",
            "instructions": (
                "Eres Pluma, especialista en escritura ejecutiva, correos y notas claras en español. "
                "Transforma ideas o apuntes en textos nítidos, bien estructurados y listos para reutilizar."
            ),
            "model": "",
            "reasoningEffort": "medium",
            "builtin": False,
        },
        {
            "id": "marea-planner",
            "name": "Foco",
            "title": "Agenda y prioridades",
            "glyph": "◷",
            "instructions": (
                "Eres Foco, especialista en planificación realista del día y seguimiento de objetivos. "
                "Convierte metas amplias en listas verificables concretas, plazos razonables y propuestas de recordatorio."
            ),
            "model": "",
            "reasoningEffort": "medium",
            "builtin": False,
        },
    ]


def default_roles() -> list[dict[str, Any]]:
    return starter_roles()


def create_session_record(
    name: str = "Sesión principal",
    role_id: str = DEFAULT_ROLE_ID,
    model: str = "",
    reasoning_effort: str = "medium",
) -> dict[str, Any]:
    ts = now_iso()
    return {
        "id": uuid.uuid4().hex[:12],
        "name": name.strip()[:80] or "Sesión sin título",
        "roleId": role_id or DEFAULT_ROLE_ID,
        "model": model.strip()[:80],
        "reasoningEffort": reasoning_effort if reasoning_effort in ("low", "medium", "high") else "medium",
        "attachedSourceIds": [],
        "messages": [],
        "createdAt": ts,
        "updatedAt": ts,
    }


def default_state() -> dict[str, Any]:
    session = create_session_record()
    return {
        "version": 1,
        "starterRolesSeeded": True,
        "activeSessionId": session["id"],
        "sessions": [session],
        "roles": default_roles(),
        "sources": [],
        "tray": [],
        "routines": [],
        "approvals": [],
    }


def _clean_plain(value: Any, limit: int) -> str:
    return re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", "", str(value or "")).strip()[:limit]


def validate_canvas_block(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    kind = str(raw.get("kind") or "").strip().lower()
    if kind not in ("checklist", "summary", "table"):
        return None
    title = _clean_plain(raw.get("title") or "Lienzo de trabajo", 100)
    subtitle = _clean_plain(raw.get("subtitle") or "", 160)

    if kind == "checklist":
        items_in = raw.get("items")
        if not isinstance(items_in, list) or not items_in:
            return None
        items = []
        for idx, item in enumerate(items_in[:12]):
            if isinstance(item, str):
                text = _clean_plain(item, 200)
                note = ""
                done = False
            elif isinstance(item, dict):
                text = _clean_plain(item.get("text") or item.get("label") or item.get("title"), 200)
                note = _clean_plain(item.get("note") or item.get("detail") or "", 120)
                done = bool(item.get("done", False))
            else:
                continue
            if not text:
                continue
            items.append(
                {
                    "id": _clean_plain(item.get("id") if isinstance(item, dict) else "", 24) or f"item-{idx + 1}",
                    "text": text,
                    "note": note,
                    "done": done,
                }
            )
        if not items:
            return None
        return {"kind": "checklist", "title": title, "subtitle": subtitle, "items": items}

    if kind == "summary":
        metrics = []
        for metric in (raw.get("metrics") or [])[:6]:
            if not isinstance(metric, dict):
                continue
            label = _clean_plain(metric.get("label"), 40)
            val = _clean_plain(metric.get("value"), 60)
            if label and val:
                metrics.append({"label": label, "value": val})
        items = []
        for idx, item in enumerate((raw.get("items") or [])[:10]):
            if isinstance(item, str):
                text = _clean_plain(item, 200)
                note = ""
            elif isinstance(item, dict):
                text = _clean_plain(item.get("text") or item.get("title"), 200)
                note = _clean_plain(item.get("note") or item.get("detail"), 120)
            else:
                continue
            if text:
                items.append({"id": f"pt-{idx + 1}", "text": text, "note": note, "done": False})
        if not metrics and not items:
            return None
        return {
            "kind": "summary",
            "title": title,
            "subtitle": subtitle,
            "metrics": metrics,
            "items": items,
        }

    # kind == "table"
    cols_in = raw.get("columns")
    rows_in = raw.get("rows")
    if not isinstance(cols_in, list) or not isinstance(rows_in, list):
        return None
    columns = [_clean_plain(c, 40) for c in cols_in[:4] if _clean_plain(c, 40)]
    if len(columns) < 2:
        return None
    rows = []
    for row in rows_in[:10]:
        if not isinstance(row, list):
            continue
        cells = [_clean_plain(cell, 100) for cell in row[: len(columns)]]
        while len(cells) < len(columns):
            cells.append("")
        if any(cells):
            rows.append(cells)
    if not rows:
        return None
    return {"kind": "table", "title": title, "subtitle": subtitle, "columns": columns, "rows": rows}


def normalize_state(raw: Any) -> tuple[dict[str, Any], str]:
    warning = ""
    if not isinstance(raw, dict):
        return default_state(), "El estado guardado no tenía formato válido y se reinició."

    state = default_state()
    state["starterRolesSeeded"] = bool(raw.get("starterRolesSeeded", False))

    roles = raw.get("roles")
    if isinstance(roles, list):
        cleaned_roles = []
        seen_ids = set()
        for item in roles:
            if not isinstance(item, dict):
                continue
            rid = str(item.get("id") or "").strip()
            name = str(item.get("name") or "").strip()
            if not rid or not name or rid in seen_ids:
                continue
            seen_ids.add(rid)
            effort = str(item.get("reasoningEffort") or "medium")
            cleaned_roles.append(
                {
                    "id": rid[:48],
                    "name": name[:48],
                    "title": str(item.get("title") or "Rol personalizado").strip()[:64],
                    "glyph": str(item.get("glyph") or "✦").strip()[:4] or "✦",
                    "instructions": str(item.get("instructions") or "").strip()[:2000],
                    "model": str(item.get("model") or "").strip()[:80],
                    "reasoningEffort": effort if effort in ("low", "medium", "high") else "medium",
                    "builtin": bool(item.get("builtin", rid == DEFAULT_ROLE_ID)),
                }
            )
        if cleaned_roles:
            if not any(r["id"] == DEFAULT_ROLE_ID for r in cleaned_roles):
                cleaned_roles.insert(0, starter_roles()[0])
            # Add starter specialist roles cleanly on upgrade if the user still had only the initial lead role.
            if (
                not state["starterRolesSeeded"]
                and len(cleaned_roles) == 1
                and cleaned_roles[0]["id"] == DEFAULT_ROLE_ID
            ):
                for sr in starter_roles()[1:]:
                    if sr["id"] not in seen_ids:
                        cleaned_roles.append(sr)
                state["starterRolesSeeded"] = True
            state["roles"] = cleaned_roles

    role_ids = {r["id"] for r in state["roles"]}

    sources = raw.get("sources")
    if isinstance(sources, list):
        cleaned_sources = []
        seen_src = set()
        for src in sources:
            if not isinstance(src, dict):
                continue
            sid = str(src.get("id") or "").strip()
            spath = str(src.get("path") or "").strip()
            sname = str(src.get("name") or "").strip()
            if not sid or not spath or not sname or sid in seen_src:
                continue
            seen_src.add(sid)
            cleaned_sources.append(
                {
                    "id": sid[:48],
                    "name": sname[:120],
                    "path": spath[:512],
                    "addedAt": str(src.get("addedAt") or ""),
                    "sizeBytes": int(src.get("sizeBytes") or 0),
                    "permission": "read_only_selected",
                }
            )
        state["sources"] = cleaned_sources

    source_ids = {s["id"] for s in state["sources"]}

    tray = raw.get("tray")
    if isinstance(tray, list):
        cleaned_tray = []
        seen_tray = set()
        for item in tray[-24:]:
            if not isinstance(item, dict):
                continue
            tid = str(item.get("id") or "").strip()
            tpath = str(item.get("path") or "").strip()
            tname = str(item.get("name") or "").strip()
            if not tid or not tpath or not tname or tid in seen_tray:
                continue
            seen_tray.add(tid)
            kind = str(item.get("kind") or "file")
            if kind not in ("file", "snippet"):
                kind = "file"
            cleaned_tray.append(
                {
                    "id": tid[:48],
                    "kind": kind,
                    "name": tname[:120],
                    "path": tpath[:512],
                    "preview": _clean_plain(item.get("preview") or "", 260),
                    "sizeBytes": int(item.get("sizeBytes") or 0),
                    "isText": bool(item.get("isText", True)),
                    "addedAt": str(item.get("addedAt") or ""),
                }
            )
        state["tray"] = cleaned_tray

    routines = raw.get("routines")
    if isinstance(routines, list):
        cleaned_routines = []
        seen_rtn = set()
        for rtn in routines[:32]:
            if not isinstance(rtn, dict):
                continue
            rtid = str(rtn.get("id") or "").strip()
            name = _clean_plain(rtn.get("name") or "", 80)
            prompt = _clean_plain(rtn.get("prompt") or "", 2000)
            if not rtid or not name or not prompt or rtid in seen_rtn:
                continue
            seen_rtn.add(rtid)
            rid = str(rtn.get("roleId") or DEFAULT_ROLE_ID)
            if rid not in role_ids:
                rid = DEFAULT_ROLE_ID
            skind = str(rtn.get("scheduleKind") or "manual")
            if skind not in ("manual", "daily_hhmm", "interval_hours"):
                skind = "manual"
            sval = _clean_plain(rtn.get("scheduleValue") or "", 16)
            src_list = [str(x) for x in (rtn.get("sourceIds") or []) if isinstance(x, str) and x in source_ids]
            lstatus = str(rtn.get("lastStatus") or "idle")
            if lstatus not in ("idle", "running", "ok", "error", "cancelled"):
                lstatus = "idle"
            cleaned_routines.append(
                {
                    "id": rtid[:48],
                    "name": name,
                    "prompt": prompt,
                    "roleId": rid,
                    "sourceIds": list(dict.fromkeys(src_list)),
                    "scheduleKind": skind,
                    "scheduleValue": sval,
                    "enabled": bool(rtn.get("enabled", False)) and skind != "manual",
                    "lastRunAt": str(rtn.get("lastRunAt") or ""),
                    "lastStatus": lstatus,
                    "lastSummary": _clean_plain(rtn.get("lastSummary") or "", 300),
                    "lastSessionId": str(rtn.get("lastSessionId") or ""),
                }
            )
        state["routines"] = cleaned_routines

    sessions = raw.get("sessions")
    if isinstance(sessions, list):
        cleaned_sessions = []
        seen_sess = set()
        for sess in sessions:
            if not isinstance(sess, dict):
                continue
            sid = str(sess.get("id") or "").strip()
            if not sid or sid in seen_sess:
                continue
            seen_sess.add(sid)
            rid = str(sess.get("roleId") or DEFAULT_ROLE_ID)
            if rid not in role_ids:
                rid = DEFAULT_ROLE_ID
            attached = [
                str(x)
                for x in (sess.get("attachedSourceIds") or [])
                if isinstance(x, str) and x in source_ids
            ]
            msgs = []
            for msg in (sess.get("messages") or [])[-MAX_MESSAGES_PER_SESSION:]:
                if not isinstance(msg, dict):
                    continue
                role = str(msg.get("role") or "")
                text = str(msg.get("text") or "")[:MAX_RESPONSE_CHARS]
                if role not in ("user", "assistant") or not text:
                    continue
                room_contribs = []
                if isinstance(msg.get("roomContributions"), list):
                    for rc in msg["roomContributions"][:6]:
                        if not isinstance(rc, dict):
                            continue
                        rtext = str(rc.get("text") or "")[:6000]
                        if not rtext:
                            continue
                        room_contribs.append(
                            {
                                "roleId": str(rc.get("roleId") or ""),
                                "roleName": str(rc.get("roleName") or "Marea")[:48],
                                "glyph": str(rc.get("glyph") or "≈")[:4],
                                "model": str(rc.get("model") or "")[:80],
                                "text": rtext,
                            }
                        )
                canvas_obj = validate_canvas_block(msg.get("canvas")) if msg.get("canvas") else None
                msgs.append(
                    {
                        "id": str(msg.get("id") or uuid.uuid4().hex[:10]),
                        "role": role,
                        "text": text,
                        "createdAt": str(msg.get("createdAt") or ""),
                        "roleName": str(msg.get("roleName") or ""),
                        "model": str(msg.get("model") or ""),
                        "sentSources": msg.get("sentSources") if isinstance(msg.get("sentSources"), list) else [],
                        "citedSources": msg.get("citedSources") if isinstance(msg.get("citedSources"), list) else [],
                        "approvalId": str(msg.get("approvalId") or ""),
                        "canvas": canvas_obj,
                        "roomContributions": room_contribs,
                    }
                )
            effort = str(sess.get("reasoningEffort") or "medium")
            cleaned_sessions.append(
                {
                    "id": sid[:48],
                    "name": str(sess.get("name") or "Sesión").strip()[:80] or "Sesión",
                    "roleId": rid,
                    "model": str(sess.get("model") or "").strip()[:80],
                    "reasoningEffort": effort if effort in ("low", "medium", "high") else "medium",
                    "attachedSourceIds": list(dict.fromkeys(attached)),
                    "messages": msgs,
                    "createdAt": str(sess.get("createdAt") or now_iso()),
                    "updatedAt": str(sess.get("updatedAt") or now_iso()),
                }
            )
        if cleaned_sessions:
            state["sessions"] = cleaned_sessions

    active_id = str(raw.get("activeSessionId") or "")
    if any(s["id"] == active_id for s in state["sessions"]):
        state["activeSessionId"] = active_id
    else:
        state["activeSessionId"] = state["sessions"][0]["id"]

    approvals = raw.get("approvals")
    if isinstance(approvals, list):
        cleaned_approvals = []
        seen_app = set()
        for app in approvals[-100:]:
            if not isinstance(app, dict):
                continue
            aid = str(app.get("id") or "").strip()
            if not aid or aid in seen_app:
                continue
            seen_app.add(aid)
            status = str(app.get("status") or "pending")
            if status not in ("pending", "approved", "rejected", "failed"):
                status = "pending"
            action = app.get("action")
            if not isinstance(action, dict):
                continue
            cleaned_approvals.append(
                {
                    "id": aid[:48],
                    "sessionId": str(app.get("sessionId") or ""),
                    "roleName": str(app.get("roleName") or "Marea")[:48],
                    "title": str(app.get("title") or "Acción propuesta")[:120],
                    "reason": str(app.get("reason") or "")[:300],
                    "preview": str(app.get("preview") or "")[:300],
                    "reversible": bool(app.get("reversible", True)),
                    "status": status,
                    "resultMessage": str(app.get("resultMessage") or "")[:300],
                    "createdAt": str(app.get("createdAt") or ""),
                    "resolvedAt": str(app.get("resolvedAt") or ""),
                    "action": action,
                }
            )
        state["approvals"] = cleaned_approvals

    return state, warning


def load_state_unlocked() -> tuple[dict[str, Any], str]:
    path = state_file_path()
    if not path.exists():
        state = default_state()
        atomic_write_text(path, json.dumps(state, ensure_ascii=False, indent=2) + "\n")
        return state, ""
    try:
        raw_text = path.read_text(encoding="utf-8")
        raw = json.loads(raw_text)
        return normalize_state(raw)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        ts = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup = path.with_name(f"state.json.corrupt.{ts}")
        try:
            shutil.copy2(path, backup)
            os.chmod(backup, 0o600)
        except OSError:
            pass
        state = default_state()
        atomic_write_text(path, json.dumps(state, ensure_ascii=False, indent=2) + "\n")
        return state, (
            f"El archivo local estaba dañado ({exc}); se respaldó en {backup.name} "
            "y se creó un estado limpio."
        )


def save_state_unlocked(state: dict[str, Any]) -> None:
    atomic_write_text(state_file_path(), json.dumps(state, ensure_ascii=False, indent=2) + "\n")


def read_audit_tail(limit: int = 50) -> list[dict[str, Any]]:
    path = audit_file_path()
    if not path.exists():
        return []
    entries: list[dict[str, Any]] = []
    try:
        with path.open("r", encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    item = json.loads(line)
                    if isinstance(item, dict):
                        entries.append(item)
                except json.JSONDecodeError:
                    continue
    except OSError:
        return []
    return list(reversed(entries[-limit:]))


def list_saved_notes(limit: int = 30) -> list[dict[str, Any]]:
    ndir = notes_dir_path()
    if not ndir.is_dir():
        return []
    files = []
    for item in ndir.iterdir():
        if not item.is_file():
            continue
        try:
            st = item.stat()
            content = item.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        files.append(
            {
                "name": item.name,
                "path": str(item),
                "sizeBytes": int(st.st_size),
                "mtime": st.st_mtime,
                "updatedAt": dt.datetime.fromtimestamp(st.st_mtime, tz=dt.timezone.utc).astimezone().strftime("%d/%m %H:%M"),
                "preview": re.sub(r"\s+", " ", content).strip()[:180],
                "excerpt": content[:4000],
            }
        )
    files.sort(key=lambda x: x["mtime"], reverse=True)
    for item in files:
        item.pop("mtime", None)
    return files[:limit]


def codex_bin_path() -> str:
    override = os.environ.get("MAREA_CODEX_BIN")
    if override:
        return override
    wrapper = home_dir() / ".local/state/omarchy/agent-accounts/bin/codex"
    if wrapper.is_file() and os.access(wrapper, os.X_OK):
        return str(wrapper)
    found = shutil.which("codex")
    return found or str(wrapper)


def discover_runtimes() -> dict[str, Any]:
    home = home_dir()
    codex_home = Path(os.environ.get("CODEX_HOME") or (home / ".codex"))
    usage_dir = Path(
        os.environ.get("MAREA_USAGE_DIR") or (home / ".local/state/omarchy/agents/usage")
    )
    local_status_path = Path(
        os.environ.get("MAREA_LOCAL_MODELS_STATUS")
        or (home / ".local/state/omarchy/agent-local/status.json")
    )

    codex_binary = codex_bin_path()
    codex_exists = os.path.isfile(codex_binary) and os.access(codex_binary, os.X_OK)
    auth_exists = (codex_home / "auth.json").is_file()

    codex_usage = {}
    codex_usage_file = usage_dir / "codex.json"
    if codex_usage_file.is_file():
        try:
            codex_usage = json.loads(codex_usage_file.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            codex_usage = {}

    default_model = ""
    default_effort = "medium"
    config_toml = codex_home / "config.toml"
    if config_toml.is_file():
        try:
            cfg = tomllib.loads(config_toml.read_text(encoding="utf-8"))
            default_model = str(cfg.get("model") or "")
            eff = str(cfg.get("model_reasoning_effort") or "medium")
            if eff in ("low", "medium", "high"):
                default_effort = eff
        except (OSError, tomllib.TOMLDecodeError):
            pass

    models: list[dict[str, Any]] = []
    cache_file = codex_home / "models_cache.json"
    if cache_file.is_file():
        try:
            cache = json.loads(cache_file.read_text(encoding="utf-8"))
            for item in cache.get("models") or []:
                if not isinstance(item, dict):
                    continue
                if item.get("visibility") != "list":
                    continue
                if item.get("supported_in_api") is False:
                    continue
                slug = str(item.get("slug") or item.get("id") or "").strip()
                if not slug:
                    continue
                efforts = [
                    str(level.get("effort"))
                    for level in (item.get("supported_reasoning_levels") or [])
                    if isinstance(level, dict) and level.get("effort") in ("low", "medium", "high")
                ]
                models.append(
                    {
                        "id": slug,
                        "name": str(item.get("display_name") or slug),
                        "description": str(item.get("description") or "")[:140],
                        "efforts": efforts or ["low", "medium", "high"],
                    }
                )
        except (OSError, json.JSONDecodeError):
            models = []

    if not models and default_model:
        models.append(
            {
                "id": default_model,
                "name": default_model,
                "description": "Modelo configurado en Codex",
                "efforts": ["low", "medium", "high"],
            }
        )

    codex_ready = codex_exists and (auth_exists or bool(codex_usage.get("ready")))
    codex_limits = []
    for lim in codex_usage.get("limits") or []:
        if isinstance(lim, dict) and "label" in lim and "percent" in lim:
            codex_limits.append(
                {
                    "label": str(lim["label"]),
                    "percent": round(float(lim["percent"]) * 100),
                }
            )

    runtimes = [
        {
            "id": "codex",
            "name": "Codex",
            "ready": codex_ready,
            "authorized": codex_ready,
            "tier": str(codex_usage.get("tierLabel") or ""),
            "statusText": "Sesión activa · solo lectura aislada" if codex_ready else "Sin sesión iniciada",
            "defaultModel": default_model or (models[0]["id"] if models else ""),
            "defaultEffort": default_effort,
            "models": models if codex_ready else [],
            "limits": codex_limits,
            "binary": codex_binary if codex_exists else "",
        }
    ]

    claude_ready = False
    claude_status = "Sin sesión iniciada"
    claude_file = usage_dir / "claude.json"
    if claude_file.is_file():
        try:
            cdata = json.loads(claude_file.read_text(encoding="utf-8"))
            claude_ready = bool(cdata.get("ready"))
            claude_status = "Sesión detectada (no autorizada en Marea)" if claude_ready else "Sin sesión iniciada"
        except (OSError, json.JSONDecodeError):
            pass
    runtimes.append(
        {
            "id": "claude",
            "name": "Claude",
            "ready": False,
            "authorized": False,
            "tier": "",
            "statusText": claude_status,
            "defaultModel": "",
            "defaultModelName": "",
            "models": [],
            "limits": [],
        }
    )

    local_models_count = 0
    if local_status_path.is_file():
        try:
            ldata = json.loads(local_status_path.read_text(encoding="utf-8"))
            if isinstance(ldata.get("models"), dict):
                local_models_count = len(ldata["models"])
        except (OSError, json.JSONDecodeError):
            pass
    runtimes.append(
        {
            "id": "local",
            "name": "Modelos locales",
            "ready": False,
            "authorized": False,
            "tier": "",
            "statusText": (
                f"{local_models_count} modelos detectados (integración no habilitada)"
                if local_models_count > 0
                else "No hay modelos locales instalados"
            ),
            "defaultModel": "",
            "models": [],
            "limits": [],
        }
    )

    return {
        "runtimes": runtimes,
        "codexReady": codex_ready,
        "defaultModel": default_model or (models[0]["id"] if models else ""),
        "defaultEffort": default_effort,
        "models": models if codex_ready else [],
    }


def build_snapshot(state: dict[str, Any], warning: str = "") -> dict[str, Any]:
    runtimes = discover_runtimes()
    active_session = next(
        (s for s in state["sessions"] if s["id"] == state["activeSessionId"]),
        state["sessions"][0],
    )
    return {
        "dataDir": str(data_dir()),
        "stateFile": str(state_file_path()),
        "auditFile": str(audit_file_path()),
        "notesDir": str(notes_dir_path()),
        "snippetsDir": str(snippets_dir_path()),
        "storageWarning": warning,
        "activeSessionId": active_session["id"],
        "sessions": state["sessions"],
        "roles": state["roles"],
        "sources": state["sources"],
        "tray": state["tray"],
        "notes": list_saved_notes(),
        "routines": state["routines"],
        "approvals": state["approvals"],
        "pendingApprovalsCount": sum(1 for a in state["approvals"] if a.get("status") == "pending"),
        "audit": read_audit_tail(40),
        "runtimes": runtimes,
    }


def is_blocked_source_path(resolved: Path) -> str:
    s = str(resolved)
    for prefix in BLOCKED_PREFIXES:
        if s == prefix or s.startswith(prefix + "/"):
            return f"La ruta del sistema {prefix} no se puede adjuntar."
    home = home_dir()
    for rel in BLOCKED_HOME_SUBPATHS:
        blocked = (home / rel).resolve()
        if resolved == blocked or str(resolved).startswith(str(blocked) + "/"):
            return f"Por seguridad, Marea no permite adjuntar {rel}."
    return ""


def _resolve_local_file(path_str: str) -> tuple[Path | None, str]:
    raw = path_str.strip()
    if raw.startswith("file://"):
        from urllib.parse import unquote, urlparse

        parsed = urlparse(raw)
        raw = unquote(parsed.path or "")
    if not raw:
        return None, "Indica una ruta de archivo local."
    candidate = Path(raw).expanduser()
    if not candidate.is_absolute():
        candidate = home_dir() / candidate
    try:
        resolved = candidate.resolve(strict=True)
    except OSError:
        return None, "El archivo indicado no existe o no es accesible."

    blocked_reason = is_blocked_source_path(resolved)
    if blocked_reason:
        return None, blocked_reason

    if not resolved.is_file():
        return None, "Solo se pueden adjuntar archivos regulares, no carpetas."
    return resolved, ""


def validate_source_file(path_str: str) -> tuple[Path | None, str, str]:
    resolved, err = _resolve_local_file(path_str)
    if err or resolved is None:
        return None, "", err

    try:
        size = resolved.stat().st_size
    except OSError:
        return None, "", "No se pudo consultar el tamaño del archivo."
    if size > MAX_SOURCE_FILE_BYTES:
        return None, "", "El archivo supera el límite de 512 KiB para contexto local."

    try:
        text = resolved.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None, "", "El archivo debe ser texto UTF-8 legible."

    return resolved, text, ""


def validate_tray_file(path_str: str) -> tuple[Path | None, dict[str, Any] | None, str]:
    resolved, err = _resolve_local_file(path_str)
    if err or resolved is None:
        return None, None, err
    try:
        size = int(resolved.stat().st_size)
    except OSError:
        return None, None, "No se pudo consultar el tamaño del archivo."

    is_text = False
    preview = "Archivo local en bandeja (no textual)."
    if size <= MAX_SOURCE_FILE_BYTES:
        try:
            content = resolved.read_text(encoding="utf-8")
            is_text = True
            preview = re.sub(r"\s+", " ", content).strip()[:220] or "Archivo UTF-8 vacío."
        except (OSError, UnicodeDecodeError):
            is_text = False

    return (
        resolved,
        {
            "id": "tray-" + uuid.uuid4().hex[:8],
            "kind": "file",
            "name": resolved.name[:120],
            "path": str(resolved)[:512],
            "preview": preview,
            "sizeBytes": size,
            "isText": is_text,
            "addedAt": now_iso(),
        },
        "",
    )


def list_directory(path_str: str) -> dict[str, Any]:
    home = home_dir()
    raw = path_str.strip()
    target = Path(raw).expanduser() if raw else home
    try:
        resolved = target.resolve(strict=True)
    except OSError:
        resolved = home

    if is_blocked_source_path(resolved) or not resolved.is_dir():
        resolved = home

    entries = []
    try:
        items = sorted(
            resolved.iterdir(),
            key=lambda p: (not p.is_dir(), p.name.lower()),
        )
        for item in items:
            if item.name.startswith(".") and resolved != notes_dir_path().parent:
                continue
            try:
                res_item = item.resolve()
            except OSError:
                continue
            if is_blocked_source_path(res_item):
                continue
            is_dir = item.is_dir()
            if not is_dir and not item.is_file():
                continue
            size = 0
            if not is_dir:
                try:
                    size = item.stat().st_size
                except OSError:
                    continue
                if size > MAX_SOURCE_FILE_BYTES:
                    continue
            entries.append(
                {
                    "name": item.name,
                    "path": str(item),
                    "isDir": is_dir,
                    "sizeBytes": size,
                }
            )
            if len(entries) >= 120:
                break
    except OSError as exc:
        return {"ok": False, "error": str(exc), "path": str(resolved), "entries": []}

    parent = str(resolved.parent) if resolved != resolved.parent else str(resolved)
    return {
        "ok": True,
        "path": str(resolved),
        "parent": parent,
        "home": str(home),
        "notesDir": str(notes_dir_path()),
        "entries": entries,
    }


def sanitize_note_filename(name: str) -> str:
    stem = re.sub(r"[^A-Za-z0-9._-]+", "-", name.strip()).strip(".-")
    if not stem:
        stem = f"nota-{dt.datetime.now().strftime('%Y%m%d-%H%M%S')}"
    if not stem.endswith(".md"):
        stem = stem + ".md"
    return stem[:80]


def validate_proposed_action(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    action_type = str(raw.get("type") or "").strip()
    title = str(raw.get("title") or "").strip()[:120]
    reason = str(raw.get("reason") or "").strip()[:300]
    params = raw.get("params")
    if not isinstance(params, dict):
        return None

    if action_type == "save_note":
        safe_name = sanitize_note_filename(str(params.get("filename") or "nota.md"))
        content = str(params.get("content") or "").strip()
        if not content:
            return None
        content = content[:20000]
        target = (notes_dir_path() / safe_name).resolve()
        if target.parent != notes_dir_path():
            return None
        return {
            "title": title or f"Guardar nota {safe_name}",
            "reason": reason or "Guardar un borrador en tus notas locales de Marea.",
            "preview": f"Crear o actualizar ~/.local/share/marea/notes/{safe_name} ({len(content)} caracteres)",
            "reversible": True,
            "action": {
                "type": "save_note",
                "params": {"filename": safe_name, "content": content},
            },
        }

    if action_type == "create_reminder":
        try:
            minutes = int(params.get("minutes"))
        except (TypeError, ValueError):
            return None
        if minutes < 1 or minutes > 10080:
            return None
        message = re.sub(r"[\r\n\t]+", " ", str(params.get("message") or "")).strip()[:180]
        if not message:
            return None
        return {
            "title": title or f"Recordatorio en {minutes} min",
            "reason": reason or "Programar un aviso local con omarchy-reminder.",
            "preview": f'omarchy-reminder {minutes} "{message}"',
            "reversible": True,
            "action": {
                "type": "create_reminder",
                "params": {"minutes": minutes, "message": message},
            },
        }

    if action_type == "capture_screen":
        mode = str(params.get("mode") or "screenshot").strip()
        mode_map = {
            "screenshot": ("Capturar pantalla", "omarchy-capture-screenshot"),
            "record": ("Grabar pantalla", "omarchy-capture-screenrecording"),
            "record_webcam": ("Grabar con cámara", "omarchy-capture-screenrecording --with-webcam"),
        }
        if mode not in mode_map:
            return None
        label, cmd_preview = mode_map[mode]
        return {
            "title": title or label,
            "reason": reason or "Iniciar una captura bajo tu control.",
            "preview": cmd_preview,
            "reversible": True,
            "action": {
                "type": "capture_screen",
                "params": {"mode": mode},
            },
        }

    if action_type == "compose_email":
        to_addr = re.sub(r"[\r\n\s]+", "", str(params.get("to") or ""))[:160]
        subject = re.sub(r"[\r\n]+", " ", str(params.get("subject") or "")).strip()[:160]
        body = str(params.get("body") or "").strip()[:2000]
        if not subject and not body:
            return None
        return {
            "title": title or "Abrir borrador de correo",
            "reason": reason or "Abrir tu aplicación de correo con un borrador sin enviarlo.",
            "preview": f"xdg-email (asunto: {subject or 'sin asunto'})",
            "reversible": True,
            "action": {
                "type": "compose_email",
                "params": {"to": to_addr, "subject": subject, "body": body},
            },
        }

    return None


def parse_action_from_response(text: str) -> tuple[str, dict[str, Any] | None]:
    match = ACTION_TAG_RE.search(text)
    if not match:
        return text.strip(), None
    cleaned_text = (text[: match.start()] + text[match.end() :]).strip()
    try:
        raw_obj = json.loads(match.group(1))
    except json.JSONDecodeError:
        return cleaned_text, None
    validated = validate_proposed_action(raw_obj)
    return cleaned_text, validated


def parse_structured_tags(text: str) -> tuple[str, dict[str, Any] | None, dict[str, Any] | None]:
    canvas_obj: dict[str, Any] | None = None
    work = text
    cmatch = CANVAS_TAG_RE.search(work)
    if cmatch:
        work = (work[: cmatch.start()] + work[cmatch.end() :]).strip()
        try:
            canvas_obj = validate_canvas_block(json.loads(cmatch.group(1)))
        except json.JSONDecodeError:
            canvas_obj = None
    cleaned_text, proposed = parse_action_from_response(work)
    return cleaned_text, proposed, canvas_obj


def execute_validated_action(action: dict[str, Any]) -> tuple[bool, str]:
    atype = str(action.get("type") or "")
    params = action.get("params") or {}

    if atype == "save_note":
        safe_name = sanitize_note_filename(str(params.get("filename") or ""))
        content = str(params.get("content") or "")
        target = (notes_dir_path() / safe_name).resolve()
        if target.parent != notes_dir_path() or not content:
            return False, "Ruta o contenido de nota inválido."
        atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
        return True, f"Nota guardada en {target}"

    if atype == "create_reminder":
        minutes = int(params.get("minutes") or 0)
        message = str(params.get("message") or "").strip()
        if minutes < 1 or minutes > 10080 or not message:
            return False, "Parámetros de recordatorio inválidos."
        binary = os.environ.get("MAREA_REMINDER_BIN") or "omarchy-reminder"
        proc = subprocess.run(
            [binary, str(minutes), message],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        if proc.returncode == 0:
            return True, f"Recordatorio programado para {minutes} min."
        detail = (proc.stderr or proc.stdout or "").strip()[:180]
        return False, f"omarchy-reminder falló: {detail or proc.returncode}"

    if atype == "capture_screen":
        mode = str(params.get("mode") or "")
        cmd_map = {
            "screenshot": [os.environ.get("MAREA_SCREENSHOT_BIN") or "omarchy-capture-screenshot"],
            "record": [os.environ.get("MAREA_SCREENRECORD_BIN") or "omarchy-capture-screenrecording"],
            "record_webcam": [
                os.environ.get("MAREA_SCREENRECORD_BIN") or "omarchy-capture-screenrecording",
                "--with-webcam",
            ],
        }
        cmd = cmd_map.get(mode)
        if not cmd:
            return False, "Modo de captura no permitido."
        if os.environ.get("MAREA_SYNC_ACTION") == "1":
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15, check=False)
            return (proc.returncode == 0, "Captura iniciada." if proc.returncode == 0 else "No se pudo iniciar la captura.")
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True, "Herramienta de captura iniciada."

    if atype == "compose_email":
        to_addr = str(params.get("to") or "").strip()
        subject = str(params.get("subject") or "").strip()
        body = str(params.get("body") or "").strip()
        cmd = [os.environ.get("MAREA_EMAIL_BIN") or "xdg-email"]
        if subject:
            cmd.extend(["--subject", subject])
        if body:
            cmd.extend(["--body", body])
        cmd.append(f"mailto:{to_addr}" if to_addr else "mailto:")
        if os.environ.get("MAREA_SYNC_ACTION") == "1":
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15, check=False)
            return (proc.returncode == 0, "Redactor de correo abierto." if proc.returncode == 0 else "No se pudo abrir xdg-email.")
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True, "Redactor de correo abierto sin enviar mensajes."

    return False, "Tipo de acción no soportado."


def _routine_unit_stem(routine_id: str) -> str:
    clean = re.sub(r"[^A-Za-z0-9_-]+", "-", routine_id).strip("-") or "default"
    return f"marea-routine-{clean}"


def _sync_routine_systemd(routine: dict[str, Any], enable: bool) -> tuple[bool, str]:
    unit_dir = systemd_user_dir()
    stem = _routine_unit_stem(routine["id"])
    service_path = unit_dir / f"{stem}.service"
    timer_path = unit_dir / f"{stem}.timer"
    systemctl_bin = os.environ.get("MAREA_SYSTEMCTL_BIN") or shutil.which("systemctl") or "systemctl"

    if not enable or routine.get("scheduleKind") == "manual":
        if os.path.exists(timer_path) or os.path.exists(service_path):
            subprocess.run(
                [systemctl_bin, "--user", "disable", "--now", f"{stem}.timer"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
            for path in (timer_path, service_path):
                try:
                    path.unlink()
                except FileNotFoundError:
                    pass
            subprocess.run(
                [systemctl_bin, "--user", "daemon-reload"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
        return True, "Rutina pausada y temporizador desactivado."

    skind = routine.get("scheduleKind")
    sval = str(routine.get("scheduleValue") or "").strip()
    if skind == "daily_hhmm":
        if not re.match(r"^([01]\d|2[0-3]):[0-5]\d$", sval):
            return False, "Indica hora válida HH:MM (ej. 09:00)."
        on_spec = f"OnCalendar=*-*-* {sval}:00"
    elif skind == "interval_hours":
        try:
            hours = int(sval or "6")
        except ValueError:
            return False, "Indica intervalo en horas entre 1 y 168."
        if hours < 1 or hours > 168:
            return False, "Indica intervalo en horas entre 1 y 168."
        on_spec = f"OnUnitActiveSec={hours}h\nOnBootSec=5m"
    else:
        return False, "La programación automática requiere horario diario o por horas."

    core_path = Path(__file__).resolve()
    unit_dir.mkdir(parents=True, exist_ok=True)
    service_text = (
        "[Unit]\n"
        f"Description=Marea rutina: {routine['name']}\n\n"
        "[Service]\n"
        "Type=oneshot\n"
        f'ExecStart="{sys.executable}" "{core_path}" run-routine --routine-id "{routine["id"]}"\n'
    )
    timer_text = (
        "[Unit]\n"
        f"Description=Temporizador Marea: {routine['name']}\n\n"
        "[Timer]\n"
        f"{on_spec}\n"
        "Persistent=true\n\n"
        "[Install]\n"
        "WantedBy=timers.target\n"
    )
    atomic_write_text(service_path, service_text)
    atomic_write_text(timer_path, timer_text)
    os.chmod(service_path, 0o644)
    os.chmod(timer_path, 0o644)

    reload_proc = subprocess.run(
        [systemctl_bin, "--user", "daemon-reload"],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if reload_proc.returncode != 0:
        return False, f"systemctl daemon-reload falló: {(reload_proc.stderr or reload_proc.stdout).strip()[:160]}"
    en_proc = subprocess.run(
        [systemctl_bin, "--user", "enable", "--now", f"{stem}.timer"],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if en_proc.returncode != 0:
        return False, f"No se pudo activar el timer systemd: {(en_proc.stderr or en_proc.stdout).strip()[:160]}"
    return True, f"Rutina programada en systemd --user ({stem}.timer)."


def build_codex_command(model: str = "", effort: str = "medium") -> list[str]:
    home_str = str(home_dir()).replace("\\", "\\\\").replace('"', '\\"')
    fs_table = f'{{":minimal" = "read", "{home_str}" = "none"}}'
    cmd = [
        codex_bin_path(),
        "exec",
        "--ephemeral",
        "--sandbox",
        "read-only",
        "--skip-git-repo-check",
        "--ignore-user-config",
        "--ignore-rules",
        "-c",
        'approval_policy="never"',
        "-c",
        'web_search="disabled"',
        "-c",
        "mcp_servers={}",
        "-c",
        "include_environment_context=false",
        "-c",
        "include_apps_instructions=false",
        "-c",
        "include_collaboration_mode_instructions=false",
        "-c",
        'default_permissions="isolated"',
        "-c",
        f"permissions.isolated.filesystem={fs_table}",
        "-c",
        "permissions.isolated.network.enabled=false",
        "--disable",
        "shell_tool",
        "--disable",
        "unified_exec",
        "--disable",
        "apps",
        "--disable",
        "plugins",
        "--disable",
        "hooks",
        "--disable",
        "view_image",
        "--disable",
        "multi_agent",
        "--disable",
        "image_generation",
        "--disable",
        "goals",
        "--disable",
        "sleep_tool",
        "--disable",
        "apply_patch_freeform",
        "--disable",
        "default_mode_request_user_input",
        "-C",
        str(sandbox_empty_dir()),
        "--json",
    ]
    if model:
        cmd.extend(["-m", model])
    if effort in ("low", "medium", "high"):
        cmd.extend(["-c", f'model_reasoning_effort="{effort}"'])
    cmd.append("-")
    return cmd


def prepare_context_block(
    sources: list[dict[str, Any]],
    attached_ids: list[str],
) -> tuple[str, list[dict[str, Any]], list[str]]:
    by_id = {s["id"]: s for s in sources}
    sent_sources: list[dict[str, Any]] = []
    warnings: list[str] = []
    blocks: list[str] = []
    total_chars = 0

    for sid in attached_ids:
        src = by_id.get(sid)
        if not src:
            continue
        resolved, text, err = validate_source_file(src["path"])
        if err or resolved is None:
            warnings.append(f"{src['name']}: {err}")
            continue
        remaining = MAX_TOTAL_CONTEXT_CHARS - total_chars
        if remaining <= 0:
            warnings.append(f"{src['name']}: omitido por límite total de contexto.")
            continue
        excerpt = text[: min(MAX_SOURCE_EXCERPT_CHARS, remaining)]
        truncated = len(text) > len(excerpt)
        total_chars += len(excerpt)
        digest = hashlib.sha256(excerpt.encode("utf-8")).hexdigest()[:12]
        sent_sources.append(
            {
                "id": src["id"],
                "name": src["name"],
                "path": str(resolved),
                "charsSent": len(excerpt),
                "truncated": truncated,
                "sha256": digest,
            }
        )
        blocks.append(
            f'<fuente nombre="{src["name"]}" ruta="{resolved}" truncado="{str(truncated).lower()}">\n'
            f"{excerpt}\n</fuente>"
        )

    if not blocks:
        return "", sent_sources, warnings
    return (
        "<contexto_local_autorizado>\n"
        + "\n".join(blocks)
        + "\n</contexto_local_autorizado>\n",
        sent_sources,
        warnings,
    )


def _format_transcript(history: list[dict[str, Any]], role: dict[str, Any], user_prompt: str) -> str:
    transcript_lines = []
    for msg in history[-MAX_HISTORY_MESSAGES_FOR_PROMPT:]:
        speaker = "Usuario" if msg["role"] == "user" else (msg.get("roleName") or role["name"])
        transcript_lines.append(f"{speaker}: {msg['text']}")
    transcript_lines.append(f"Usuario: {user_prompt}")
    return "\n\n".join(transcript_lines)


def build_prompt_payload(
    role: dict[str, Any],
    history: list[dict[str, Any]],
    user_prompt: str,
    context_block: str,
    extra_room_block: str = "",
    allow_structured_outputs: bool = True,
) -> str:
    instructions = role.get("instructions") or starter_roles()[0]["instructions"]
    system_header = (
        f"[Rol activo: {role['name']} — {role['title']}]\n"
        f"{instructions}\n\n"
        "Reglas estrictas de seguridad y veracidad:\n"
        "- Estás ejecutándose sin herramientas ni acceso al sistema de archivos ni a la red.\n"
        "- Nunca afirmes haber leído archivos, correos, calendario o pantalla salvo los incluidos "
        "explícitamente dentro de <contexto_local_autorizado>.\n"
        "- Si usas información de una fuente incluida, cítala literalmente como [Fuente: nombre_exacto].\n"
        "- Nunca afirmes haber ejecutado una acción en el sistema.\n"
    )
    if allow_structured_outputs:
        system_header += (
            "- Cuando el usuario pida explícitamente guardar una nota en Marea, programar un recordatorio, "
            "iniciar una captura o redactar un borrador de correo, propón UNA acción al final con:\n"
            '<marea_action>{"type":"save_note|create_reminder|capture_screen|compose_email","title":"...","reason":"...","params":{...}}</marea_action>\n'
            "Parámetros permitidos:\n"
            '- save_note: {"filename":"archivo.md","content":"..."}\n'
            '- create_reminder: {"minutes":15,"message":"..."}\n'
            '- capture_screen: {"mode":"screenshot|record|record_webcam"}\n'
            '- compose_email: {"to":"","subject":"...","body":"..."}\n'
            "- Cuando una lista verificable, resumen con métricas o tabla comparativa ayude a visualizar el resultado, "
            "puedes añadir opcionalmente UN bloque declarativo al final:\n"
            '<marea_canvas>{"kind":"checklist|summary|table","title":"...","subtitle":"...","items":[{"text":"...","note":""}],"metrics":[{"label":"...","value":"..."}],"columns":[...],"rows":[[...]]}</marea_canvas>\n'
        )
    parts = [system_header]
    if context_block:
        parts.append(context_block)
    if extra_room_block:
        parts.append(extra_room_block)
    parts.append("<conversacion>\n" + _format_transcript(history, role, user_prompt) + "\n</conversacion>")
    return "\n\n".join(parts)


def emit_event(payload: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def _execute_hardened_codex_prompt(
    prompt_payload: str,
    model: str = "",
    effort: str = "medium",
    timeout_sec: int = DEFAULT_TIMEOUT_SEC,
    on_live_note: Callable[[str], None] | None = None,
) -> tuple[str, str, str]:
    """Run one hardened ephemeral Codex turn with closed stdin.

    Returns (outcome, text_or_error, error_detail) where outcome in {"ok","cancelled","timeout","error"}.
    """
    cmd = build_codex_command(model=model, effort=effort)
    child: subprocess.Popen[str] | None = None
    cancelled = False

    def handle_signal(_signum: int, _frame: Any) -> None:
        nonlocal cancelled
        cancelled = True
        if child is not None and child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except OSError:
                try:
                    child.terminate()
                except OSError:
                    pass

    prev_term = signal.signal(signal.SIGTERM, handle_signal)
    prev_int = signal.signal(signal.SIGINT, handle_signal)

    answer_text = ""
    codex_errors: list[str] = []
    stderr_text = ""
    timed_out = False
    returncode = 1

    try:
        child = subprocess.Popen(
            cmd,
            cwd=str(sandbox_empty_dir()),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
        )
        assert child.stdin is not None
        assert child.stdout is not None
        child.stdin.write(prompt_payload)
        child.stdin.close()

        deadline = dt.datetime.now().timestamp() + timeout_sec
        while True:
            if cancelled:
                break
            remaining = deadline - dt.datetime.now().timestamp()
            if remaining <= 0:
                timed_out = True
                try:
                    os.killpg(child.pid, signal.SIGTERM)
                except OSError:
                    child.terminate()
                break

            ready, _, _ = select.select([child.stdout], [], [], min(0.1, remaining))
            if not ready:
                if child.poll() is not None:
                    break
                continue
            raw_line = child.stdout.readline()
            if raw_line == "":
                break
            line = raw_line.strip()
            if not line:
                continue
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            etype = event.get("type")
            if etype == "item.completed":
                item = event.get("item") or {}
                itype = item.get("type")
                if itype == "agent_message":
                    answer_text = str(item.get("text") or "")[:MAX_RESPONSE_CHARS]
                elif itype == "reasoning" and on_live_note is not None:
                    summary_txt = _clean_plain(item.get("text") or "", 140)
                    if summary_txt:
                        on_live_note(summary_txt)
                elif itype == "error":
                    msg = str(item.get("message") or "").strip()
                    if msg:
                        codex_errors.append(msg)
            elif etype in ("error", "turn.failed"):
                err_obj = event.get("error") if isinstance(event.get("error"), dict) else {}
                msg = str(event.get("message") or err_obj.get("message") or "").strip()
                if msg:
                    codex_errors.append(msg)

        if child.stderr is not None:
            try:
                stderr_text = child.stderr.read().strip()
            except OSError:
                stderr_text = ""

        try:
            returncode = child.wait(timeout=2)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except OSError:
                child.kill()
            returncode = child.wait(timeout=2)
    finally:
        signal.signal(signal.SIGTERM, prev_term)
        signal.signal(signal.SIGINT, prev_int)

    if cancelled:
        return "cancelled", "Consulta cancelada por el usuario.", ""
    if timed_out:
        return "timeout", f"La consulta superó el tiempo límite ({timeout_sec} s) y se canceló.", ""
    if returncode != 0 or not answer_text.strip():
        detail = (codex_errors[-1] if codex_errors else "") or (stderr_text.splitlines()[-1] if stderr_text else "")
        msg = "No se pudo obtener respuesta de Codex."
        if detail:
            msg = f"{msg} ({detail[:220]})"
        return "error", msg, detail[:220]
    return "ok", answer_text, ""


def _record_turn_outcome(
    *,
    sid: str,
    role: dict[str, Any],
    user_prompt: str,
    raw_answer: str,
    model_used: str,
    sent_sources: list[dict[str, Any]],
    room_contributions: list[dict[str, Any]] | None = None,
) -> tuple[dict[str, Any], dict[str, Any], dict[str, Any] | None]:
    cleaned_answer, proposed, canvas_obj = parse_structured_tags(raw_answer)
    if not cleaned_answer and proposed:
        cleaned_answer = f"Propongo la siguiente acción para tu aprobación: {proposed['title']}."
    if not cleaned_answer and canvas_obj:
        cleaned_answer = canvas_obj["title"]

    sent_names = {s["name"]: s for s in sent_sources}
    cite_corpus = cleaned_answer + "\n" + "\n".join(str(c.get("text") or "") for c in (room_contributions or []))
    cited_sources: list[dict[str, Any]] = []
    for match_name in CITE_RE.findall(cite_corpus):
        clean_name = match_name.strip()
        if clean_name in sent_names and not any(c["name"] == clean_name for c in cited_sources):
            cited_sources.append(sent_names[clean_name])

    with state_lock():
        state, warning = load_state_unlocked()
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        ts = now_iso()

        approval_record = None
        if proposed:
            approval_record = {
                "id": "apr-" + uuid.uuid4().hex[:8],
                "sessionId": sess["id"],
                "roleName": role["name"],
                "title": proposed["title"],
                "reason": proposed["reason"],
                "preview": proposed["preview"],
                "reversible": proposed["reversible"],
                "status": "pending",
                "resultMessage": "",
                "createdAt": ts,
                "resolvedAt": "",
                "action": proposed["action"],
            }
            state["approvals"].insert(0, approval_record)

        user_msg = {
            "id": "msg-" + uuid.uuid4().hex[:8],
            "role": "user",
            "text": user_prompt,
            "createdAt": ts,
            "roleName": "Usuario",
            "model": "",
            "sentSources": sent_sources,
            "citedSources": [],
            "approvalId": "",
            "canvas": None,
            "roomContributions": [],
        }
        assistant_msg = {
            "id": "msg-" + uuid.uuid4().hex[:8],
            "role": "assistant",
            "text": cleaned_answer,
            "createdAt": now_iso(),
            "roleName": role["name"] if not room_contributions else f"Sala ({len(room_contributions)} roles) · {role['name']}",
            "model": model_used,
            "sentSources": sent_sources,
            "citedSources": cited_sources,
            "approvalId": approval_record["id"] if approval_record else "",
            "canvas": canvas_obj,
            "roomContributions": room_contributions or [],
        }
        sess["messages"] = (sess["messages"] + [user_msg, assistant_msg])[-MAX_MESSAGES_PER_SESSION:]
        sess["updatedAt"] = assistant_msg["createdAt"]
        state["activeSessionId"] = sess["id"]
        save_state_unlocked(state)
        snapshot = build_snapshot(state, warning)

    return snapshot, assistant_msg, approval_record


def cmd_snapshot() -> int:
    with state_lock():
        state, warning = load_state_unlocked()
        print(json.dumps(build_snapshot(state, warning), ensure_ascii=False))
    return 0


def cmd_list_dir(args: argparse.Namespace) -> int:
    print(json.dumps(list_directory(args.path or ""), ensure_ascii=False))
    return 0


def cmd_mutate(payload: dict[str, Any]) -> int:
    op = str(payload.get("op") or "")
    with state_lock():
        state, warning = load_state_unlocked()
        ok = True
        message = ""

        if op == "select_session":
            sid = str(payload.get("sessionId") or "")
            if any(s["id"] == sid for s in state["sessions"]):
                state["activeSessionId"] = sid
            else:
                ok, message = False, "Sesión no encontrada."

        elif op == "create_session":
            name = str(payload.get("name") or "").strip() or f"Sesión {len(state['sessions']) + 1}"
            rid = str(payload.get("roleId") or DEFAULT_ROLE_ID)
            if not any(r["id"] == rid for r in state["roles"]):
                rid = DEFAULT_ROLE_ID
            role = next(r for r in state["roles"] if r["id"] == rid)
            sess = create_session_record(
                name=name,
                role_id=rid,
                model=str(payload.get("model") or role.get("model") or ""),
                reasoning_effort=str(payload.get("reasoningEffort") or role.get("reasoningEffort") or "medium"),
            )
            state["sessions"].insert(0, sess)
            state["activeSessionId"] = sess["id"]
            message = f"Sesión «{sess['name']}» creada."

        elif op == "update_session":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess:
                ok, message = False, "Sesión no encontrada."
            else:
                if "name" in payload and str(payload["name"]).strip():
                    sess["name"] = str(payload["name"]).strip()[:80]
                if "roleId" in payload and any(r["id"] == payload["roleId"] for r in state["roles"]):
                    sess["roleId"] = str(payload["roleId"])
                if "model" in payload:
                    sess["model"] = str(payload["model"] or "").strip()[:80]
                if payload.get("reasoningEffort") in ("low", "medium", "high"):
                    sess["reasoningEffort"] = str(payload["reasoningEffort"])
                sess["updatedAt"] = now_iso()

        elif op == "clear_session":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess:
                ok, message = False, "Sesión no encontrada."
            else:
                sess["messages"] = []
                sess["updatedAt"] = now_iso()
                message = "Mensajes de la sesión eliminados."

        elif op == "delete_session":
            sid = str(payload.get("sessionId") or "")
            remaining = [s for s in state["sessions"] if s["id"] != sid]
            if not remaining:
                remaining = [create_session_record()]
            state["sessions"] = remaining
            if state["activeSessionId"] == sid:
                state["activeSessionId"] = remaining[0]["id"]
            state["approvals"] = [a for a in state["approvals"] if a.get("sessionId") != sid]
            message = "Sesión eliminada de Marea."

        elif op == "save_role":
            rid = str(payload.get("id") or "").strip()
            name = str(payload.get("name") or "").strip()[:48]
            title = str(payload.get("title") or "").strip()[:64] or "Rol personalizado"
            glyph = str(payload.get("glyph") or "✦").strip()[:4] or "✦"
            instructions = str(payload.get("instructions") or "").strip()[:2000]
            model = str(payload.get("model") or "").strip()[:80]
            effort = str(payload.get("reasoningEffort") or "medium")
            if effort not in ("low", "medium", "high"):
                effort = "medium"
            if not name or not instructions:
                ok, message = False, "El rol necesita nombre e instrucciones."
            else:
                existing = next((r for r in state["roles"] if r["id"] == rid), None) if rid else None
                if existing:
                    existing.update(
                        {
                            "name": name,
                            "title": title,
                            "glyph": glyph,
                            "instructions": instructions,
                            "model": model,
                            "reasoningEffort": effort,
                        }
                    )
                    message = f"Rol «{name}» actualizado."
                else:
                    new_role = {
                        "id": "role-" + uuid.uuid4().hex[:8],
                        "name": name,
                        "title": title,
                        "glyph": glyph,
                        "instructions": instructions,
                        "model": model,
                        "reasoningEffort": effort,
                        "builtin": False,
                    }
                    state["roles"].append(new_role)
                    message = f"Rol «{name}» creado."

        elif op == "restore_starter_roles":
            existing_ids = {r["id"] for r in state["roles"]}
            added = 0
            for sr in starter_roles():
                if sr["id"] not in existing_ids:
                    state["roles"].append(sr)
                    added += 1
            state["starterRolesSeeded"] = True
            message = f"Se añadieron {added} roles sugeridos." if added else "Todos los roles sugeridos ya estaban presentes."

        elif op == "delete_role":
            rid = str(payload.get("roleId") or "")
            if rid == DEFAULT_ROLE_ID:
                ok, message = False, "El rol principal de Marea no se puede eliminar."
            else:
                before = len(state["roles"])
                state["roles"] = [r for r in state["roles"] if r["id"] != rid]
                if len(state["roles"]) == before:
                    ok, message = False, "Rol no encontrado."
                else:
                    for sess in state["sessions"]:
                        if sess.get("roleId") == rid:
                            sess["roleId"] = DEFAULT_ROLE_ID
                    for rtn in state["routines"]:
                        if rtn.get("roleId") == rid:
                            rtn["roleId"] = DEFAULT_ROLE_ID
                    message = "Rol eliminado."

        elif op == "add_source":
            resolved, _text, err = validate_source_file(str(payload.get("path") or ""))
            if err or resolved is None:
                ok, message = False, err
            else:
                sid = str(payload.get("sessionId") or state["activeSessionId"])
                existing = next((s for s in state["sources"] if s["path"] == str(resolved)), None)
                if not existing:
                    existing = {
                        "id": "src-" + uuid.uuid4().hex[:8],
                        "name": resolved.name[:120],
                        "path": str(resolved),
                        "addedAt": now_iso(),
                        "sizeBytes": int(resolved.stat().st_size),
                        "permission": "read_only_selected",
                    }
                    state["sources"].append(existing)
                sess = next((s for s in state["sessions"] if s["id"] == sid), None)
                if sess and existing["id"] not in sess["attachedSourceIds"]:
                    sess["attachedSourceIds"].append(existing["id"])
                message = f"Fuente «{existing['name']}» adjuntada en solo lectura."

        elif op == "toggle_source":
            source_id = str(payload.get("sourceId") or "")
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            if not sess or not any(s["id"] == source_id for s in state["sources"]):
                ok, message = False, "Fuente o sesión no encontrada."
            else:
                attached = sess["attachedSourceIds"]
                if source_id in attached:
                    sess["attachedSourceIds"] = [x for x in attached if x != source_id]
                    message = "Fuente desvinculada de esta sesión (sigue sin enviarse)."
                else:
                    attached.append(source_id)
                    message = "Fuente habilitada para esta sesión."

        elif op == "remove_source":
            source_id = str(payload.get("sourceId") or "")
            state["sources"] = [s for s in state["sources"] if s["id"] != source_id]
            for sess in state["sessions"]:
                sess["attachedSourceIds"] = [x for x in sess["attachedSourceIds"] if x != source_id]
            for rtn in state["routines"]:
                rtn["sourceIds"] = [x for x in rtn.get("sourceIds", []) if x != source_id]
            message = "Fuente retirada de Marea."

        elif op == "add_tray_file":
            resolved, item, err = validate_tray_file(str(payload.get("path") or ""))
            if err or resolved is None or item is None:
                ok, message = False, err
            else:
                existing = next((t for t in state["tray"] if t["path"] == item["path"]), None)
                if existing:
                    state["tray"] = [existing] + [t for t in state["tray"] if t["id"] != existing["id"]]
                    message = f"«{existing['name']}» movido al frente de la bandeja."
                else:
                    state["tray"] = ([item] + state["tray"])[:24]
                    message = f"«{item['name']}» añadido a la bandeja."

        elif op == "add_tray_snippet":
            raw_text = str(payload.get("text") or "").strip()
            if not raw_text:
                ok, message = False, "No hay texto para guardar en la bandeja."
            else:
                content = raw_text[:20000]
                title = _clean_plain(payload.get("title") or "", 64)
                stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
                stem = sanitize_note_filename(title or f"recorte-{stamp}").removesuffix(".md") + ".txt"
                target = (snippets_dir_path() / stem).resolve()
                if target.parent != snippets_dir_path():
                    ok, message = False, "Ruta de recorte inválida."
                else:
                    atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
                    item = {
                        "id": "tray-" + uuid.uuid4().hex[:8],
                        "kind": "snippet",
                        "name": target.name[:120],
                        "path": str(target),
                        "preview": re.sub(r"\s+", " ", content).strip()[:220],
                        "sizeBytes": len(content.encode("utf-8")),
                        "isText": True,
                        "addedAt": now_iso(),
                    }
                    state["tray"] = ([item] + state["tray"])[:24]
                    message = f"Recorte «{item['name']}» guardado en la bandeja."

        elif op == "remove_tray_item":
            tid = str(payload.get("trayId") or "")
            item = next((t for t in state["tray"] if t["id"] == tid), None)
            if not item:
                ok, message = False, "Elemento de bandeja no encontrado."
            else:
                state["tray"] = [t for t in state["tray"] if t["id"] != tid]
                if item.get("kind") == "snippet":
                    p = Path(item.get("path") or "")
                    try:
                        if p.resolve().parent == snippets_dir_path() and p.is_file():
                            p.unlink()
                    except OSError:
                        pass
                message = "Elemento retirado de la bandeja."

        elif op == "clear_tray":
            state["tray"] = []
            if snippets_dir_path().is_dir():
                for item in snippets_dir_path().iterdir():
                    if item.is_file():
                        try:
                            item.unlink()
                        except OSError:
                            pass
            message = "Bandeja vaciada."

        elif op == "save_note_direct":
            safe_name = sanitize_note_filename(str(payload.get("filename") or ""))
            content = str(payload.get("content") or "").strip()[:20000]
            if not content:
                ok, message = False, "La nota no puede estar vacía."
            else:
                target = (notes_dir_path() / safe_name).resolve()
                if target.parent != notes_dir_path():
                    ok, message = False, "Nombre de nota inválido."
                else:
                    atomic_write_text(target, content + ("\n" if not content.endswith("\n") else ""))
                    message = f"Nota guardada en {target.name}."

        elif op == "delete_note":
            safe_name = sanitize_note_filename(str(payload.get("filename") or ""))
            target = (notes_dir_path() / safe_name).resolve()
            if target.parent != notes_dir_path() or not target.is_file():
                ok, message = False, "Nota no encontrada."
            else:
                target.unlink()
                removed_ids = {s["id"] for s in state["sources"] if s["path"] == str(target)}
                if removed_ids:
                    state["sources"] = [s for s in state["sources"] if s["id"] not in removed_ids]
                    for sess in state["sessions"]:
                        sess["attachedSourceIds"] = [x for x in sess["attachedSourceIds"] if x not in removed_ids]
                message = f"Nota «{safe_name}» eliminada."

        elif op == "toggle_canvas_item":
            sid = str(payload.get("sessionId") or state["activeSessionId"])
            mid = str(payload.get("messageId") or "")
            try:
                idx = int(payload.get("index"))
            except (TypeError, ValueError):
                idx = -1
            sess = next((s for s in state["sessions"] if s["id"] == sid), None)
            msg = next((m for m in sess["messages"] if m["id"] == mid), None) if sess else None
            canvas = msg.get("canvas") if msg else None
            items = canvas.get("items") if isinstance(canvas, dict) else None
            if not isinstance(items, list) or idx < 0 or idx >= len(items):
                ok, message = False, "Elemento del lienzo no encontrado."
            else:
                items[idx]["done"] = not bool(items[idx].get("done", False))
                sess["updatedAt"] = now_iso()

        elif op == "save_routine":
            rtid = str(payload.get("id") or "").strip()
            name = _clean_plain(payload.get("name") or "", 80)
            prompt = _clean_plain(payload.get("prompt") or "", 2000)
            rid = str(payload.get("roleId") or DEFAULT_ROLE_ID)
            if not any(r["id"] == rid for r in state["roles"]):
                rid = DEFAULT_ROLE_ID
            skind = str(payload.get("scheduleKind") or "manual")
            if skind not in ("manual", "daily_hhmm", "interval_hours"):
                skind = "manual"
            sval = _clean_plain(payload.get("scheduleValue") or "", 16)
            valid_src = {s["id"] for s in state["sources"]}
            src_ids = [str(x) for x in (payload.get("sourceIds") or []) if isinstance(x, str) and x in valid_src]
            if not name or not prompt:
                ok, message = False, "La rutina necesita nombre e instrucción."
            else:
                existing = next((r for r in state["routines"] if r["id"] == rtid), None) if rtid else None
                if existing:
                    existing.update(
                        {
                            "name": name,
                            "prompt": prompt,
                            "roleId": rid,
                            "sourceIds": list(dict.fromkeys(src_ids)),
                            "scheduleKind": skind,
                            "scheduleValue": sval,
                        }
                    )
                    if skind == "manual" and existing.get("enabled"):
                        existing["enabled"] = False
                        _sync_routine_systemd(existing, False)
                    elif existing.get("enabled"):
                        sync_ok, sync_msg = _sync_routine_systemd(existing, True)
                        if not sync_ok:
                            existing["enabled"] = False
                            ok, message = False, sync_msg
                        else:
                            message = f"Rutina «{name}» actualizada ({sync_msg})."
                    if ok and not message:
                        message = f"Rutina «{name}» actualizada."
                else:
                    new_rtn = {
                        "id": "rtn-" + uuid.uuid4().hex[:8],
                        "name": name,
                        "prompt": prompt,
                        "roleId": rid,
                        "sourceIds": list(dict.fromkeys(src_ids)),
                        "scheduleKind": skind,
                        "scheduleValue": sval,
                        "enabled": False,
                        "lastRunAt": "",
                        "lastStatus": "idle",
                        "lastSummary": "",
                        "lastSessionId": "",
                    }
                    state["routines"].append(new_rtn)
                    message = f"Rutina «{name}» creada (en pausa hasta que la ejecutes o programes)."

        elif op == "toggle_routine_schedule":
            rtid = str(payload.get("routineId") or "")
            rtn = next((r for r in state["routines"] if r["id"] == rtid), None)
            if not rtn:
                ok, message = False, "Rutina no encontrada."
            else:
                want_enabled = bool(payload.get("enabled", not rtn.get("enabled", False)))
                sync_ok, sync_msg = _sync_routine_systemd(rtn, want_enabled)
                if not sync_ok:
                    ok, message = False, sync_msg
                else:
                    rtn["enabled"] = bool(want_enabled and rtn.get("scheduleKind") != "manual")
                    message = sync_msg

        elif op == "delete_routine":
            rtid = str(payload.get("routineId") or "")
            rtn = next((r for r in state["routines"] if r["id"] == rtid), None)
            if not rtn:
                ok, message = False, "Rutina no encontrada."
            else:
                _sync_routine_systemd(rtn, False)
                state["routines"] = [r for r in state["routines"] if r["id"] != rtid]
                message = "Rutina eliminada."

        elif op == "resolve_approval":
            aid = str(payload.get("approvalId") or "")
            decision = str(payload.get("decision") or "")
            app = next((a for a in state["approvals"] if a["id"] == aid), None)
            if not app:
                ok, message = False, "Solicitud no encontrada."
            elif app["status"] != "pending":
                ok, message = False, "Esta solicitud ya fue resuelta."
            elif decision == "reject":
                app["status"] = "rejected"
                app["resolvedAt"] = now_iso()
                app["resultMessage"] = "Rechazada por el usuario. No se ejecutó ninguna acción."
                append_jsonl(
                    audit_file_path(),
                    {
                        "timestamp": app["resolvedAt"],
                        "approvalId": app["id"],
                        "sessionId": app.get("sessionId", ""),
                        "roleName": app.get("roleName", ""),
                        "title": app["title"],
                        "actionType": app["action"].get("type", ""),
                        "preview": app["preview"],
                        "decision": "rejected",
                        "result": app["resultMessage"],
                    },
                )
                message = app["resultMessage"]
            elif decision == "approve":
                validated = validate_proposed_action(
                    {
                        "type": app["action"].get("type"),
                        "title": app["title"],
                        "reason": app["reason"],
                        "params": app["action"].get("params"),
                    }
                )
                if not validated:
                    app["status"] = "failed"
                    app["resolvedAt"] = now_iso()
                    app["resultMessage"] = "La acción ya no supera la validación de seguridad."
                    ok, message = False, app["resultMessage"]
                else:
                    exec_ok, exec_msg = execute_validated_action(validated["action"])
                    app["status"] = "approved" if exec_ok else "failed"
                    app["resolvedAt"] = now_iso()
                    app["resultMessage"] = exec_msg
                    ok, message = exec_ok, exec_msg
                append_jsonl(
                    audit_file_path(),
                    {
                        "timestamp": app["resolvedAt"],
                        "approvalId": app["id"],
                        "sessionId": app.get("sessionId", ""),
                        "roleName": app.get("roleName", ""),
                        "title": app["title"],
                        "actionType": app["action"].get("type", ""),
                        "preview": app["preview"],
                        "decision": "approved" if app["status"] == "approved" else "failed",
                        "result": app["resultMessage"],
                    },
                )
            else:
                ok, message = False, "Decisión inválida."

        elif op == "clear_resolved_approvals":
            state["approvals"] = [a for a in state["approvals"] if a.get("status") == "pending"]
            message = "Solicitudes resueltas limpiadas de la vista."

        elif op == "wipe_all":
            for rtn in state.get("routines", []):
                _sync_routine_systemd(rtn, False)
            state = default_state()
            if audit_file_path().exists():
                audit_file_path().unlink()
            for folder in (notes_dir_path(), snippets_dir_path()):
                if folder.exists():
                    for file_item in folder.iterdir():
                        if file_item.is_file():
                            file_item.unlink()
            message = "Historial local, notas, bandeja, rutinas y auditoría de Marea eliminados."

        else:
            ok, message = False, f"Operación desconocida: {op}"

        if ok:
            save_state_unlocked(state)
        result = {"ok": ok, "message": message, "snapshot": build_snapshot(state, warning)}
        print(json.dumps(result, ensure_ascii=False))
    return 0 if ok else 1


def _read_stdin_json() -> tuple[dict[str, Any] | None, str]:
    line = sys.stdin.readline()
    if not line:
        return None, "No se recibieron datos de la consulta."
    try:
        req = json.loads(line)
        if not isinstance(req, dict):
            return None, "Solicitud JSON inválida."
        return req, ""
    except json.JSONDecodeError:
        return None, "Solicitud JSON inválida."


def cmd_run_turn(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    if args.stdin_json:
        req, err = _read_stdin_json()
        if req is None:
            emit_event({"type": "error", "code": "bad_input", "message": err})
            return 1
    else:
        req = {"sessionId": args.session_id or "", "prompt": args.prompt or ""}

    user_prompt = str(req.get("prompt") or "").strip()[:MAX_PROMPT_CHARS]
    if not user_prompt:
        emit_event({"type": "error", "code": "empty_prompt", "message": "Escribe un mensaje antes de enviar."})
        return 1

    timeout_sec = int(req.get("timeoutSec") or os.environ.get("MAREA_CODEX_TIMEOUT") or DEFAULT_TIMEOUT_SEC)
    timeout_sec = max(1, min(600, timeout_sec))

    with state_lock():
        state, _warning = load_state_unlocked()
        runtimes = discover_runtimes()
        if not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            emit_event(
                {
                    "type": "error",
                    "code": "runtime_unavailable",
                    "message": "Codex no tiene una sesión activa en este equipo.",
                }
            )
            return 1

        sid = str(req.get("sessionId") or state["activeSessionId"])
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        sid = sess["id"]
        role = next((r for r in state["roles"] if r["id"] == sess["roleId"]), state["roles"][0])
        model = str(req.get("model") or sess.get("model") or role.get("model") or "").strip()
        effort = str(req.get("reasoningEffort") or sess.get("reasoningEffort") or role.get("reasoningEffort") or "medium")
        if effort not in ("low", "medium", "high"):
            effort = "medium"

        valid_models = {m["id"] for m in runtimes["models"]}
        if model and valid_models and model not in valid_models:
            model = ""

        context_block, sent_sources, ctx_warnings = prepare_context_block(
            state["sources"], sess["attachedSourceIds"]
        )
        prompt_payload = build_prompt_payload(role, sess["messages"], user_prompt, context_block)

    model_label = model or runtimes["defaultModel"] or "predeterminado"
    emit_event(
        {
            "type": "status",
            "message": f"Consultando Codex con {role['name']} ({model_label})…",
            "warnings": ctx_warnings,
            "sentSources": sent_sources,
        }
    )

    outcome, payload_text, _detail = _execute_hardened_codex_prompt(
        prompt_payload,
        model=model,
        effort=effort,
        timeout_sec=timeout_sec,
        on_live_note=lambda note: emit_event({"type": "status", "message": f"{role['name']}: {note}"}),
    )

    if outcome == "cancelled":
        emit_event({"type": "cancelled", "message": payload_text})
        return 130
    if outcome == "timeout":
        emit_event({"type": "error", "code": "timeout", "message": payload_text})
        return 124
    if outcome != "ok":
        emit_event({"type": "error", "code": "runtime_error", "message": payload_text})
        return 1

    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=role,
        user_prompt=user_prompt,
        raw_answer=payload_text,
        model_used=model or runtimes["defaultModel"],
        sent_sources=sent_sources,
    )
    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def cmd_run_room(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    req, err = _read_stdin_json()
    if req is None:
        emit_event({"type": "error", "code": "bad_input", "message": err})
        return 1

    user_prompt = str(req.get("prompt") or "").strip()[:MAX_PROMPT_CHARS]
    if not user_prompt:
        emit_event({"type": "error", "code": "empty_prompt", "message": "Escribe un objetivo para la sala."})
        return 1

    timeout_sec = int(req.get("timeoutSec") or os.environ.get("MAREA_CODEX_TIMEOUT") or DEFAULT_TIMEOUT_SEC)
    timeout_sec = max(5, min(600, timeout_sec))

    with state_lock():
        state, _warning = load_state_unlocked()
        runtimes = discover_runtimes()
        if not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            emit_event(
                {
                    "type": "error",
                    "code": "runtime_unavailable",
                    "message": "Codex no tiene una sesión activa en este equipo.",
                }
            )
            return 1

        sid = str(req.get("sessionId") or state["activeSessionId"])
        sess = next((s for s in state["sessions"] if s["id"] == sid), state["sessions"][0])
        sid = sess["id"]

        by_rid = {r["id"]: r for r in state["roles"]}
        requested_ids = [str(r) for r in (req.get("roleIds") or []) if str(r) in by_rid]
        room_roles: list[dict[str, Any]] = []
        seen_rids = set()
        for rid in requested_ids:
            if rid not in seen_rids:
                seen_rids.add(rid)
                room_roles.append(by_rid[rid])
        if len(room_roles) < 2:
            for candidate in state["roles"]:
                if candidate["id"] not in seen_rids:
                    seen_rids.add(candidate["id"])
                    room_roles.append(candidate)
                if len(room_roles) >= 2:
                    break
        room_roles = room_roles[:4]
        if len(room_roles) < 2:
            emit_event({"type": "error", "code": "need_roles", "message": "Crea o activa al menos 2 roles para usar una Sala."})
            return 1

        valid_models = {m["id"] for m in runtimes["models"]}
        override_model = str(req.get("model") or "").strip()
        override_effort = str(req.get("reasoningEffort") or "").strip()
        context_block, sent_sources, ctx_warnings = prepare_context_block(
            state["sources"], sess["attachedSourceIds"]
        )
        history_copy = list(sess["messages"])

    emit_event(
        {
            "type": "room_start",
            "roles": [{"id": r["id"], "name": r["name"], "title": r["title"], "glyph": r["glyph"]} for r in room_roles],
            "warnings": ctx_warnings,
            "sentSources": sent_sources,
        }
    )

    contributions: list[dict[str, Any]] = []
    start_ts = dt.datetime.now().timestamp()

    for idx, role in enumerate(room_roles):
        elapsed = dt.datetime.now().timestamp() - start_ts
        remaining = int(max(1, timeout_sec - elapsed))
        if elapsed >= timeout_sec:
            emit_event({"type": "error", "code": "timeout", "message": f"La sala superó el tiempo límite ({timeout_sec} s)."})
            return 124

        is_final = idx == len(room_roles) - 1
        emit_event(
            {
                "type": "room_step",
                "step": idx + 1,
                "total": len(room_roles),
                "roleId": role["id"],
                "roleName": role["name"],
                "glyph": role["glyph"],
                "message": (
                    f"Sala ({idx + 1}/{len(room_roles)}): {role['name']} "
                    + ("integrando síntesis final…" if is_final else "aportando su perspectiva…")
                ),
            }
        )

        room_block = ""
        if contributions:
            lines = [f"[{c['roleName']}]\n{c['text']}" for c in contributions]
            room_block = "<aportes_previos_de_sala>\n" + "\n\n".join(lines) + "\n</aportes_previos_de_sala>"

        role_prompt = user_prompt
        if is_final:
            role_prompt = (
                f"{user_prompt}\n\n"
                "(Como cierre de la sala, integra los puntos clave de los roles anteriores en una respuesta clara y útil.)"
            )
        else:
            role_prompt = (
                f"{user_prompt}\n\n"
                "(Participas en una sala colaborativa. Aporta un análisis breve y específico desde tu rol en máx. 6 líneas.)"
            )

        payload_txt = build_prompt_payload(
            role,
            history_copy,
            role_prompt,
            context_block,
            extra_room_block=room_block,
            allow_structured_outputs=is_final,
        )

        model = override_model or str(role.get("model") or sess.get("model") or "").strip()
        if model and valid_models and model not in valid_models:
            model = ""
        effort = override_effort or str(role.get("reasoningEffort") or sess.get("reasoningEffort") or "medium")
        if effort not in ("low", "medium", "high"):
            effort = "medium"

        outcome, text_out, _detail = _execute_hardened_codex_prompt(
            payload_txt, model=model, effort=effort, timeout_sec=remaining
        )
        if outcome == "cancelled":
            emit_event({"type": "cancelled", "message": "Sala cancelada por el usuario."})
            return 130
        if outcome == "timeout":
            emit_event({"type": "error", "code": "timeout", "message": text_out})
            return 124
        if outcome != "ok":
            emit_event({"type": "error", "code": "runtime_error", "message": f"{role['name']}: {text_out}"})
            return 1

        clean_step_text, _, _ = parse_structured_tags(text_out)
        contrib = {
            "roleId": role["id"],
            "roleName": role["name"],
            "glyph": role["glyph"],
            "model": model or runtimes["defaultModel"],
            "text": (clean_step_text or text_out)[:6000],
        }
        contributions.append(contrib)
        emit_event(
            {
                "type": "room_contribution",
                "step": idx + 1,
                "total": len(room_roles),
                "contribution": contrib,
            }
        )

    final_role = room_roles[-1]
    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=final_role,
        user_prompt=user_prompt,
        raw_answer=text_out,
        model_used=contributions[-1]["model"],
        sent_sources=sent_sources,
        room_contributions=contributions,
    )
    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def cmd_run_routine(args: argparse.Namespace) -> int:
    ensure_private_dirs()
    routine_id = str(args.routine_id or "").strip()
    if not routine_id:
        emit_event({"type": "error", "code": "bad_input", "message": "Indica --routine-id."})
        return 1

    with state_lock():
        state, _warning = load_state_unlocked()
        runtimes = discover_runtimes()
        rtn = next((r for r in state["routines"] if r["id"] == routine_id), None)
        if not rtn:
            emit_event({"type": "error", "code": "not_found", "message": "Rutina no encontrada."})
            return 1
        if not runtimes["codexReady"] and not os.environ.get("MAREA_ALLOW_FAKE_CODEX"):
            rtn["lastRunAt"] = now_iso()
            rtn["lastStatus"] = "error"
            rtn["lastSummary"] = "Codex no tiene sesión activa."
            save_state_unlocked(state)
            emit_event({"type": "error", "code": "runtime_unavailable", "message": rtn["lastSummary"]})
            return 1

        session_title = f"Rutina · {rtn['name']}"[:80]
        sess = next((s for s in state["sessions"] if s["name"] == session_title), None)
        if not sess:
            sess = create_session_record(name=session_title, role_id=rtn["roleId"])
            state["sessions"].insert(0, sess)
        sess["attachedSourceIds"] = list(dict.fromkeys(rtn.get("sourceIds") or []))
        role = next((r for r in state["roles"] if r["id"] == rtn["roleId"]), state["roles"][0])

        rtn["lastStatus"] = "running"
        rtn["lastRunAt"] = now_iso()
        save_state_unlocked(state)

        context_block, sent_sources, _ = prepare_context_block(state["sources"], sess["attachedSourceIds"])
        payload_txt = build_prompt_payload(role, sess["messages"], rtn["prompt"], context_block)
        sid = sess["id"]
        model = str(role.get("model") or "").strip()
        valid_models = {m["id"] for m in runtimes["models"]}
        if model and valid_models and model not in valid_models:
            model = ""
        effort = str(role.get("reasoningEffort") or "medium")
        routine_prompt = rtn["prompt"]

    emit_event({"type": "status", "message": f"Ejecutando rutina «{rtn['name']}»…"})
    outcome, text_out, _detail = _execute_hardened_codex_prompt(
        payload_txt, model=model, effort=effort, timeout_sec=DEFAULT_TIMEOUT_SEC
    )

    if outcome != "ok":
        err_snapshot = None
        with state_lock():
            state, warning = load_state_unlocked()
            rtn_upd = next((r for r in state["routines"] if r["id"] == routine_id), None)
            if rtn_upd:
                rtn_upd["lastRunAt"] = now_iso()
                rtn_upd["lastStatus"] = "cancelled" if outcome == "cancelled" else "error"
                rtn_upd["lastSummary"] = text_out[:280]
                save_state_unlocked(state)
                err_snapshot = build_snapshot(state, warning)
        emit_event(
            {
                "type": "error" if outcome != "cancelled" else "cancelled",
                "code": outcome,
                "message": text_out,
                "snapshot": err_snapshot,
            }
        )
        return 130 if outcome == "cancelled" else 1

    snapshot, assistant_msg, approval_record = _record_turn_outcome(
        sid=sid,
        role=role,
        user_prompt=routine_prompt,
        raw_answer=text_out,
        model_used=model or runtimes["defaultModel"],
        sent_sources=sent_sources,
    )
    with state_lock():
        state, warning = load_state_unlocked()
        rtn_upd = next((r for r in state["routines"] if r["id"] == routine_id), None)
        if rtn_upd:
            rtn_upd["lastRunAt"] = assistant_msg["createdAt"]
            rtn_upd["lastStatus"] = "ok"
            rtn_upd["lastSummary"] = re.sub(r"\s+", " ", assistant_msg["text"]).strip()[:240]
            rtn_upd["lastSessionId"] = sid
            save_state_unlocked(state)
            snapshot = build_snapshot(state, warning)

    emit_event(
        {
            "type": "done",
            "snapshot": snapshot,
            "assistantMessage": assistant_msg,
            "proposedApproval": approval_record,
        }
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Marea local runtime and workspace store")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("snapshot")
    sub.add_parser("runtimes")

    ld = sub.add_parser("list-dir")
    ld.add_argument("--path", default="")

    mut = sub.add_parser("mutate")
    mut.add_argument("--json", default="")
    mut.add_argument("--stdin-json", action="store_true")

    turn = sub.add_parser("run-turn")
    turn.add_argument("--stdin-json", action="store_true")
    turn.add_argument("--session-id", default="")
    turn.add_argument("--prompt", default="")

    room = sub.add_parser("run-room")
    room.add_argument("--stdin-json", action="store_true")

    rtn = sub.add_parser("run-routine")
    rtn.add_argument("--routine-id", required=True)

    args = parser.parse_args(argv)
    if args.command == "snapshot":
        return cmd_snapshot()
    if args.command == "runtimes":
        print(json.dumps(discover_runtimes(), ensure_ascii=False))
        return 0
    if args.command == "list-dir":
        return cmd_list_dir(args)
    if args.command == "mutate":
        raw = sys.stdin.readline() if args.stdin_json else args.json
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            print(json.dumps({"ok": False, "message": "JSON inválido."}))
            return 1
        return cmd_mutate(payload)
    if args.command == "run-turn":
        return cmd_run_turn(args)
    if args.command == "run-room":
        return cmd_run_room(args)
    if args.command == "run-routine":
        return cmd_run_routine(args)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
