#!/usr/bin/env python3
"""Rekap hasil pengujian blackbox untuk laporan skripsi.

Menggabungkan hasil tes REST API (`blackbox_api_*.csv`) dan tes aplikasi
(`blackbox_app_*.csv`) di folder `blackbox_results/` menjadi:

- `rekap_blackbox_<waktu>.html`  halaman rekap. Buka di browser, tekan tombol
  "Salin tabel" lalu tempel ke Word. Bisa juga dicetak ke PDF.
- `rekap_blackbox_<waktu>.csv`   rekap per use case untuk Excel.
- `rekap_blackbox_<waktu>.md`    rekap dalam Markdown.

Hanya memakai pustaka standar Python 3.9+.

    python tool/blackbox_rekap.py                     # pakai hasil terbaru
    python tool/blackbox_rekap.py --api a.csv --app b.csv
    python tool/blackbox_rekap.py --kesimpulan sesuai  # "Sesuai/Tidak sesuai"
"""

from __future__ import annotations

import argparse
import csv
import html
import re
import sys
import webbrowser
from collections import OrderedDict
from datetime import datetime
from pathlib import Path

USE_CASES = OrderedDict(
    [
        ("UC-01", "Melakukan identifikasi flora"),
        ("UC-02", "Melihat panduan pengambilan citra"),
        ("UC-03", "Mengirim citra flora tidak dikenali"),
        ("UC-04", "Mengirim temuan spesies flora endemik"),
        ("UC-05", "Melihat detail spesies"),
        ("UC-06", "Menelusuri katalog spesies"),
        ("UC-07", "Melihat peta sebaran spesies"),
        ("UC-08", "Melihat riwayat identifikasi"),
        ("Profil", "Mengisi profil pelapor"),
        ("Panel KR", "Mengakses panel Kebun Raya"),
    ]
)

PASS, FAIL, SKIP = "Berhasil", "Gagal", "Dilewati"
WORDS = {
    "valid": {PASS: "Valid", FAIL: "Tidak valid", SKIP: "Dilewati"},
    "sesuai": {PASS: "Sesuai", FAIL: "Tidak sesuai", SKIP: "Dilewati"},
}


def latest(folder: Path, prefix: str) -> Path | None:
    files = sorted(folder.glob(f"{prefix}_*.csv"))
    return files[-1] if files else None


def read_rows(path: Path | None, suite: str) -> list[dict]:
    if path is None or not path.exists():
        return []
    with path.open(encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        rows = []
        for raw in reader:
            row = {k.strip().lstrip("\ufeff"): clean(v) for k, v in raw.items()}
            row["Rangkaian"] = suite
            row["UC"] = base_use_case(row.get("Use case", ""))
            rows.append(row)
        return rows


def clean(value) -> str:
    """Teks sel untuk laporan: tanpa titik koma, sesuai aturan penulisan skripsi."""
    text = (value or "").strip()
    return re.sub(r"\s*;\s*", ", ", text)


def base_use_case(value: str) -> str:
    match = re.match(r"(UC-\d\d)", value)
    if match:
        return match.group(1)
    return value.strip() or "Lainnya"


def counts(rows: list[dict]) -> dict:
    result = {PASS: 0, FAIL: 0, SKIP: 0}
    for row in rows:
        result[row.get("Status", SKIP)] = result.get(row.get("Status", SKIP), 0) + 1
    result["total"] = len(rows)
    tested = result[PASS] + result[FAIL]
    result["rate"] = (result[PASS] / tested * 100) if tested else 0.0
    return result


def verdict(c: dict, words: dict) -> str:
    if c[FAIL]:
        return words[FAIL]
    if c[PASS]:
        return words[PASS]
    return words[SKIP]


def percent(value: float) -> str:
    return f"{value:.1f}%".replace(".", ",")


# ----------------------------------------------------------------------
# HTML
# ----------------------------------------------------------------------
CSS = """
:root { --ink:#1f2937; --muted:#6b7280; --line:#d1d5db; --bg:#f9fafb; --card:#ffffff;
        --ok:#15803d; --bad:#b91c1c; --skip:#92400e; --accent:#166534; }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--ink);
       font: 15px/1.55 "Segoe UI", system-ui, -apple-system, sans-serif; }
main { max-width: 1100px; margin: 0 auto; padding: 32px 16px 64px; }
h1 { font-size: 26px; margin: 0 0 4px; }
h2 { font-size: 19px; margin: 40px 0 12px; }
.meta { color: var(--muted); margin: 0 0 24px; }
.cards { display:grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap:12px; }
.card { background:var(--card); border:1px solid var(--line); border-radius:10px; padding:14px 16px; }
.card b { display:block; font-size:28px; }
.card span { color: var(--muted); font-size: 13px; }
.ok { color: var(--ok); } .bad { color: var(--bad); } .skip { color: var(--skip); }
.block { background:var(--card); border:1px solid var(--line); border-radius:10px;
         padding:16px; margin-bottom:20px; overflow-x:auto; }
.block-head { display:flex; justify-content:space-between; align-items:center; gap:12px;
              flex-wrap: wrap; margin-bottom:8px; }
.caption { font-weight:600; }
button { border:1px solid var(--accent); background:#fff; color:var(--accent); border-radius:6px;
         padding:6px 12px; font: inherit; font-size: 13px; cursor:pointer; }
button:hover { background: #f0fdf4; }
table { border-collapse: collapse; width:100%; font-family: "Times New Roman", serif; font-size: 12pt; }
th, td { border:1px solid #000; padding:4px 6px; vertical-align: top; text-align:left; }
th { background:#e5e7eb; text-align:center; }
td.num { text-align:center; white-space: nowrap; }
.bar { display:flex; height:12px; border-radius:6px; overflow:hidden; background:#e5e7eb; min-width:120px; }
.bar i { display:block; height:100%; }
.legend { color: var(--muted); font-size: 13px; }
@media print {
  body { background:#fff; } button, .noprint { display:none; }
  .block, .card { border:none; padding:0; } h2 { break-after: avoid; } table { break-inside: auto; }
}
"""

SCRIPT = """
async function copyTable(id, button) {
  const table = document.getElementById(id);
  const htmlText = table.outerHTML;
  const plain = [...table.rows].map(r => [...r.cells].map(c => c.innerText).join('\\t')).join('\\n');
  try {
    await navigator.clipboard.write([new ClipboardItem({
      'text/html': new Blob([htmlText], {type: 'text/html'}),
      'text/plain': new Blob([plain], {type: 'text/plain'})
    })]);
  } catch (e) {
    const range = document.createRange(); range.selectNode(table);
    const sel = window.getSelection(); sel.removeAllRanges(); sel.addRange(range);
    document.execCommand('copy'); sel.removeAllRanges();
  }
  const old = button.textContent; button.textContent = 'Tersalin';
  setTimeout(() => button.textContent = old, 1500);
}
"""


def esc(value) -> str:
    return html.escape(str(value))


def table_block(table_id: str, caption: str, header: list[str], rows: list[list[str]],
                num_cols: set[int] = frozenset()) -> str:
    head = "".join(f"<th>{esc(h)}</th>" for h in header)
    body = []
    for row in rows:
        cells = []
        for i, value in enumerate(row):
            cls = ' class="num"' if i in num_cols else ""
            cells.append(f"<td{cls}>{esc(value)}</td>")
        body.append("<tr>" + "".join(cells) + "</tr>")
    return (
        f'<div class="block"><div class="block-head"><span class="caption">{esc(caption)}</span>'
        f'<button onclick="copyTable(\'{table_id}\', this)">Salin tabel</button></div>'
        f'<table id="{table_id}"><thead><tr>{head}</tr></thead><tbody>{"".join(body)}</tbody></table></div>'
    )


def bar(c: dict) -> str:
    total = c["total"] or 1
    parts = [(c[PASS], "#16a34a"), (c[FAIL], "#dc2626"), (c[SKIP], "#d97706")]
    segs = "".join(
        f'<i style="width:{n / total * 100:.2f}%;background:{color}"></i>' for n, color in parts if n
    )
    return f'<div class="bar" title="{c[PASS]} berhasil, {c[FAIL]} gagal, {c[SKIP]} dilewati">{segs}</div>'


def build_html(rows, suites, words, meta, table_start) -> str:
    overall = counts(rows)
    out = [
        "<!doctype html><html lang='id'><head><meta charset='utf-8'>",
        "<meta name='viewport' content='width=device-width, initial-scale=1'>",
        f"<title>Rekap Pengujian Blackbox</title><style>{CSS}</style></head><body><main>",
        "<h1>Rekapitulasi Pengujian Blackbox</h1>",
        f"<p class='meta'>Aplikasi KalimantanBio Mobile dan REST API Biodiversitas Borneo · dibuat {esc(meta['created'])}"
        f"<br>Sumber: {esc(', '.join(meta['sources']) or '-')}</p>",
        "<div class='cards'>",
        f"<div class='card'><b>{overall['total']}</b><span>Skenario diuji</span></div>",
        f"<div class='card'><b class='ok'>{overall[PASS]}</b><span>{words[PASS]}</span></div>",
        f"<div class='card'><b class='bad'>{overall[FAIL]}</b><span>{words[FAIL]}</span></div>",
        f"<div class='card'><b class='skip'>{overall[SKIP]}</b><span>Dilewati</span></div>",
        f"<div class='card'><b>{percent(overall['rate'])}</b><span>Tingkat keberhasilan*</span></div>",
        "</div>",
        "<p class='legend'>* Tingkat keberhasilan = skenario berhasil dibagi skenario yang dijalankan "
        "(tanpa yang dilewati).</p>",
    ]

    n = table_start
    # Rekap per rangkaian
    suite_rows = []
    for suite in suites:
        c = counts([r for r in rows if r["Rangkaian"] == suite])
        if c["total"]:
            suite_rows.append([suite, c["total"], c[PASS], c[FAIL], c[SKIP], percent(c["rate"])])
    suite_rows.append(["Total", overall["total"], overall[PASS], overall[FAIL], overall[SKIP],
                       percent(overall["rate"])])
    out.append("<h2>Rekap per rangkaian pengujian</h2>")
    out.append(table_block("t-suite", f"Tabel {n}. Rekapitulasi hasil pengujian blackbox",
                           ["Rangkaian", "Jumlah skenario", words[PASS], words[FAIL], "Dilewati",
                            "Tingkat keberhasilan"], suite_rows, {1, 2, 3, 4, 5}))
    n += 1

    # Rekap per use case
    uc_rows, chart = [], []
    keys = list(USE_CASES) + sorted({r["UC"] for r in rows} - set(USE_CASES))
    for key in keys:
        group = [r for r in rows if r["UC"] == key]
        if not group:
            continue
        c = counts(group)
        uc_rows.append([key, USE_CASES.get(key, key), c["total"], c[PASS], c[FAIL], c[SKIP],
                        verdict(c, words)])
        chart.append(f"<tr><td>{esc(key)}</td><td>{bar(c)}</td>"
                     f"<td class='num'>{c[PASS]}/{c['total']}</td></tr>")
    out.append("<h2>Rekap per use case</h2>")
    out.append(table_block("t-uc", f"Tabel {n}. Rekapitulasi pengujian blackbox per use case",
                           ["Kode", "Use case", "Jumlah skenario", words[PASS], words[FAIL],
                            "Dilewati", "Kesimpulan"], uc_rows, {0, 2, 3, 4, 5, 6}))
    n += 1
    out.append("<div class='block noprint'><span class='caption'>Grafik hasil per use case</span>"
               "<p class='legend'>Hijau berhasil, merah gagal, oranye dilewati.</p>"
               "<table style='font-family:inherit;font-size:14px'><tbody>"
               + "".join(chart) + "</tbody></table></div>")

    # Detail per use case
    out.append("<h2>Detail skenario per use case</h2>")
    for key in keys:
        group = [r for r in rows if r["UC"] == key]
        if not group:
            continue
        detail = [
            [i, r.get("Kode", ""), r.get("Skenario", ""), r.get("Data uji", ""),
             r.get("Hasil yang diharapkan", ""), r.get("Hasil pengujian", ""),
             words.get(r.get("Status", ""), r.get("Status", ""))]
            for i, r in enumerate(group, 1)
        ]
        title = f"Tabel {n}. Pengujian blackbox {key} {USE_CASES.get(key, '')}".strip()
        out.append(table_block(f"t-{re.sub(r'[^a-z0-9]', '', key.lower())}", title,
                               ["No", "Kode", "Skenario pengujian", "Data uji",
                                "Hasil yang diharapkan", "Hasil pengujian", "Kesimpulan"],
                               detail, {0, 1, 6}))
        n += 1

    failures = [r for r in rows if r.get("Status") == FAIL]
    if failures:
        out.append("<h2>Skenario yang gagal</h2><div class='block'><ul>")
        out += [f"<li><b>{esc(r.get('Kode'))}</b> {esc(r.get('Skenario'))}: "
                f"{esc(r.get('Hasil pengujian'))}</li>" for r in failures]
        out.append("</ul></div>")

    out.append(f"<script>{SCRIPT}</script></main></body></html>")
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--folder", default="blackbox_results", help="Folder hasil tes (default: blackbox_results).")
    parser.add_argument("--api", help="CSV hasil tes API. Default: blackbox_api_*.csv terbaru.")
    parser.add_argument("--app", help="CSV hasil tes aplikasi. Default: blackbox_app_*.csv terbaru.")
    parser.add_argument("--kesimpulan", choices=sorted(WORDS), default="valid",
                        help="Istilah kesimpulan: valid (Valid/Tidak valid) atau sesuai (Sesuai/Tidak sesuai).")
    parser.add_argument("--nomor-tabel", type=int, default=1, help="Nomor tabel pertama (default: 1).")
    parser.add_argument("--tanpa-buka", action="store_true", help="Jangan membuka browser setelah selesai.")
    args = parser.parse_args()

    folder = Path(args.folder)
    api_path = Path(args.api) if args.api else latest(folder, "blackbox_api")
    app_path = Path(args.app) if args.app else latest(folder, "blackbox_app")
    rows = read_rows(app_path, "Aplikasi mobile") + read_rows(api_path, "REST API")
    rows.sort(key=lambda r: r.get("Kode", ""))
    if not rows:
        print(f"Tidak ada hasil tes di {folder}/. Jalankan tool/blackbox_api.py atau flutter drive dulu.")
        return 1

    words = WORDS[args.kesimpulan]
    stamp = datetime.now().strftime("%Y%m%d%H%M%S")
    meta = {
        "created": datetime.now().strftime("%d/%m/%Y %H:%M"),
        "sources": [p.name for p in (app_path, api_path) if p and p.exists()],
    }
    folder.mkdir(parents=True, exist_ok=True)
    html_path = folder / f"rekap_blackbox_{stamp}.html"
    html_path.write_text(
        build_html(rows, ["Aplikasi mobile", "REST API"], words, meta, args.nomor_tabel),
        encoding="utf-8",
    )

    # CSV dan Markdown rekap per use case
    csv_path = folder / f"rekap_blackbox_{stamp}.csv"
    md_lines = ["# Rekap Pengujian Blackbox", "",
                "| Kode | Use case | Jumlah | " + words[PASS] + " | " + words[FAIL] + " | Dilewati | Kesimpulan |",
                "|---|---|---|---|---|---|---|"]
    with csv_path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["Kode", "Use case", "Jumlah skenario", words[PASS], words[FAIL], "Dilewati", "Kesimpulan"])
        for key in list(USE_CASES) + sorted({r["UC"] for r in rows} - set(USE_CASES)):
            group = [r for r in rows if r["UC"] == key]
            if not group:
                continue
            c = counts(group)
            line = [key, USE_CASES.get(key, key), c["total"], c[PASS], c[FAIL], c[SKIP], verdict(c, words)]
            writer.writerow(line)
            md_lines.append("| " + " | ".join(str(v) for v in line) + " |")
    total = counts(rows)
    md_lines += ["", f"Total {total['total']} skenario: {total[PASS]} {words[PASS].lower()}, "
                     f"{total[FAIL]} {words[FAIL].lower()}, {total[SKIP]} dilewati. "
                     f"Tingkat keberhasilan {percent(total['rate'])}.", ""]
    md_path = folder / f"rekap_blackbox_{stamp}.md"
    md_path.write_text("\n".join(md_lines), encoding="utf-8")

    print(f"Rekap  : {html_path}\n         {csv_path}\n         {md_path}")
    print(f"Ringkas: {total['total']} skenario, {total[PASS]} berhasil, {total[FAIL]} gagal, "
          f"{total[SKIP]} dilewati ({percent(total['rate'])}).")
    if not args.tanpa_buka:
        webbrowser.open(html_path.resolve().as_uri())
    return 0


if __name__ == "__main__":
    sys.exit(main())
