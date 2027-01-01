#!/usr/bin/env python3
"""
Spendly Temporary Windows Historical Expense Entry Portal Server.

Zero-dependency Python 3 HTTP server that:
1. Reads Supabase connection details from .env or lib/core/constants/config.dart.
2. Serves the desktop-style bulk historical expense portal UI.
3. Proxies family/member lookups and batch expense inserts to Supabase REST API.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import socket
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

PORTAL_DIR = Path(__file__).resolve().parent
REPO_ROOT = PORTAL_DIR.parent.parent

VALID_CATEGORIES = {
    "food": "Food",
    "groceries": "Groceries",
    "petrol": "Petrol",
    "fuel": "Fuel",
    "recharges": "Recharges",
    "travel": "Travel",
    "gas": "Gas",
    "electricity": "Electricity",
    "utility": "Utility",
    "medical": "Medical",
    "insurances": "Insurances",
    "shopping": "Shopping",
    "rent": "Rent",
    "bills": "Bills",
    "entertainment": "Entertainment",
    "education": "Education",
    "college": "College",
    "others": "Others",
}

VALID_PAYMENT_METHODS = {
    "upi": "UPI",
    "card": "Card",
    "cash": "Cash",
    "net banking": "Net Banking",
}


def load_default_supabase_config() -> tuple[str, str]:
    """Load SUPABASE_URL and SUPABASE_ANON_KEY from .env, config.dart, or .env.example."""
    url = ""
    anon_key = ""

    # 1. Check .env and .env.example
    for env_name in (".env", ".env.example"):
        env_path = REPO_ROOT / env_name
        if env_path.is_file():
            try:
                for line in env_path.read_text(encoding="utf-8").splitlines():
                    line = line.strip()
                    if not line or line.startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    k = k.strip()
                    v = v.strip().strip('"').strip("'")
                    if k == "SUPABASE_URL" and v and not url:
                        url = v
                    elif k == "SUPABASE_ANON_KEY" and v and not anon_key:
                        anon_key = v
            except OSError:
                pass
        if url and anon_key:
            return url.rstrip("/"), anon_key

    # 2. Check lib/core/constants/config.dart
    config_dart = REPO_ROOT / "lib" / "core" / "constants" / "config.dart"
    if config_dart.is_file():
        try:
            content = config_dart.read_text(encoding="utf-8")
            url_match = re.search(
                r"SUPABASE_URL['\"]\s*,\s*defaultValue\s*:\s*['\"]([^'\"]+)['\"]",
                content,
            )
            key_match = re.search(
                r"SUPABASE_ANON_KEY['\"]\s*,\s*defaultValue\s*:\s*['\"]([^'\"]+)['\"]",
                content,
            )
            if url_match and not url:
                url = url_match.group(1).strip()
            if key_match and not anon_key:
                anon_key = key_match.group(1).strip()
        except OSError:
            pass

    return url.rstrip("/"), anon_key


DEFAULT_SUPABASE_URL, DEFAULT_ANON_KEY = load_default_supabase_config()


def resolve_credentials(body: dict[str, Any] | None) -> tuple[str, str]:
    body = body or {}
    url = str(body.get("supabaseUrl") or "").strip().rstrip("/") or DEFAULT_SUPABASE_URL
    key = str(body.get("apiKey") or "").strip() or DEFAULT_ANON_KEY
    if not url or not key:
        raise ValueError(
            "Supabase URL and API Key are not configured. "
            "Open Connection Settings in the portal to enter them."
        )
    if not url.startswith("http"):
        raise ValueError("Supabase URL must start with http:// or https://")
    return url, key


def supabase_request(
    supabase_url: str,
    api_key: str,
    method: str,
    path_and_query: str,
    payload: Any = None,
    extra_headers: dict[str, str] | None = None,
) -> tuple[int, Any]:
    full_url = f"{supabase_url}/rest/v1/{path_and_query.lstrip('/')}"
    headers = {
        "apikey": api_key,
        "Authorization": f"Bearer {api_key}",
        "Accept": "application/json",
    }
    data = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    if extra_headers:
        headers.update(extra_headers)

    req = urllib.request.Request(full_url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            raw = resp.read().decode("utf-8")
            parsed = json.loads(raw) if raw.strip() else None
            return resp.status, parsed
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", errors="replace")
        try:
            parsed = json.loads(raw)
        except json.JSONDecodeError:
            parsed = {"message": raw or exc.reason}
        return exc.code, parsed
    except urllib.error.URLError as exc:
        raise ConnectionError(f"Network error contacting Supabase: {exc.reason}") from exc


def is_rls_error(status: int, body: Any) -> bool:
    if status in (401, 403):
        return True
    text = json.dumps(body).lower() if body is not None else ""
    return (
        "row-level security" in text
        or "42501" in text
        or "permission denied" in text
    )


def format_supabase_error(status: int, body: Any) -> str:
    if isinstance(body, dict):
        msg = body.get("message") or body.get("error") or str(body)
        code = body.get("code")
        details = body.get("details")
        hint = body.get("hint")
        parts = [f"HTTP {status}: {msg}"]
        if code:
            parts.append(f"code={code}")
        if details:
            parts.append(f"details={details}")
        if hint:
            parts.append(f"hint={hint}")
        return " | ".join(parts)
    return f"HTTP {status}: {body}"


def to_local_noon_utc_iso(date_str: str) -> str:
    parsed_date = dt.date.fromisoformat(date_str)
    local_noon = dt.datetime(parsed_date.year, parsed_date.month, parsed_date.day, 12, 0, 0).astimezone()
    utc_dt = local_noon.astimezone(dt.timezone.utc)
    return utc_dt.isoformat().replace("+00:00", "Z")


def validate_expense_row(
    row: dict[str, Any],
    row_index: int,
    allow_pre_2020: bool = False,
    allow_blank_description: bool = False,
) -> dict[str, Any]:
    row_num = row_index + 1

    family_id = str(row.get("family_id") or "").strip()
    if not family_id:
        raise ValueError(f"Row {row_num}: Family is required.")

    created_by = str(row.get("created_by") or "").strip()
    if not created_by:
        raise ValueError(f"Row {row_num}: Family member is required.")

    raw_amount = row.get("amount")
    try:
        amount = float(str(raw_amount).replace(",", "").strip())
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Row {row_num}: Enter a valid numeric amount.") from exc

    if amount <= 0 or amount > 10_000_000:
        raise ValueError(f"Row {row_num}: Amount must be between 0.01 and 10,000,000.")
    amount = round(amount, 2)

    raw_cat = str(row.get("category") or "").strip()
    if not raw_cat:
        raise ValueError(f"Row {row_num}: Category is required.")
    cat_key = raw_cat.lower()
    if cat_key not in VALID_CATEGORIES:
        raise ValueError(f"Row {row_num}: Invalid category '{raw_cat}'.")
    clean_category = raw_cat if raw_cat in VALID_CATEGORIES.values() else VALID_CATEGORIES[cat_key]

    raw_desc = str(row.get("description") or "").strip()
    if not raw_desc:
        if allow_blank_description:
            raw_desc = clean_category
        else:
            raise ValueError(f"Row {row_num}: Description is required.")
    if len(raw_desc) > 200:
        raise ValueError(f"Row {row_num}: Description cannot exceed 200 characters.")
    if "<" in raw_desc or ">" in raw_desc:
        raise ValueError(f"Row {row_num}: Description cannot contain '<' or '>'.")

    raw_date = str(row.get("expense_date") or "").strip()
    if not raw_date:
        raise ValueError(f"Row {row_num}: Date is required.")
    try:
        parsed_date = dt.date.fromisoformat(raw_date)
    except ValueError as exc:
        raise ValueError(f"Row {row_num}: Date must be YYYY-MM-DD.") from exc

    today = dt.date.today()
    if parsed_date > today:
        raise ValueError(f"Row {row_num}: Expense date ({raw_date}) cannot be in the future.")
    if not allow_pre_2020 and parsed_date.year < 2020:
        raise ValueError(
            f"Row {row_num}: Date ({raw_date}) is before 2020. "
            "Enable 'Allow pre-2020 dates' if this historical entry is intentional."
        )

    raw_pm = str(row.get("payment_method") or "UPI").strip()
    pm_key = raw_pm.lower()
    if pm_key not in VALID_PAYMENT_METHODS:
        raise ValueError(f"Row {row_num}: Invalid payment method '{raw_pm}'.")
    clean_pm = VALID_PAYMENT_METHODS[pm_key]

    return {
        "family_id": family_id,
        "created_by": created_by,
        "amount": amount,
        "category": clean_category,
        "description": raw_desc,
        "payment_method": clean_pm,
        "expense_date": to_local_noon_utc_iso(raw_date),
    }


def fetch_families_and_members(supabase_url: str, api_key: str) -> dict[str, Any]:
    status_f, families = supabase_request(
        supabase_url,
        api_key,
        "GET",
        "families?select=id,name,family_code,created_by,created_at&order=name.asc",
    )
    if status_f >= 400:
        return {
            "ok": False,
            "rlsBlocked": is_rls_error(status_f, families),
            "error": format_supabase_error(status_f, families),
        }

    status_m, members = supabase_request(
        supabase_url,
        api_key,
        "GET",
        "family_members?select=id,family_id,user_id,role,joined_at&order=joined_at.asc",
    )
    if status_m >= 400:
        return {
            "ok": False,
            "rlsBlocked": is_rls_error(status_m, members),
            "error": format_supabase_error(status_m, members),
        }

    profiles_by_id: dict[str, dict[str, Any]] = {}
    status_p, profiles = supabase_request(
        supabase_url,
        api_key,
        "GET",
        "profiles?select=id,display_name,email",
    )
    if status_p < 400 and isinstance(profiles, list):
        for p in profiles:
            pid = p.get("id")
            if pid:
                profiles_by_id[pid] = p
    elif is_rls_error(status_p, profiles):
        return {
            "ok": False,
            "rlsBlocked": True,
            "error": (
                "Cannot read public.profiles (RLS appears active). "
                + format_supabase_error(status_p, profiles)
            ),
        }

    # Optional legacy public.users fallback (ignored if table does not exist)
    legacy_users_by_id: dict[str, dict[str, Any]] = {}
    status_u, legacy_users = supabase_request(
        supabase_url,
        api_key,
        "GET",
        "users?select=id,display_name,email",
    )
    if status_u < 400 and isinstance(legacy_users, list):
        for u in legacy_users:
            uid = u.get("id")
            if uid:
                legacy_users_by_id[uid] = u

    families_list = families if isinstance(families, list) else []
    members_list = members if isinstance(members, list) else []

    members_by_family: dict[str, list[dict[str, Any]]] = {f["id"]: [] for f in families_list if f.get("id")}
    for m in members_list:
        fid = m.get("family_id")
        uid = m.get("user_id")
        role = m.get("role") or "member"
        if not fid or not uid:
            continue
        prof = profiles_by_id.get(uid) or {}
        leg = legacy_users_by_id.get(uid) or {}
        email = prof.get("email") or leg.get("email") or ""
        display_name = (
            (prof.get("display_name") or "").strip()
            or (leg.get("display_name") or "").strip()
            or (email.split("@")[0] if "@" in email else "")
            or ("Family Admin" if role == "admin" else "Family Member")
        )
        members_by_family.setdefault(fid, []).append(
            {
                "id": m.get("id"),
                "family_id": fid,
                "user_id": uid,
                "role": role,
                "display_name": display_name,
                "email": email,
                "joined_at": m.get("joined_at"),
            }
        )

    # Detect silent RLS filtering (Supabase returns 200 [] when RLS hides all rows from anon)
    total_members = sum(len(v) for v in members_by_family.values())
    rls_warning = None
    rls_blocked = False
    if len(families_list) == 0:
        rls_blocked = True
        rls_warning = (
            "0 families returned (RLS is likely enabled). "
            "Run Step 1 of rls_temporary_toggle.sql in Supabase SQL Editor to temporarily disable RLS, "
            "then click Refresh Data."
        )
    elif total_members == 0:
        rls_blocked = True
        rls_warning = (
            f"Loaded {len(families_list)} family(s), but 0 family members were returned because RLS is still enabled "
            "on public.family_members (and public.expenses). Run Step 1 of rls_temporary_toggle.sql in Supabase SQL Editor "
            "to temporarily disable RLS without deleting policies, then click Refresh Data."
        )

    return {
        "ok": True,
        "families": families_list,
        "membersByFamily": members_by_family,
        "rlsBlocked": rls_blocked,
        "rlsWarning": rls_warning,
        "profileCount": len(profiles_by_id),
    }


class PortalHandler(BaseHTTPRequestHandler):
    server_version = "SpendlyHistoricalPortal/1.0"

    def log_message(self, format: str, *args: Any) -> None:
        sys.stdout.write(f"[Portal] {self.address_string()} - {format % args}\n")

    def _send_json(self, status: int, data: Any) -> None:
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_file(self, path: Path, content_type: str) -> None:
        if not path.is_file():
            self._send_json(404, {"error": f"File not found: {path.name}"})
            return
        data = path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _read_json_body(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length", "0") or 0)
        if length <= 0:
            return {}
        raw = self.rfile.read(length).decode("utf-8")
        return json.loads(raw) if raw.strip() else {}

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/", "/index.html"):
            self._send_file(PORTAL_DIR / "index.html", "text/html; charset=utf-8")
            return
        if parsed.path == "/rls_temporary_toggle.sql":
            self._send_file(
                PORTAL_DIR / "rls_temporary_toggle.sql",
                "text/plain; charset=utf-8",
            )
            return
        if parsed.path == "/api/config":
            masked = ""
            if len(DEFAULT_ANON_KEY) > 16:
                masked = f"{DEFAULT_ANON_KEY[:10]}...{DEFAULT_ANON_KEY[-6:]}"
            self._send_json(
                200,
                {
                    "ok": True,
                    "supabaseUrl": DEFAULT_SUPABASE_URL,
                    "hasDefaultKey": bool(DEFAULT_ANON_KEY),
                    "maskedKey": masked,
                    "categories": list(dict.fromkeys([
                        "Food",
                        "Groceries",
                        "Petrol",
                        "Recharges",
                        "Travel",
                        "Gas",
                        "Electricity",
                        "Medical",
                        "Insurances",
                        "Rent",
                        "Shopping",
                        "Entertainment",
                        "Education",
                        "College",
                        "Others",
                    ])),
                    "paymentMethods": ["UPI", "Card", "Cash", "Net Banking"],
                },
            )
            return
        if parsed.path == "/api/health":
            self._send_json(200, {"ok": True})
            return

        self._send_json(404, {"error": "Not found"})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        try:
            body = self._read_json_body()
        except json.JSONDecodeError as exc:
            self._send_json(400, {"ok": False, "error": f"Invalid JSON body: {exc}"})
            return

        try:
            supabase_url, api_key = resolve_credentials(body)
        except ValueError as exc:
            self._send_json(400, {"ok": False, "error": str(exc)})
            return

        if parsed.path == "/api/bootstrap":
            try:
                result = fetch_families_and_members(supabase_url, api_key)
                self._send_json(200 if result.get("ok") else 400, result)
            except ConnectionError as exc:
                self._send_json(502, {"ok": False, "error": str(exc)})
            return

        if parsed.path == "/api/expenses/bulk":
            rows = body.get("rows")
            if not isinstance(rows, list) or not rows:
                self._send_json(400, {"ok": False, "error": "No expense rows provided."})
                return

            allow_pre_2020 = bool(body.get("allowPre2020", False))
            allow_blank_description = bool(body.get("allowBlankDescription", False))

            validated: list[tuple[int, dict[str, Any]]] = []
            validation_errors: list[dict[str, Any]] = []

            for item in rows:
                client_idx = int(item.get("_rowIndex", len(validated) + len(validation_errors)))
                try:
                    clean = validate_expense_row(
                        item,
                        client_idx,
                        allow_pre_2020=allow_pre_2020,
                        allow_blank_description=allow_blank_description,
                    )
                    validated.append((client_idx, clean))
                except ValueError as exc:
                    validation_errors.append({"rowIndex": client_idx, "error": str(exc)})

            if validation_errors:
                self._send_json(
                    400,
                    {
                        "ok": False,
                        "error": validation_errors[0]["error"],
                        "rowErrors": validation_errors,
                    },
                )
                return

            saved_results: list[dict[str, Any]] = []
            failed_results: list[dict[str, Any]] = []
            rls_blocked = False

            chunk_size = 50
            for start in range(0, len(validated), chunk_size):
                chunk = validated[start : start + chunk_size]
                payload = [clean for _, clean in chunk]
                try:
                    status, resp_body = supabase_request(
                        supabase_url,
                        api_key,
                        "POST",
                        "expenses",
                        payload=payload,
                        extra_headers={"Prefer": "return=representation"},
                    )
                except ConnectionError as exc:
                    for idx, _ in chunk:
                        failed_results.append({"rowIndex": idx, "error": str(exc)})
                    continue

                if status < 400 and isinstance(resp_body, list):
                    for (idx, _), created in zip(chunk, resp_body):
                        saved_results.append(
                            {
                                "rowIndex": idx,
                                "id": created.get("id"),
                                "expense_date": created.get("expense_date"),
                            }
                        )
                else:
                    if is_rls_error(status, resp_body):
                        rls_blocked = True
                    err_msg = format_supabase_error(status, resp_body)
                    for idx, _ in chunk:
                        failed_results.append({"rowIndex": idx, "error": err_msg})

            self._send_json(
                200 if not failed_results else 207,
                {
                    "ok": len(failed_results) == 0,
                    "rlsBlocked": rls_blocked,
                    "savedCount": len(saved_results),
                    "failedCount": len(failed_results),
                    "saved": saved_results,
                    "failed": failed_results,
                },
            )
            return

        if parsed.path == "/api/expenses/recent":
            family_id = str(body.get("familyId") or "").strip()
            limit = min(max(int(body.get("limit") or 100), 1), 300)
            query = (
                "expenses?select=id,family_id,created_by,amount,category,description,"
                f"payment_method,expense_date,created_at&order=expense_date.desc,created_at.desc&limit={limit}"
            )
            if family_id:
                query += f"&family_id=eq.{urllib.parse.quote(family_id)}"
            try:
                status, rows = supabase_request(supabase_url, api_key, "GET", query)
            except ConnectionError as exc:
                self._send_json(502, {"ok": False, "error": str(exc)})
                return

            if status >= 400:
                self._send_json(
                    400,
                    {
                        "ok": False,
                        "rlsBlocked": is_rls_error(status, rows),
                        "error": format_supabase_error(status, rows),
                    },
                )
                return

            self._send_json(200, {"ok": True, "expenses": rows or []})
            return

        if parsed.path == "/api/expenses/delete":
            expense_id = str(body.get("id") or "").strip()
            if not expense_id:
                self._send_json(400, {"ok": False, "error": "Expense ID is required."})
                return
            try:
                status, resp = supabase_request(
                    supabase_url,
                    api_key,
                    "DELETE",
                    f"expenses?id=eq.{urllib.parse.quote(expense_id)}",
                )
            except ConnectionError as exc:
                self._send_json(502, {"ok": False, "error": str(exc)})
                return

            if status >= 400:
                self._send_json(
                    400,
                    {
                        "ok": False,
                        "rlsBlocked": is_rls_error(status, resp),
                        "error": format_supabase_error(status, resp),
                    },
                )
                return
            self._send_json(200, {"ok": True})
            return

        self._send_json(404, {"error": "Not found"})


def pick_free_port(preferred: int = 8765) -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        if s.connect_ex(("127.0.0.1", preferred)) != 0:
            return preferred
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def open_windows_portal(url: str) -> None:
    edge_paths = [
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ]
    chrome_paths = [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    ]
    for exe in edge_paths + chrome_paths:
        if os.path.isfile(exe):
            try:
                subprocess.Popen(
                    [exe, f"--app={url}", "--window-size=1360,860"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                return
            except OSError:
                pass
    webbrowser.open(url)


def main() -> None:
    parser = argparse.ArgumentParser(description="Spendly Historical Data Entry Portal")
    parser.add_argument("--port", type=int, default=8765, help="Local port (default: 8765)")
    parser.add_argument("--no-browser", action="store_true", help="Do not auto-open browser")
    args = parser.parse_args()

    port = pick_free_port(args.port)
    server = ThreadingHTTPServer(("127.0.0.1", port), PortalHandler)
    portal_url = f"http://127.0.0.1:{port}"

    print("=" * 64)
    print("  Spendly Historical Expense Portal (Windows)")
    print(f"  Local URL   : {portal_url}")
    print(f"  Supabase    : {DEFAULT_SUPABASE_URL or '(not auto-detected)'}")
    print("  Press Ctrl+C to stop the portal server.")
    print("=" * 64)

    if not args.no_browser:
        open_windows_portal(portal_url)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down Spendly Historical Portal...")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
