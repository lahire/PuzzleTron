#!/usr/bin/env python3
"""Curate a pre-verified Public Domain / CC0 painting manifest from Wikimedia Commons.

Outputs ``assets/paintings/remote_manifest.json`` without downloading image binaries.
Uses only Python standard library modules for zero external dependencies.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import gzip
import html
import http.client
import json
import math
import os
from pathlib import Path
import re
import time
import urllib.error
import urllib.parse
import urllib.request
import zlib

# Política de User-Agent y cortesía de Wikimedia Commons:
# Wikimedia requiere un User-Agent identificable con proyecto, URL y propósito,
# además de maxlag=5 y pausas >= 1.0 s entre peticiones para no saturar los servidores.
WIKIMEDIA_API_URL = "https://commons.wikimedia.org/w/api.php"
USER_AGENT = (
    "PuzzleTron/1.0 "
    "(https://github.com/lahire/PuzzleTron; educational open-source puzzle game)"
)
MAXLAG_SECONDS = 5
MIN_REQUEST_INTERVAL_SEC = 1.05
REQUEST_TIMEOUT_SEC = 30
MAX_RETRIES = 3
CATEGORY_PAGE_LIMIT = 50

MIN_WIDTH = 600
MIN_HEIGHT = 450
MIN_ASPECT_RATIO = 0.75
MAX_ASPECT_RATIO = 1.85
ALLOWED_MIMES = ("image/jpeg", "image/png")
REQUIRED_UPLOAD_PREFIX = "https://upload.wikimedia.org/"

# Lista blanca estricta y términos prohibidos para evitar falsos positivos de licencia.
FORBIDDEN_LICENSE_TERMS = (
    "cc-by",
    "cc by",
    "cc_by",
    "creative commons attribution",
    "by-sa",
    "by-nc",
    "by-nd",
    "share-alike",
    "share alike",
    "sharealike",
    "non-commercial",
    "non commercial",
    "noncommercial",
    "no-derivatives",
    "no derivatives",
    "gfdl",
    "gnu free documentation",
    "copyright",
    "fair use",
    "fair-use",
    "trademark",
    "personality rights",
    "personality-rights",
    "insignia",
    "all rights reserved",
)
BENIGN_RESTRICTION_VALUES = ("", "none", "no", "false", "n/a")

# Categorías curadas de pintura e impresión clásica en dominio público.
CURATED_CATEGORIES: list[tuple[str, str]] = [
    ("Category:Paintings_in_the_Metropolitan_Museum_of_Art", "Metropolitan Museum of Art"),
    ("Category:Paintings_in_the_Art_Institute_of_Chicago", "Art Institute of Chicago"),
    ("Category:Paintings_in_the_Rijksmuseum", "Rijksmuseum"),
    ("Category:Paintings_in_the_Louvre", "Louvre Museum"),
    ("Category:Paintings_in_the_National_Gallery,_London", "National Gallery, London"),
    ("Category:Impressionist_paintings", "Impressionism"),
    ("Category:Ukiyo-e_prints", "Ukiyo-e"),
    ("Category:Dutch_Golden_Age_paintings", "Dutch Golden Age"),
    ("Category:Renaissance_paintings", "Renaissance"),
    ("Category:Romantic_paintings", "Romanticism"),
]

_TAG_BREAK_RE = re.compile(r"(?i)<\s*(?:br|/p|/div|/li|/tr)\b[^>]*>")
_HTML_TAG_RE = re.compile(r"<[^>]+>")
_QS_LEAK_RE = re.compile(
    r"(?i)\s*(?:date|title|label|institution|wga|creator|artist|author|credit)\s*QS:.*$"
)
_WHITESPACE_RE = re.compile(r"\s+")
_PUNCT_RE = re.compile(r"[^\w\s]")
_FILE_EXT_RE = re.compile(r"\.(?:jpe?g|png|webp|tiff?|gif|svg)$", re.IGNORECASE)


def clean_wikimedia_metadata(text: str) -> str:
    """Strip Wikimedia QuickStatements leakage and deduplicate repeated {{Unknown}} strings."""
    cleaned = text.replace("\u00a0", " ")
    cleaned = _QS_LEAK_RE.sub("", cleaned)
    cleaned = _WHITESPACE_RE.sub(" ", cleaned).strip()
    if len(cleaned) >= 8 and len(cleaned) % 2 == 0:
        half_len = len(cleaned) // 2
        first_half = cleaned[:half_len]
        if first_half == cleaned[half_len:] and (
            " " in first_half or first_half.lower().startswith("unknown")
        ):
            cleaned = first_half.strip()
    return cleaned


def clean_html_text(raw: object) -> str:
    """Strip HTML tags, unescape entities, clean Wikimedia metadata, and collapse whitespace."""
    if raw is None:
        return ""
    text = str(raw)
    text = _TAG_BREAK_RE.sub(" ", text)
    text = _HTML_TAG_RE.sub("", text)
    text = html.unescape(text)
    return clean_wikimedia_metadata(text)


def clean_file_title(page_title: str) -> str:
    """Extract a readable title from a Wikimedia ``File:...`` page title."""
    cleaned = page_title.strip()
    if cleaned.lower().startswith("file:"):
        cleaned = cleaned[5:]
    cleaned = _FILE_EXT_RE.sub("", cleaned)
    cleaned = cleaned.replace("_", " ")
    return _WHITESPACE_RE.sub(" ", cleaned).strip()


def normalize_title(title: str) -> str:
    """Normalize a painting title for case/punctuation-insensitive deduplication."""
    lowered = title.lower()
    no_punct = _PUNCT_RE.sub(" ", lowered)
    return _WHITESPACE_RE.sub(" ", no_punct).strip()


def normalize_commons_url(url: str) -> str:
    """Normalize a Wikimedia Commons File URL for reliable deduplication."""
    if not url:
        return ""
    decoded = urllib.parse.unquote(url.strip())
    if decoded.startswith("http://"):
        decoded = "https://" + decoded[7:]
    if "/wiki/File:" in decoded:
        prefix, rest = decoded.split("/wiki/File:", 1)
        decoded = f"{prefix}/wiki/File:{rest.replace(' ', '_')}"
    return decoded.lower()


def _extmeta_value(extmetadata: dict, key: str) -> str:
    """Safely read and clean a field from Wikimedia ``extmetadata``."""
    entry = extmetadata.get(key)
    if isinstance(entry, dict):
        return clean_html_text(entry.get("value", ""))
    return ""


def is_strict_public_domain(extmetadata: dict) -> tuple[bool, str]:
    """Verify that the entry is strictly Public Domain or CC0.

    Revisa la lista blanca de ``LicenseShortName`` y rechaza cualquier mención
    a atribuciones CC-BY, restricciones no comerciales, copyright o uso legítimo
    en ``LicenseShortName``, ``UsageTerms``, ``Restrictions`` o ``Copyrighted``.
    """
    license_short = _extmeta_value(extmetadata, "LicenseShortName")
    license_code = _extmeta_value(extmetadata, "License")
    license_norm = license_short.strip().lower()
    license_code_norm = license_code.strip().lower()

    is_whitelisted = (
        license_norm == "public domain"
        or license_norm == "cc0"
        or license_norm.startswith("pd-")
        or license_norm.startswith("cc0")
    )
    if not is_whitelisted:
        return False, license_short

    usage_terms_norm = _extmeta_value(extmetadata, "UsageTerms").lower()
    restrictions_norm = _extmeta_value(extmetadata, "Restrictions").lower()
    copyrighted_raw = _extmeta_value(extmetadata, "Copyrighted").lower()
    attribution_req_raw = _extmeta_value(extmetadata, "AttributionRequired").lower()

    if copyrighted_raw and copyrighted_raw != "false":
        return False, license_short

    if attribution_req_raw in ("true", "yes", "1"):
        return False, license_short

    if restrictions_norm not in BENIGN_RESTRICTION_VALUES:
        return False, license_short

    combined_fields = (license_norm, license_code_norm, usage_terms_norm, restrictions_norm)
    for field_text in combined_fields:
        for forbidden in FORBIDDEN_LICENSE_TERMS:
            if forbidden in field_text:
                return False, license_short

    return True, license_short


def parse_retry_after(headers: object) -> float:
    """Parse numeric seconds or HTTP-date ``Retry-After`` header if present."""
    if headers is None or not hasattr(headers, "get"):
        return 0.0
    raw = headers.get("Retry-After")
    if not raw:
        return 0.0
    text = str(raw).strip()
    try:
        seconds = float(text)
        if not math.isfinite(seconds):
            return 0.0
        return max(0.0, seconds)
    except ValueError:
        pass
    try:
        retry_dt = parsedate_to_datetime(text)
        if retry_dt is None:
            return 0.0
        if retry_dt.tzinfo is None:
            retry_dt = retry_dt.replace(tzinfo=timezone.utc)
        delta = (retry_dt - datetime.now(timezone.utc)).total_seconds()
        if not math.isfinite(delta):
            return 0.0
        return max(0.0, delta)
    except (TypeError, ValueError, OverflowError):
        return 0.0


def _decode_response_body(raw_bytes: bytes, content_encoding: str | None) -> str:
    """Decompress gzip/deflate API responses when encoded and decode as UTF-8."""
    encoding = (content_encoding or "").strip().lower()
    encodings = [part.strip() for part in encoding.split(",") if part.strip()]
    if "gzip" in encodings:
        raw_bytes = gzip.decompress(raw_bytes)
    elif "deflate" in encodings:
        raw_bytes = zlib.decompress(raw_bytes)
    return raw_bytes.decode("utf-8", errors="replace")


class WikimediaClient:
    """Polite Wikimedia Commons API client enforcing rate limits and backoff."""

    def __init__(self, min_interval: float = MIN_REQUEST_INTERVAL_SEC) -> None:
        self._min_interval = max(1.0, min_interval)
        self._last_request_ts = 0.0

    def _wait_polite_interval(self) -> None:
        # Pausa obligatoria >= 1.0 s entre solicitudes para cumplir las normas de la API.
        elapsed = time.monotonic() - self._last_request_ts
        if self._last_request_ts > 0.0 and elapsed < self._min_interval:
            time.sleep(self._min_interval - elapsed)

    def query(self, params: dict[str, str]) -> dict | None:
        """Execute a GET query against Wikimedia Commons with maxlag and retries."""
        full_params = dict(params)
        full_params["format"] = "json"
        full_params["maxlag"] = str(MAXLAG_SECONDS)
        url = f"{WIKIMEDIA_API_URL}?{urllib.parse.urlencode(full_params)}"
        headers = {
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
            "Accept-Encoding": "gzip",
        }

        for attempt in range(MAX_RETRIES + 1):
            self._wait_polite_interval()
            req = urllib.request.Request(url, headers=headers, method="GET")

            try:
                try:
                    with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT_SEC) as resp:
                        resp_headers = resp.headers
                        raw_bytes = resp.read()
                finally:
                    self._last_request_ts = time.monotonic()

                body = _decode_response_body(
                    raw_bytes,
                    resp_headers.get("Content-Encoding") if resp_headers else None,
                )
                data = json.loads(body)
            except urllib.error.HTTPError as exc:
                retry_after = parse_retry_after(exc.headers)
                if exc.code in (429, 503):
                    if attempt >= MAX_RETRIES:
                        print(f"[WARN] HTTP {exc.code} tras {MAX_RETRIES} reintentos; omitiendo lote.")
                        return None
                    wait_sec = max(retry_after, 2.0 * (2**attempt), self._min_interval)
                    print(f"[WAIT] HTTP {exc.code} (Retry-After={retry_after:.1f}s); esperando {wait_sec:.1f}s...")
                    time.sleep(wait_sec)
                    continue
                print(f"[WARN] HTTP {exc.code} no recuperable en consulta API; omitiendo lote.")
                return None
            except (
                urllib.error.URLError,
                TimeoutError,
                http.client.HTTPException,
                OSError,
                gzip.BadGzipFile,
                zlib.error,
                EOFError,
                json.JSONDecodeError,
            ) as exc:
                if attempt >= MAX_RETRIES:
                    print(f"[WARN] Error de red/JSON tras {MAX_RETRIES} reintentos ({exc}); omitiendo lote.")
                    return None
                wait_sec = max(2.0 * (2**attempt), self._min_interval)
                print(f"[WAIT] Error transitorio ({exc}); reintentando en {wait_sec:.1f}s...")
                time.sleep(wait_sec)
                continue

            if not isinstance(data, dict):
                print("[WARN] Respuesta API inesperada (JSON no es objeto); omitiendo lote.")
                return None

            api_error = data.get("error")
            if isinstance(api_error, dict):
                if api_error.get("code") == "maxlag":
                    retry_after = parse_retry_after(resp_headers)
                    if attempt >= MAX_RETRIES:
                        print(f"[WARN] Error maxlag tras {MAX_RETRIES} reintentos; omitiendo lote.")
                        return None
                    wait_sec = max(retry_after, 2.0 * (2**attempt), self._min_interval)
                    print(f"[WAIT] API maxlag; esperando {wait_sec:.1f}s antes de reintentar...")
                    time.sleep(wait_sec)
                    continue
                print(f"[WARN] Error API Wikimedia ({api_error.get('code')}): {api_error.get('info', '')}")
                return None

            return data

        return None


def load_existing_dedup_sets(catalog_path: Path) -> tuple[set[str], set[str], set[str]]:
    """Load normalized URLs, titles, and IDs from ``paintings_catalog.json``."""
    urls: set[str] = set()
    titles: set[str] = set()
    ids: set[str] = set()

    if not catalog_path.is_file():
        return urls, titles, ids

    with catalog_path.open("r", encoding="utf-8") as fh:
        data = json.load(fh)

    if not isinstance(data, list):
        return urls, titles, ids

    for entry in data:
        if not isinstance(entry, dict):
            continue
        pid = str(entry.get("id", "")).strip()
        if pid:
            ids.add(pid)
        norm_url = normalize_commons_url(str(entry.get("commons_url", "")))
        if norm_url:
            urls.add(norm_url)
        norm_title = normalize_title(str(entry.get("title", "")))
        if norm_title:
            titles.add(norm_title)

    return urls, titles, ids


def derive_thumb_240(thumb_1024_url: str) -> str:
    """Derive a 240px thumbnail URL when a ``/thumb/.../1024px-...`` URL is given."""
    if "/thumb/" in thumb_1024_url and "/" in thumb_1024_url:
        prefix, filename = thumb_1024_url.rsplit("/", 1)
        if filename.startswith("1024px-"):
            return f"{prefix}/240px-{filename[len('1024px-'):]}"
    return thumb_1024_url


def build_manifest_entry(
    page: dict,
    collection: str,
    seen_urls: set[str],
    seen_titles: set[str],
    seen_ids: set[str],
    stats: dict[str, int],
) -> dict | None:
    """Validate and transform a single Wikimedia page into a manifest record."""
    imageinfo_list = page.get("imageinfo")
    if not isinstance(imageinfo_list, list) or not imageinfo_list:
        stats["rejected_metadata"] += 1
        return None

    info = imageinfo_list[0]
    if not isinstance(info, dict):
        stats["rejected_metadata"] += 1
        return None

    mime = str(info.get("mime", "")).strip().lower()
    if mime not in ALLOWED_MIMES:
        stats["rejected_mime"] += 1
        return None

    extmetadata = info.get("extmetadata")
    if not isinstance(extmetadata, dict):
        stats["rejected_license"] += 1
        return None

    # Validación estricta de dominio público / CC0 antes de procesar dimensiones o textos.
    license_ok, license_label = is_strict_public_domain(extmetadata)
    if not license_ok:
        stats["rejected_license"] += 1
        return None

    try:
        width = int(info.get("width", 0))
        height = int(info.get("height", 0))
    except (TypeError, ValueError):
        stats["rejected_aspect_size"] += 1
        return None

    if width < MIN_WIDTH or height < MIN_HEIGHT or height <= 0:
        stats["rejected_aspect_size"] += 1
        return None

    aspect = width / height
    if aspect < MIN_ASPECT_RATIO or aspect > MAX_ASPECT_RATIO:
        stats["rejected_aspect_size"] += 1
        return None

    image_url = str(info.get("thumburl") or "").strip()
    if not image_url and width < 1024:
        image_url = str(info.get("url") or "").strip()
    if not image_url.startswith(REQUIRED_UPLOAD_PREFIX):
        stats["rejected_metadata"] += 1
        return None
    thumb_url = derive_thumb_240(image_url)

    artist = _extmeta_value(extmetadata, "Artist")
    object_name = _extmeta_value(extmetadata, "ObjectName")
    page_title = str(page.get("title", "")).strip()
    title = object_name if object_name else clean_file_title(page_title)
    if not title or not artist:
        stats["rejected_metadata"] += 1
        return None

    date_str = _extmeta_value(extmetadata, "DateTimeOriginal")
    credit = _extmeta_value(extmetadata, "Credit")

    commons_url = str(info.get("descriptionurl") or "").strip()
    if commons_url.startswith("http://"):
        commons_url = "https://" + commons_url[7:]
    if not commons_url and page_title:
        encoded_title = urllib.parse.quote(page_title.replace(" ", "_"), safe=":/")
        commons_url = f"https://commons.wikimedia.org/wiki/{encoded_title}"
    if not commons_url:
        stats["rejected_metadata"] += 1
        return None

    pageid = page.get("pageid")
    if isinstance(pageid, bool) or not isinstance(pageid, int) or pageid <= 0:
        stats["rejected_metadata"] += 1
        return None
    entry_id = f"wm_{pageid}"

    norm_url = normalize_commons_url(commons_url)
    norm_title = normalize_title(title)

    if (
        (norm_url and norm_url in seen_urls)
        or (norm_title and norm_title in seen_titles)
        or (entry_id and entry_id in seen_ids)
    ):
        stats["duplicates_skipped"] += 1
        return None

    if norm_url:
        seen_urls.add(norm_url)
    if norm_title:
        seen_titles.add(norm_title)
    if entry_id:
        seen_ids.add(entry_id)

    return {
        "id": entry_id,
        "title": title,
        "artist": artist,
        "date": date_str,
        "credit": credit,
        "license": license_label,
        "source": "Wikimedia Commons",
        "collection": collection,
        "commons_url": commons_url,
        "image_url": image_url,
        "thumb_url": thumb_url,
        "width": width,
        "height": height,
        "mime": mime,
    }


def write_json_atomic(path: Path, payload: list[dict]) -> None:
    """Atomically write JSON with UTF-8 encoding via a sibling temporary file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_name(f"{path.name}.tmp")
    try:
        with tmp_path.open("w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def curate_manifest(
    target: int,
    catalog_path: Path,
    client: WikimediaClient,
) -> tuple[list[dict], dict[str, int], dict[str, int]]:
    """Query curated categories round-robin until ``target`` valid entries are collected."""
    seen_urls, seen_titles, seen_ids = load_existing_dedup_sets(catalog_path)
    manifest: list[dict] = []
    stats = {
        "rejected_license": 0,
        "rejected_aspect_size": 0,
        "rejected_mime": 0,
        "rejected_metadata": 0,
        "duplicates_skipped": 0,
    }
    collection_counts: dict[str, int] = {name: 0 for _, name in CURATED_CATEGORIES}

    # Estado de paginación por categoría para alternar colecciones en round-robin.
    category_states: list[dict] = [
        {
            "category": cat,
            "collection": col,
            "continue_params": {},
            "seen_continues": set(),
            "exhausted": False,
        }
        for cat, col in CURATED_CATEGORIES
    ]

    while len(manifest) < target:
        any_active = False
        for state in category_states:
            if len(manifest) >= target:
                break
            if state["exhausted"]:
                continue

            any_active = True
            params: dict[str, str] = {
                "action": "query",
                "generator": "categorymembers",
                "gcmtitle": state["category"],
                "gcmtype": "file",
                "gcmlimit": str(CATEGORY_PAGE_LIMIT),
                "prop": "imageinfo",
                "iiprop": "url|size|mime|extmetadata",
                "iiurlwidth": "1024",
            }
            params.update(state["continue_params"])

            data = client.query(params)
            if data is None:
                state["exhausted"] = True
                continue

            query_obj = data.get("query")
            pages = query_obj.get("pages", {}) if isinstance(query_obj, dict) else {}
            if isinstance(pages, dict):
                for page in pages.values():
                    if len(manifest) >= target:
                        break
                    if not isinstance(page, dict):
                        continue
                    record = build_manifest_entry(
                        page=page,
                        collection=state["collection"],
                        seen_urls=seen_urls,
                        seen_titles=seen_titles,
                        seen_ids=seen_ids,
                        stats=stats,
                    )
                    if record is not None:
                        manifest.append(record)
                        collection_counts[state["collection"]] += 1

            cont = data.get("continue")
            if isinstance(cont, dict) and cont:
                next_continue = {str(k): str(v) for k, v in cont.items()}
                token_key = tuple(sorted(next_continue.items()))
                if token_key in state["seen_continues"]:
                    print(f"[WARN] Token continue repetido en {state['category']}; deteniendo paginación.")
                    state["exhausted"] = True
                else:
                    state["seen_continues"].add(token_key)
                    state["continue_params"] = next_continue
            else:
                state["exhausted"] = True

        if not any_active:
            break

    return manifest, stats, collection_counts


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    repo_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="Curate a pre-verified Public Domain / CC0 painting manifest from Wikimedia Commons."
    )
    parser.add_argument(
        "--target",
        type=int,
        default=550,
        help="Target number of curated paintings to include (default: 550).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Run queries and print summary without writing remote_manifest.json.",
    )
    parser.add_argument(
        "--catalog",
        type=Path,
        default=repo_root / "assets" / "paintings" / "paintings_catalog.json",
        help="Path to existing local paintings_catalog.json for deduplication.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=repo_root / "assets" / "paintings" / "remote_manifest.json",
        help="Destination path for remote_manifest.json.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """Entry point."""
    args = parse_args(argv)
    if args.target <= 0:
        print("[ERROR] --target must be a positive integer.")
        return 1

    client = WikimediaClient()
    manifest, stats, collection_counts = curate_manifest(
        target=args.target,
        catalog_path=args.catalog,
        client=client,
    )

    if args.dry_run:
        print(f"[DRY-RUN] No file written (would write {len(manifest)} entries to {args.output}).")
    else:
        write_json_atomic(args.output, manifest)
        print(f"[OK] Wrote {len(manifest)} entries atomically to {args.output}")

    print("\n--- Curation Summary ---")
    print(f"Accepted:               {len(manifest)} / {args.target}")
    print(f"Rejected (license):     {stats['rejected_license']}")
    print(f"Rejected (aspect/size): {stats['rejected_aspect_size']}")
    print(f"Rejected (mime):        {stats['rejected_mime']}")
    print(f"Rejected (metadata):    {stats['rejected_metadata']}")
    print(f"Duplicates skipped:     {stats['duplicates_skipped']}")
    print("Per collection:")
    for collection_name, count in collection_counts.items():
        print(f"  - {collection_name}: {count}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
