#!/usr/bin/env python3
"""Pengujian blackbox REST API Biodiversitas Borneo untuk aplikasi KalimantanBio Mobile.

Skrip ini menguji server dari sisi luar, persis seperti aplikasi mobile
memanggilnya. Setiap skenario dipetakan ke use case di Bab 3 (UC-01 s.d. UC-08).
Hasilnya ditulis sebagai tabel Markdown dan CSV yang bisa langsung dipakai di
bab pengujian.

Hanya memakai pustaka standar Python 3.9+, jadi tidak perlu `pip install`.

Contoh:

    python tool/blackbox_api.py                                  # produksi
    python tool/blackbox_api.py --base-url http://localhost:8001 # Docker lokal
    python tool/blackbox_api.py --read-only                      # tanpa membuat laporan

Laporan yang dibuat tes memakai `client_id` berawalan `bbt-` dan nama pelapor
`[BBT] Blackbox Test`. Hapus setelah pengujian dengan perintah server:

    python manage.py hapus_laporan_uji            # lihat dulu
    python manage.py hapus_laporan_uji --apply    # hapus
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zlib
from dataclasses import dataclass
from dataclasses import field
from datetime import datetime
from datetime import timezone
from pathlib import Path
from typing import Callable

REPORTER_NAME = "[BBT] Blackbox Test"
REPORTER_EMAIL = "blackbox.test@example.com"
REPORTER_PHONE = "081234567890"
# Titik di Kota Balikpapan, sekitar 15 km dari Kebun Raya Balikpapan.
LAT, LNG = "-1.2719931", "116.875778"
USER_AGENT = "KalimantanBioMobile-Blackbox/1.0"


# ----------------------------------------------------------------------
# HTTP sederhana (tanpa dependensi)
# ----------------------------------------------------------------------
@dataclass
class Resp:
    status: int
    body: bytes
    headers: dict

    @property
    def text(self) -> str:
        return self.body.decode("utf-8", "replace")

    def json(self):
        try:
            return json.loads(self.body or b"null")
        except ValueError:
            return None


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def http(method, url, *, fields=None, files=None, follow=True, timeout=60) -> Resp:
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json, text/html"}
    data = None
    if fields is not None or files is not None:
        boundary = "----bbt" + uuid.uuid4().hex
        parts = []
        for name, value in (fields or {}).items():
            parts.append(
                f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n'
                f"{value}\r\n".encode()
            )
        for name, (filename, content, ctype) in (files or {}).items():
            parts.append(
                (
                    f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; '
                    f'filename="{filename}"\r\nContent-Type: {ctype}\r\n\r\n'
                ).encode()
                + content
                + b"\r\n"
            )
        parts.append(f"--{boundary}--\r\n".encode())
        data = b"".join(parts)
        headers["Content-Type"] = f"multipart/form-data; boundary={boundary}"
    request = urllib.request.Request(url, data=data, method=method, headers=headers)
    opener = (
        urllib.request.build_opener()
        if follow
        else urllib.request.build_opener(_NoRedirect)
    )
    try:
        with opener.open(request, timeout=timeout) as response:
            return Resp(response.status, response.read(), dict(response.headers))
    except urllib.error.HTTPError as error:
        return Resp(error.code, error.read() or b"", dict(error.headers or {}))


def png_bytes(width=64, height=64, rgb=(34, 139, 34)) -> bytes:
    """Gambar PNG polos, dibuat tanpa pustaka gambar."""
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))

    def chunk(tag, payload):
        return (
            struct.pack(">I", len(payload))
            + tag
            + payload
            + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
        )

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


# ----------------------------------------------------------------------
# Kerangka skenario
# ----------------------------------------------------------------------
PASS, FAIL, SKIP = "Berhasil", "Gagal", "Dilewati"


@dataclass
class Case:
    code: str
    use_case: str
    scenario: str
    test_data: str
    expected: str
    run: Callable[["Ctx"], tuple[str, str]]
    writes: bool = False


@dataclass
class Ctx:
    base: str
    run_id: str
    counter: int = 0
    species: list = field(default_factory=list)
    lookup_species: dict | None = None
    native_species: dict | None = None
    endemic_species: dict | None = None
    unknown_client_id: str | None = None

    def api(self, path: str) -> str:
        return f"{self.base}/api/v1/{path}"

    def url(self, path: str) -> str:
        return f"{self.base}{path}"

    def client_id(self) -> str:
        self.counter += 1
        return f"bbt-{self.run_id}-{self.counter:03d}"

    def report_fields(self, **extra) -> dict:
        data = {
            "client_id": self.client_id(),
            "created_at": datetime.now(timezone.utc).isoformat(),
            "model_version": "blackbox",
            "reporter_name": REPORTER_NAME,
            "reporter_email": REPORTER_EMAIL,
            "reporter_phone": REPORTER_PHONE,
        }
        data.update({k: v for k, v in extra.items() if v is not None})
        return {k: v for k, v in data.items() if v != "__omit__"}


def image_file(name="flora.png", content=None, ctype="image/png"):
    return {"image": (name, content if content is not None else png_bytes(), ctype)}


def expect_status(resp: Resp, *codes: int, check=None) -> tuple[str, str]:
    detail = _short(resp)
    if resp.status not in codes:
        return FAIL, f"HTTP {resp.status}. {detail}"
    if check is not None:
        problem = check(resp)
        if problem:
            return FAIL, f"HTTP {resp.status}, tetapi {problem}"
    return PASS, f"HTTP {resp.status}. {detail}"


def _short(resp: Resp) -> str:
    data = resp.json()
    if isinstance(data, dict):
        for key in ("error", "detail", "message"):
            if key in data:
                return str(data[key])[:140]
        keys = ", ".join(list(data)[:6])
        return f"JSON berisi: {keys}"
    if "html" in resp.headers.get("Content-Type", ""):
        return "Halaman HTML dimuat."
    return resp.text[:120].replace("\n", " ")


# ----------------------------------------------------------------------
# Persiapan data: cari spesies yang benar-benar ada di server
# ----------------------------------------------------------------------
def discover(ctx: Ctx) -> None:
    resp = http("GET", ctx.api("species/?kingdom=Plantae&page_size=100"))
    data = resp.json() or {}
    ctx.species = data.get("results", []) if isinstance(data, dict) else []
    for item in ctx.species:
        kind = (item.get("type") or "").lower()
        if kind == "endemic" and ctx.endemic_species is None:
            ctx.endemic_species = item
        elif kind and kind != "endemic" and ctx.native_species is None:
            ctx.native_species = item
    # Spesies yang bisa dicari lewat ai_key (kelas model 0..74).
    for key in range(75):
        resp = http("GET", ctx.api(f"species/lookup/?ai_key={key}"))
        if resp.status == 200:  # noqa: PLR2004
            ctx.lookup_species = resp.json()
            break


# ----------------------------------------------------------------------
# Skenario
# ----------------------------------------------------------------------
def _has(keys):
    def check(resp):
        data = resp.json()
        if not isinstance(data, dict):
            return "respons bukan JSON objek"
        missing = [k for k in keys if k not in data]
        return f"kolom hilang: {', '.join(missing)}" if missing else None

    return check


def c_species_list(ctx):
    resp = http("GET", ctx.api("species/?kingdom=Plantae&page_size=5"))
    return expect_status(
        resp,
        200,
        check=lambda r: None if (r.json() or {}).get("results") else "daftar spesies kosong",
    )


def c_lookup_ai_key(ctx):
    if ctx.lookup_species is None:
        return FAIL, "Tidak ada satu pun ai_key 0-74 yang dikenali server. Jalankan assign_model_ai_keys."
    data = ctx.lookup_species
    return PASS, (
        f"HTTP 200. ai_key {data.get('ai_key')} → {data.get('scientific_name')} "
        f"(type={data.get('type')}, is_verified={data.get('is_verified')})"
    )


def c_lookup_name(ctx):
    if not ctx.species:
        return SKIP, "Daftar spesies kosong."
    name = ctx.species[0]["scientific_name"]
    resp = http(
        "GET", ctx.api("species/lookup/?" + urllib.parse.urlencode({"scientific_name": name}))
    )
    return expect_status(resp, 200, check=_has(["scientific_name", "type", "is_verified"]))


def c_lookup_bad_key(ctx):
    return expect_status(http("GET", ctx.api("species/lookup/?ai_key=abc")), 400)


def c_lookup_missing(ctx):
    return expect_status(http("GET", ctx.api("species/lookup/?ai_key=99999")), 404)


def c_lookup_empty(ctx):
    return expect_status(http("GET", ctx.api("species/lookup/")), 400)


def c_unknown_ok(ctx):
    fields = ctx.report_fields(
        ai_key="15", confidence="0.4576", allow_training="true", latitude=LAT, longitude=LNG
    )
    resp = http("POST", ctx.api("reports/unknown-images/"), fields=fields, files=image_file())
    if resp.status == 201:  # noqa: PLR2004
        ctx.unknown_client_id = fields["client_id"]

    def check(r):
        data = r.json() or {}
        if data.get("report_type") != "UNKNOWN_IMAGE":
            return "report_type bukan UNKNOWN_IMAGE"
        if data.get("review_status") != "NEEDS_REVIEW":
            return "status tinjauan bukan NEEDS_REVIEW"
        return None

    return expect_status(resp, 201, check=check)


def c_unknown_retry(ctx):
    if ctx.unknown_client_id is None:
        return SKIP, "Skenario pengiriman pertama gagal."
    fields = ctx.report_fields(ai_key="15", confidence="0.4576")
    fields["client_id"] = ctx.unknown_client_id
    resp = http("POST", ctx.api("reports/unknown-images/"), fields=fields, files=image_file())
    return expect_status(
        resp,
        200,
        check=lambda r: None if (r.json() or {}).get("duplicate") is True else "duplicate bukan true",
    )


def c_unknown_no_image(ctx):
    resp = http("POST", ctx.api("reports/unknown-images/"), fields=ctx.report_fields())
    return expect_status(resp, 400)


def c_unknown_bad_format(ctx):
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(),
        files=image_file("catatan.txt", b"bukan gambar", "text/plain"),
    )
    return expect_status(resp, 400)


def c_unknown_half_coord(ctx):
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(latitude=LAT),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_unknown_bad_email(ctx):
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(reporter_email="bukan-email"),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_unknown_bad_phone(ctx):
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(reporter_phone="12ab"),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_unknown_bad_confidence(ctx):
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(confidence="1.5"),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_unknown_bad_client_id(ctx):
    fields = ctx.report_fields()
    fields["client_id"] = "bbt id dengan spasi!"
    resp = http("POST", ctx.api("reports/unknown-images/"), fields=fields, files=image_file())
    return expect_status(resp, 400)


def c_unknown_legacy(ctx):
    fields = ctx.report_fields(confidence="0.30")
    for key in ("reporter_name", "reporter_email", "reporter_phone"):
        fields.pop(key)
    resp = http("POST", ctx.api("unknown-images/"), fields=fields, files=image_file())
    return expect_status(resp, 201)


def c_unknown_too_large(ctx):
    big = png_bytes(1450, 1450)
    if len(big) <= 5 * 1024 * 1024:
        big = big + b"\x00" * (5 * 1024 * 1024 + 1024 - len(big))
    resp = http(
        "POST",
        ctx.api("reports/unknown-images/"),
        fields=ctx.report_fields(),
        files=image_file("besar.png", big),
        timeout=180,
    )
    return expect_status(resp, 413)


def _finding_key(ctx):
    if ctx.lookup_species and ctx.lookup_species.get("ai_key") is not None:
        return str(ctx.lookup_species["ai_key"])
    return "10"


def _observation_count(ctx, species_id):
    resp = http("GET", ctx.api(f"map/observations/?species={species_id}"))
    data = resp.json() or {}
    return data.get("count") if resp.status == 200 else None  # noqa: PLR2004


def c_finding_ok(ctx):
    species_id = (ctx.lookup_species or {}).get("id")
    before = _observation_count(ctx, species_id) if species_id else None
    resp = http(
        "POST",
        ctx.api("reports/findings/"),
        fields=ctx.report_fields(
            ai_key=_finding_key(ctx), confidence="0.995", latitude=LAT, longitude=LNG
        ),
        files=image_file(),
    )
    status, actual = expect_status(
        resp,
        201,
        check=lambda r: None
        if (r.json() or {}).get("location_review_status") == "PENDING_BOUNDARY_VALIDATION"
        else "status lokasi bukan PENDING_BOUNDARY_VALIDATION",
    )
    if status == PASS and species_id:
        after = _observation_count(ctx, species_id)
        if before is not None and after != before:
            return FAIL, f"{actual} Titik peta berubah {before} → {after} sebelum ditinjau."
        actual += f" Titik peta spesies tetap {after} (belum tampil sebelum disahkan)."
    return status, actual


def c_finding_no_coord(ctx):
    resp = http(
        "POST",
        ctx.api("reports/findings/"),
        fields=ctx.report_fields(ai_key=_finding_key(ctx), confidence="0.995"),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_finding_no_key(ctx):
    resp = http(
        "POST",
        ctx.api("reports/findings/"),
        fields=ctx.report_fields(latitude=LAT, longitude=LNG),
        files=image_file(),
    )
    return expect_status(resp, 400)


def c_finding_conflict(ctx):
    if ctx.unknown_client_id is None:
        return SKIP, "Tidak ada client_id laporan tidak dikenali dari skenario sebelumnya."
    fields = ctx.report_fields(ai_key=_finding_key(ctx), latitude=LAT, longitude=LNG)
    fields["client_id"] = ctx.unknown_client_id
    resp = http("POST", ctx.api("reports/findings/"), fields=fields, files=image_file())
    return expect_status(resp, 409)


def c_sighting_native(ctx):
    if ctx.native_species is None:
        return SKIP, "Tidak ada spesies non-endemik di katalog server."
    resp = http(
        "POST",
        ctx.api("reports/sightings/"),
        fields=ctx.report_fields(
            scientific_name=ctx.native_species["scientific_name"],
            confidence="0.93",
            allow_training="true",
            latitude=LAT,
            longitude=LNG,
        ),
        files=image_file(),
    )
    return expect_status(
        resp,
        201,
        check=lambda r: None
        if (r.json() or {}).get("review_status") == "NEEDS_REVIEW"
        else "laporan tidak masuk antrean tinjauan",
    )


def c_sighting_endemic(ctx):
    if ctx.endemic_species is None:
        return SKIP, "Tidak ada spesies endemik di katalog server."
    resp = http(
        "POST",
        ctx.api("reports/sightings/"),
        fields=ctx.report_fields(scientific_name=ctx.endemic_species["scientific_name"]),
        files=image_file(),
    )
    return expect_status(resp, 409)


def c_sighting_unknown_species(ctx):
    resp = http(
        "POST",
        ctx.api("reports/sightings/"),
        fields=ctx.report_fields(scientific_name="Spesies tidakada blackbox"),
        files=image_file(),
    )
    return expect_status(resp, 404)


def c_catalog_page(ctx):
    return expect_status(http("GET", ctx.url("/repository/?kingdom=2")), 200)


def c_species_page(ctx):
    if not ctx.species:
        return SKIP, "Daftar spesies kosong."
    return expect_status(http("GET", ctx.url(f"/repository/{ctx.species[0]['id']}/")), 200)


def c_map_page(ctx):
    return expect_status(http("GET", ctx.url("/gis/map/species/")), 200)


def c_map_species(ctx):
    return expect_status(http("GET", ctx.api("map/species/")), 200)


def c_kr_login(ctx):
    resp = http("GET", ctx.url("/kebun-raya/login/"))
    return expect_status(
        resp, 200, check=lambda r: None if "Kebun Raya" in r.text else "judul panel tidak ditemukan"
    )


def c_kr_guard(ctx):
    resp = http("GET", ctx.url("/kebun-raya/"), follow=False)
    return expect_status(
        resp,
        302,
        check=lambda r: None
        if "/kebun-raya/login/" in r.headers.get("Location", "")
        else "tidak diarahkan ke halaman login panel",
    )


CASES = [
    Case("API-01", "UC-06", "Mengambil daftar spesies Plantae", "GET /api/v1/species/?kingdom=Plantae",
         "HTTP 200 dan daftar spesies tidak kosong", c_species_list),
    Case("API-02", "UC-01", "Mencari metadata spesies dengan nomor kelas model", "GET species/lookup/?ai_key=0..74",
         "Minimal satu ai_key dikenali (HTTP 200)", c_lookup_ai_key),
    Case("API-03", "UC-05", "Mencari spesies dengan nama ilmiah", "GET species/lookup/?scientific_name=<nama>",
         "HTTP 200 berisi nama, status endemik, dan status verifikasi", c_lookup_name),
    Case("API-04", "UC-01 A6", "ai_key bukan angka", "ai_key=abc",
         "Ditolak, HTTP 400", c_lookup_bad_key),
    Case("API-05", "UC-01 A6", "ai_key tidak terdaftar", "ai_key=99999",
         "Tidak ditemukan, HTTP 404", c_lookup_missing),
    Case("API-06", "UC-01 A6", "Pencarian tanpa parameter", "tanpa ai_key dan nama",
         "Ditolak, HTTP 400", c_lookup_empty),
    Case("API-07", "UC-03", "Mengirim citra tidak dikenali (lengkap)", "PNG, ai_key=15, koordinat, data pelapor",
         "HTTP 201, jenis UNKNOWN_IMAGE, status NEEDS_REVIEW", c_unknown_ok, True),
    Case("API-08", "UC-03 A3", "Mengirim ulang laporan yang sama (retry antrean)", "client_id sama",
         "HTTP 200, duplicate=true, tidak tersimpan dua kali", c_unknown_retry, True),
    Case("API-09", "UC-03", "Mengirim laporan tanpa citra", "tanpa field image",
         "Ditolak, HTTP 400", c_unknown_no_image, True),
    Case("API-10", "UC-03", "Mengirim berkas bukan gambar", "catatan.txt",
         "Ditolak, HTTP 400", c_unknown_bad_format, True),
    Case("API-11", "UC-03", "Koordinat tidak berpasangan", "hanya latitude",
         "Ditolak, HTTP 400", c_unknown_half_coord, True),
    Case("API-12", "UC-03", "Email pelapor tidak valid", "reporter_email=bukan-email",
         "Ditolak, HTTP 400", c_unknown_bad_email, True),
    Case("API-13", "UC-03", "Nomor telepon tidak valid", "reporter_phone=12ab",
         "Ditolak, HTTP 400", c_unknown_bad_phone, True),
    Case("API-14", "UC-03", "Nilai keyakinan di luar 0-1", "confidence=1.5",
         "Ditolak, HTTP 400", c_unknown_bad_confidence, True),
    Case("API-15", "UC-03", "ID laporan memakai karakter terlarang", "client_id berisi spasi",
         "Ditolak, HTTP 400", c_unknown_bad_client_id, True),
    Case("API-16", "UC-03", "Endpoint lama untuk aplikasi versi lama", "POST /api/v1/unknown-images/",
         "HTTP 201", c_unknown_legacy, True),
    Case("API-17", "UC-04", "Mengirim temuan endemik dengan koordinat", "ai_key spesies, koordinat Balikpapan",
         "HTTP 201, lokasi berstatus menunggu, titik belum tampil di peta", c_finding_ok, True),
    Case("API-18", "UC-04 A2", "Temuan endemik tanpa koordinat", "tanpa latitude/longitude",
         "Ditolak, HTTP 400", c_finding_no_coord, True),
    Case("API-19", "UC-04", "Temuan endemik tanpa nomor kelas", "tanpa ai_key",
         "Ditolak, HTTP 400", c_finding_no_key, True),
    Case("API-20", "UC-04", "ID laporan sudah dipakai jenis lain", "client_id dari API-07",
         "Ditolak, HTTP 409", c_finding_conflict, True),
    Case("API-21", "UC-04 A1", "Mengirim foto flora non-endemik (flora generik)", "scientific_name spesies non-endemik",
         "HTTP 201 dan masuk antrean tinjauan", c_sighting_native, True),
    Case("API-22", "UC-04 A1", "Spesies endemik dikirim sebagai flora generik", "scientific_name spesies endemik",
         "Ditolak, HTTP 409 (harus lewat temuan endemik)", c_sighting_endemic, True),
    Case("API-23", "UC-04 A1", "Flora generik dengan spesies tak terdaftar", "nama spesies fiktif",
         "Tidak ditemukan, HTTP 404", c_sighting_unknown_species, True),
    Case("API-24", "UC-06", "Membuka halaman katalog untuk WebView", "GET /repository/?kingdom=2",
         "HTTP 200", c_catalog_page),
    Case("API-25", "UC-05", "Membuka halaman detail spesies", "GET /repository/<id>/",
         "HTTP 200", c_species_page),
    Case("API-26", "UC-07", "Membuka halaman peta sebaran untuk WebView", "GET /gis/map/species/",
         "HTTP 200", c_map_page),
    Case("API-27", "UC-07", "Mengambil daftar spesies peta", "GET /api/v1/map/species/",
         "HTTP 200", c_map_species),
    Case("API-28", "Panel KR", "Membuka halaman login panel Kebun Raya", "GET /kebun-raya/login/",
         "HTTP 200, halaman Panel Kebun Raya", c_kr_login),
    Case("API-29", "Panel KR", "Membuka panel tanpa login", "GET /kebun-raya/",
         "Diarahkan ke /kebun-raya/login/ (HTTP 302)", c_kr_guard),
]

LARGE_CASE = Case(
    "API-30", "UC-03", "Citra lebih dari 5 MB", "PNG ±5 MB",
    "Ditolak, HTTP 413", c_unknown_too_large, True,
)


# ----------------------------------------------------------------------
# Keluaran
# ----------------------------------------------------------------------
def write_reports(rows, out_dir: Path, meta: dict) -> tuple[Path, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = meta["stamp"]
    md_path = out_dir / f"blackbox_api_{stamp}.md"
    csv_path = out_dir / f"blackbox_api_{stamp}.csv"
    header = ["Kode", "Use case", "Skenario", "Data uji", "Hasil yang diharapkan", "Hasil pengujian", "Status"]

    with csv_path.open("w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.writer(handle)
        writer.writerow(header)
        writer.writerows(rows)

    def cell(text):
        return str(text).replace("|", "\\|").replace("\n", " ")

    counts = {s: sum(1 for r in rows if r[-1] == s) for s in (PASS, FAIL, SKIP)}
    lines = [
        "# Hasil Pengujian Blackbox REST API",
        "",
        f"- Server: `{meta['base']}`",
        f"- Waktu: {meta['started']} (durasi {meta['duration']:.1f} detik)",
        f"- ID run (awalan client_id): `bbt-{meta['run_id']}`",
        f"- Ringkasan: {counts[PASS]} berhasil, {counts[FAIL]} gagal, {counts[SKIP]} dilewati",
        "",
        "| " + " | ".join(header) + " |",
        "|" + "---|" * len(header),
    ]
    lines += ["| " + " | ".join(cell(c) for c in row) + " |" for row in rows]
    lines += [
        "",
        "Laporan uji dihapus di server dengan `python manage.py hapus_laporan_uji --apply`.",
        "",
    ]
    md_path.write_text("\n".join(lines), encoding="utf-8")
    return md_path, csv_path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--base-url", default=os.environ.get("BIO_SERVER_BASE_URL", "https://kalimantanbio.com"),
                        help="Alamat server tanpa garis miring di akhir (default: https://kalimantanbio.com).")
    parser.add_argument("--out-dir", default="blackbox_results", help="Folder hasil (default: blackbox_results).")
    parser.add_argument("--read-only", action="store_true", help="Lewati skenario yang membuat laporan baru.")
    parser.add_argument("--include-large", action="store_true", help="Ikut uji unggahan >5 MB (lambat).")
    args = parser.parse_args()

    base = args.base_url.rstrip("/")
    run_id = datetime.now().strftime("%Y%m%d%H%M%S")
    ctx = Ctx(base=base, run_id=run_id)
    started = time.time()
    print(f"Server : {base}\nRun ID : bbt-{run_id}\n")

    try:
        discover(ctx)
    except urllib.error.URLError as error:
        print(f"Server tidak dapat dihubungi: {error}")
        return 2

    cases = CASES + ([LARGE_CASE] if args.include_large else [])
    rows = []
    for case in cases:
        if case.writes and args.read_only:
            status, actual = SKIP, "Dilewati karena --read-only."
        else:
            try:
                status, actual = case.run(ctx)
            except Exception as error:  # noqa: BLE001
                status, actual = FAIL, f"Galat saat pengujian: {error}"
        rows.append([case.code, case.use_case, case.scenario, case.test_data, case.expected, actual, status])
        mark = {PASS: "OK  ", FAIL: "GAGAL", SKIP: "LEWAT"}[status]
        print(f"[{mark}] {case.code} {case.use_case:<9} {case.scenario}")
        if status != PASS:
            print(f"         → {actual}")
        time.sleep(0.2)  # ramah terhadap pembatas laju server

    meta = {
        "base": base,
        "run_id": run_id,
        "stamp": run_id,
        "started": datetime.fromtimestamp(started).strftime("%d/%m/%Y %H:%M:%S"),
        "duration": time.time() - started,
    }
    md_path, csv_path = write_reports(rows, Path(args.out_dir), meta)
    failed = sum(1 for r in rows if r[-1] == FAIL)
    print(f"\nHasil  : {md_path}\n         {csv_path}")
    print(f"Ringkas: {len(rows) - failed} dari {len(rows)} skenario tidak gagal.")
    if ctx.counter:
        print("\nBersihkan laporan uji di server:\n  python manage.py hapus_laporan_uji --apply")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
