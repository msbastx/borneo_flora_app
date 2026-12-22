# Uji REST API dengan Postman (server produksi)

Isi folder:

- `KalimantanBio_API.postman_collection.json` berisi 31 request (API-01 sampai API-30 dan TS-02), dikelompokkan per use case. Alamat server sudah tersimpan di koleksi sebagai `base_url = https://kalimantanbio.com`.
- `KalimantanBio_Produksi.postman_environment.json` berisi alamat yang sama. Boleh dipakai atau tidak.
- `berkas_uji/` berisi gambar kecil, berkas teks, dan gambar lebih dari 5 MB untuk request form-data.

## Cara memakai

1. Buka Postman, pilih Import, lalu seret berkas JSON.
2. Request form-data menunjuk ke `F:/Repo/borneo_flora_app/postman/berkas_uji/`. Jika repo dipindah, pilih ulang berkasnya di tab Body.
3. Klik kanan koleksi, pilih Run collection. Centang folder 1 sampai 7, lalu Run.
4. Folder 8 dijalankan terpisah dengan 305 iterasi dan delay 0 ms untuk melihat respons 429. Selama sekitar satu menit setelahnya, alamat IP yang sama ikut ditolak server, termasuk aplikasi di HP pada jaringan yang sama.

## Variabel koleksi

| Variabel | Bawaan | Kegunaan |
|---|---|---|
| `ai_key` | 33 (Eusideroxylon zwageri) | API-02, ganti 0 sampai 74 untuk mencoba kelas lain |
| `endemic_ai_key` | 29 (Durio dulcis) | Folder temuan endemik |
| `native_name` | Eusideroxylon zwageri Teijsm. & Binn | API-21 |
| `endemic_name` | Durio dulcis Bombacaceae | API-22 |

`client_id` dibuat otomatis dengan awalan `bbt-`, dan nama pelapor `[BBT] Postman Demo`.

## Setelah uji

Satu kali menjalankan folder 1 sampai 7 membuat 4 laporan baru di produksi, yaitu dari API-07, API-16, API-17, dan API-21. Request lain ditolak server atau ditandai duplikat, jadi tidak menyimpan data. Cari laporan dengan pelapor `[BBT] Postman Demo` atau `client_id` berawalan `bbt-` di dashboard admin, lalu hapus.
