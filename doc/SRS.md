# Software Requirements Specification (SRS)
## Real-World IPv4 Addressing & IEEE 802.1Q VLAN Mod untuk *Tower Networking Inc.*

| Atribut | Detail |
| :--- | :--- |
| **Nama Proyek** | TNI Real-World Networking Mod (IPv4 CIDR/Subnetting & VLAN 802.1Q) |
| **Rilis Mod** | v1.1.0 — Static routing multi-hop dan DHCPv4 |
| **Versi Dokumen** | 1.0 |
| **Acuan Dokumen** | `PRD_TNI_CIDR_VLAN_Mod.md` (Versi 2.0 — Vendor-Neutral) |
| **Target Engine** | Godot Engine (*Godot Mod Loader* — GDScript) |
| **Status** | Final Draft — Siap untuk Penyusunan TDD dan Master Prompt |

---

## 1. Pendahuluan

### 1.1 Tujuan Dokumen
Dokumen *Software Requirements Specification* (SRS) ini menjabarkan spesifikasi perangkat lunak secara rinci, terukur, dan bebas ambiguitas untuk pengembangan mod jaringan dunia nyata pada game *Tower Networking Inc.* Dokumen ini menjadi kontrak teknis bagi *AI Coding Agent* (Antigravity/Codex) dan pengembang agar seluruh logika protokol jaringan (IPv4 CIDR, Subnetting, IEEE 802.1Q VLAN, dan Inter-VLAN Routing) berjalan akurat di dalam *engine* game.

### 1.2 Ruang Lingkup Perangkat Lunak
Mod ini berfungsi sebagai lapisan ekstensi perangkat lunak (*mod layer*) yang menyuntikkan logika protokol Layer 2 dan Layer 3 standar industri ke dalam simulasi jaringan *Tower Networking Inc.* Sistem mencakup:
* Kalkulasi pengalamatan IPv4 berbasis operasi *bitwise* 32-bit.
* Pemrosesan perintah konfigurasi dan diagnostik melalui terminal `netsh` bawaan game.
* Simulasi *tagging/untagging* dan isolasi *broadcast domain* IEEE 802.1Q pada perangkat Switch.
* Simulasi sub-interface virtual dan *Inter-VLAN Routing* pada perangkat Router.
* Persistensi konfigurasi ke dalam sistem *Save/Load* game.

### 1.3 Definisi dan Akronim
* **CIDR (*Classless Inter-Domain Routing*):** Notasi pengalamatan IP yang menggunakan panjang *prefix* (misal `/n` dengan $0 \le n \le 32$).
* **IEEE 802.1Q:** Standar protokol untuk menyisipkan informasi *VLAN Tag* (12-bit VLAN ID, rentang $1$ hingga $4094$) ke dalam *frame* Ethernet.
* **Access Port:** Port Switch yang terikat pada satu VLAN ID tertentu; menerima *untagged frame* dari Host dan meneruskannya ke dalam Switch dengan tag VLAN tersebut, serta melepas tag saat keluar menuju Host.
* **Trunk Port:** Port Switch yang mampu membawa *frame* bertag 802.1Q dari banyak VLAN secara bersamaan menuju Switch lain atau Router.
* **Sub-Interface:** Antarmuka logis/virtual pada Router yang menumpang pada satu antarmuka fisik (*parent interface*) dan diikat pada satu VLAN ID tertentu (pola *Router-on-a-Stick*).
* **Bitwise Operations:** Operasi logika tingkat bit (`AND`, `OR`, `NOT`, *bit-shifting*) pada bilangan bulat 32-bit untuk kalkulasi jaringan.

---

## 2. Deskripsi Umum

### 2.1 Perspektif Produk
Mod ini bukan aplikasi mandiri, melainkan ekstensi yang dimuat melalui **Godot Mod Loader**. Mod akan melakukan *hooking* (mencegat dan memperluas metode) pada skrip pengelola perangkat jaringan, pemroses paket (*packet pipeline*), dan *command parser* terminal `netsh` milik *Tower Networking Inc.* tanpa mengubah berkas biner inti game.

### 2.2 Batasan Sistem (System Constraints)
1. **Bahasa & Runtime:** Wajib menggunakan GDScript yang kompatibel dengan versi Godot Engine milik *Tower Networking Inc.*
2. **Vendor-Neutral:** Tidak boleh ada nilai VLAN ID, nama VLAN, atau skema IP yang di-*hardcode*. Seluruh konfigurasi harus bersifat dinamis sesuai input pengguna di `netsh`.
3. **Isolasi Engine:** Mod tidak boleh merusak mekanik bawaan game untuk perangkat yang tidak menggunakan fitur VLAN.

### 2.3 Asumsi dan Dependensi
* Game *Tower Networking Inc.* menyediakan objek atau struktur data paket/frame yang dapat disisipi metadata tambahan (seperti `vlan_id`).
* Terminal `netsh` in-game memiliki mekanisme pendaftaran atau pencegatan perintah teks (*string command handler*).
* Perangkat di dalam game terklasifikasi secara jelas atau dapat dibedakan perannya antara End-Device (Host/PC), Layer 2 Device (Switch Manageable), dan Layer 3 Device (Router).

---

## 3. Kebutuhan Antarmuka Eksternal

### 3.1 Antarmuka Pengguna (CLI `netsh`)
* Seluruh interaksi konfigurasi dilakukan melalui antarmuka teks pada aplikasi terminal debugger (`netsh`) di dalam Mobile OS / perangkat in-game.
* Sistem harus menampilkan pesan konfirmasi saat perintah berhasil (misal: `OK: Interface updated`) dan pesan error yang deskriptif saat validasi gagal (misal: `ERR: Invalid subnet mask`).

### 3.2 Antarmuka Perangkat Lunak (Godot Mod Loader Hooks)
* **CLI Hook:** Mencegat *input string* pada `netsh` sebelum diproses oleh *parser* bawaan; jika perintah dikenali oleh mod, mod akan mengeksekusinya dan mengembalikan *output* ke terminal.
* **Packet Pipeline Hook:** Mencegat fungsi pengiriman (*egress*) dan penerimaan (*ingress*) paket pada setiap node perangkat jaringan untuk menerapkan aturan Layer 2 (VLAN) dan Layer 3 (Routing).
* **Save/Load Hook:** Mencegat proses serialisasi (*save*) dan deserialisasi (*load*) state perangkat agar konfigurasi IP CIDR, subnet mask, VLAN, dan sub-interface tersimpan secara permanen.

---

## 4. Spesifikasi Kebutuhan Fungsional

### 4.1 Modul Utilitas IPv4 & Kalkulasi Bitwise (`IPv4Utils`)
* **SRS-IP-01 (Konversi String ke 32-bit Integer):** Sistem wajib menyediakan fungsi konversi alamat IPv4 bertitik (`A.B.C.D`) menjadi bilangan bulat tak bertanda 32-bit:
  $$\text{IP}_{int} = (A \ll 24) \mid (B \ll 16) \mid (C \ll 8) \mid D$$
  dan fungsi kebalikannya dari 32-bit integer ke string bertitik.
* **SRS-IP-02 (Konversi CIDR ke Subnet Mask):** Sistem wajib mengonversi panjang prefix CIDR $n$ ($0 \le n \le 32$) menjadi 32-bit Subnet Mask:
  $$\text{Mask}_{int} = \begin{cases} 0 & \text{jika } n = 0 \\ (\text{0xFFFFFFFF} \ll (32 - n)) \ \& \ \text{0xFFFFFFFF} & \text{jika } 0 < n \le 32 \end{cases}$$
* **SRS-IP-03 (Konversi & Validasi Subnet Mask Desimal):** Sistem wajib menerima Subnet Mask dalam format desimal bertitik, mengonversinya ke 32-bit integer, dan memvalidasi bahwa bit `1` tersusun secara kontigu dari kiri ke kanan (tidak terputus oleh bit `0`). Jika valid, sistem dapat mengekstrak nilai prefix CIDR $n$ dari jumlah bit `1`.
* **SRS-IP-04 (Kalkulasi Network & Broadcast Address):** Untuk setiap pasangan $(\text{IP}_{int}, \text{Mask}_{int})$, sistem wajib menghitung:
  * $\text{Network}_{int} = \text{IP}_{int} \ \& \ \text{Mask}_{int}$
  * $\text{Broadcast}_{int} = \text{Network}_{int} \mid (\sim\text{Mask}_{int} \ \& \ \text{0xFFFFFFFF})$
* **SRS-IP-05 (Pengecekan Kesamaan Subnet):** Dua alamat IP ($\text{IP}_1$ dan $\text{IP}_2$) dinyatakan berada pada subnet yang sama jika dan hanya jika:
  $$(\text{IP}_1 \ \& \ \text{Mask}_{int}) == (\text{IP}_2 \ \& \ \text{Mask}_{int})$$

### 4.2 Modul Parser Terminal (`netsh`)
* **SRS-CLI-01 (Dual-Format IP Parsing):** Saat menerima perintah penetapan IP, *parser* wajib mendeteksi secara otomatis:
  * Jika argumen mengandung karakter `/` (garis miring), ekstrak bagian kiri sebagai IP dan bagian kanan sebagai CIDR prefix $n$.
  * Jika argumen tidak mengandung `/` dan terdapat argumen kedua, ekstrak argumen pertama sebagai IP dan argumen kedua sebagai Dotted-Decimal Subnet Mask.
* **SRS-CLI-02 (Validasi Host IP):** Sistem wajib menolak penetapan IP pada interface/host apabila (untuk prefix $n \le 30$):
  * $\text{IP}_{int} == \text{Network}_{int}$ (Network Address tidak valid untuk host).
  * $\text{IP}_{int} == \text{Broadcast}_{int}$ (Broadcast Address tidak valid untuk host).
* **SRS-CLI-03 (Validasi VLAN ID):** Sistem wajib menolak konfigurasi VLAN apabila $\text{VLAN\_ID} < 1$ atau $\text{VLAN\_ID} > 4094$ atau bukan bilangan bulat.
* **SRS-CLI-04 (Perintah Inspeksi):** Sistem wajib mendukung perintah pembacaan status aktif pada perangkat yang sedang diakses (`show interfaces`, `show vlan`, `show route`) untuk keperluan *debugging* oleh pemain.

### 4.3 Modul Layer 2 — Switch Manageable & VLAN 802.1Q
* **SRS-L2-01 (Database VLAN Dinamis):** Setiap perangkat Switch Manageable wajib menyimpan tabel VLAN lokal (`vlan_db`) yang secara *default* berisi VLAN `1` (Default VLAN). Pemain dapat menambah atau menghapus VLAN ID secara dinamis beserta label nama opsional.
* **SRS-L2-02 (Atribut Port Switch):** Setiap port fisik pada Switch wajib memiliki atribut konfigurasi:
  * `mode`: `"access"` (default) atau `"trunk"`.
  * `access_vlan`: integer VLAN ID (default `1`).
  * `allowed_vlans`: daftar integer VLAN ID yang diizinkan pada mode trunk, atau flag `"all"`.
  * `native_vlan`: integer VLAN ID untuk *untagged frame* pada mode trunk (default `1`).
* **SRS-L2-03 (Aturan Ingress Switch):**
  * Jika *frame* masuk melalui port `mode == "access"`, sistem menyisipkan metadata `vlan_id = port.access_vlan` ke dalam *frame*.
  * Jika *frame* masuk melalui port `mode == "trunk"`:
    * Jika *frame* memiliki tag `vlan_id`, verifikasi apakah `vlan_id` ada di dalam `port.allowed_vlans`. Jika tidak diizinkan, *drop* *frame*.
    * Jika *frame* tidak memiliki tag (*untagged*), tetapkan `vlan_id = port.native_vlan`.
* **SRS-L2-04 (Aturan Forwarding & Isolasi Broadcast Domain):**
  * Switch hanya boleh meneruskan *frame* (baik *unicast* maupun *broadcast*) ke port keluar (*egress port*) yang berbeda dari port masuk (*ingress port*), dengan syarat:
    * Jika port keluar adalah `mode == "access"`, maka `egress_port.access_vlan == frame.vlan_id`.
    * Jika port keluar adalah `mode == "trunk"`, maka `frame.vlan_id` termasuk dalam `egress_port.allowed_vlans`.
* **SRS-L2-05 (Aturan Egress Switch):**
  * Jika *frame* keluar melalui port `mode == "access"`, Switch wajib menghapus metadata `vlan_id` (*untagging*) sebelum dikirim ke perangkat tujuan.
  * Jika *frame* keluar melalui port `mode == "trunk"`, Switch wajib mempertahankan metadata `vlan_id` (*tagging*), kecuali jika `frame.vlan_id == egress_port.native_vlan`.

### 4.4 Modul Layer 3 — Router, Sub-Interface & Inter-VLAN Routing
* **SRS-L3-01 (Struktur Interface & Sub-Interface):** Setiap port fisik pada Router dapat beroperasi dalam dua pola:
  * **Routed Physical Port:** Memiliki konfigurasi IP/Mask langsung tanpa sub-interface VLAN.
  * **Parent Port dengan Sub-Interface:** Memiliki koleksi sub-interface virtual (misal `<parent_port>.<sub_id>`), di mana setiap sub-interface memiliki atribut `vlan_id` (enkapsulasi 802.1Q), `ip_int`, `mask_int`, dan `network_int`.
* **SRS-L3-02 (Keunikan VLAN per Parent Port):** Pada satu *parent interface* fisik yang sama, tidak boleh ada dua sub-interface yang menggunakan `vlan_id` yang sama.
* **SRS-L3-03 (Penerimaan Paket pada Router):**
  * Jika *frame* yang masuk ke port fisik Router memiliki tag `vlan_id`, Router wajib mencari sub-interface pada port tersebut yang memiliki `sub_if.vlan_id == frame.vlan_id`. Jika tidak ditemukan, *drop* paket.
  * Jika *frame* masuk tanpa tag (`untagged`), Router memprosesnya menggunakan konfigurasi IP pada *parent interface* fisik (jika ada).
* **SRS-L3-04 (Routing Table & Longest Prefix Match):**
  * Setiap interface fisik aktif maupun sub-interface aktif yang memiliki IP valid secara otomatis mendaftarkan rute *Directly Connected* ke dalam tabel routing Router.
  * Saat meneruskan paket ke `dest_ip_int`, Router mencari entri rute yang memenuhi `(dest_ip_int & route.mask_int) == route.network_int`. Jika terdapat lebih dari satu kecocokan, Router wajib memilih rute dengan nilai prefix CIDR ($n$) terbesar (*Longest Prefix Match*).
* **SRS-L3-05 (Inter-VLAN Forwarding / Router-on-a-Stick):**
  * Jika *egress interface* yang dipilih oleh tabel routing adalah sebuah sub-interface (termasuk pada port fisik yang sama dengan port masuk), Router wajib mengganti metadata `frame.vlan_id` menjadi `egress_sub_if.vlan_id` dan mengirimkan *frame* keluar melalui *parent interface* fisiknya.
  * Jika *egress interface* adalah port fisik non-VLAN, Router wajib menghapus metadata `frame.vlan_id` (*untagged*) sebelum mengirimkannya keluar.

### 4.5 Modul End-Device (Host / PC) & Diagnostik
* **SRS-HOST-01 (Penentuan Next-Hop):** Saat Host mengirimkan paket ke `dest_ip_int`:
  * Host mengecek kesamaan subnet menggunakan `SRS-IP-05`.
  * Jika berada di subnet yang sama, paket dikirim langsung ke `dest_ip_int`.
  * Jika berbeda subnet, paket diarahkan ke `default_gateway_int` yang dikonfigurasi pada Host. Jika *default gateway* belum dikonfigurasi atau tidak berada dalam subnet yang sama dengan IP Host, paket gagal dikirim (*Network Unreachable*).
* **SRS-DIAG-01 (ICMP / Ping End-to-End):** Utilitas `ping` in-game wajib menggunakan alur paket Layer 2 dan Layer 3 di atas secara penuh, sehingga:
  * `ping` antar-host dalam satu VLAN berhasil tanpa melewati Router.
  * `ping` antar-host berbeda VLAN gagal jika tidak ada Router (atau rute tidak tersedia).
  * `ping` antar-host berbeda VLAN berhasil jika Router memiliki sub-interface aktif untuk kedua VLAN tersebut dan *default gateway* kedua host benar.

---

## 5. Spesifikasi Kebutuhan Non-Fungsional

### 5.1 Performa
* Seluruh operasi kalkulasi subnet dan *routing lookup* pada jalur pemrosesan paket (*hot path*) wajib menggunakan bilangan bulat 32-bit dan operasi *bitwise* murni (tanpa parsing string ulang di setiap paket).
* Pencarian sub-interface berdasarkan `vlan_id` pada Router dan pengecekan `vlan_id` pada Switch wajib menggunakan struktur `Dictionary` ($O(1)$ *lookup*).

### 5.2 Keandalan & Penanganan Kesalahan (Error Handling)
* Kesalahan sintaks pada terminal `netsh` atau ketidakcocokan konfigurasi jaringan tidak boleh memicu *unhandled exception* atau *crash* pada Godot Engine.
* Sistem wajib mencegah *routing loop* tak terbatas dengan menghormati atau mengurangi nilai TTL (*Time-To-Live*) paket pada setiap lompatan (*hop*) Layer 3 (jika TTL mencapai 0, paket di-*drop*).

### 5.3 Kompatibilitas Mundur & Persistensi
* **Backward Compatibility:** Perangkat yang dimuat dari *save file* lama (tanpa metadata mod) harus otomatis diinisialisasi ke state standar (`mode = "access"`, `access_vlan = 1`) tanpa merusak konektivitas bawaan.
* **Persistensi:** Seluruh struktur konfigurasi mod (IP/Mask 32-bit, tabel VLAN, mode port, sub-interface) wajib diserialisasi ke format JSON/Dictionary yang kompatibel dengan sistem *save* game.

---

## 6. Matriks Validasi & Edge Cases

| Skenario / Kondisi | Perilaku Sistem yang Diharapkan |
| :--- | :--- |
| Input IP `192.168.1.256/24` | **Tolak** — Oktet melebihi batas maksimal 255. |
| Input Mask `255.0.255.0` | **Tolak** — Subnet mask tidak kontigu (*non-contiguous*). |
| Input IP `10.0.0.0/24` untuk Host | **Tolak** — Alamat adalah Network ID. |
| Input IP `10.0.0.255/24` untuk Host | **Tolak** — Alamat adalah Broadcast Address. |
| Input VLAN ID `0` atau `4095` | **Tolak** — Di luar rentang standar IEEE 802.1Q (`1–4094`). |
| Paket VLAN A masuk ke Switch tanpa Router menuju Host VLAN B | **Drop** di Layer 2 — Isolasi *broadcast domain* terjaga. |
| Paket *untagged* masuk ke Trunk Port | Diberi tag sesuai `native_vlan` (default `1`). |
| Dua sub-interface pada port Router yang sama memakai VLAN ID sama | **Tolak** — Duplikasi enkapsulasi 802.1Q pada satu *parent interface*. |
| Host mengirim paket ke subnet berbeda tanpa Default Gateway | **Gagal** — Kembalikan status *Network Unreachable* ke utilitas diagnostik. |
## Rilis v1.1.0

Di bawah ini NET menerima network/prefix atau network mask desimal kontigu.

- RT7. `ip route add NET [via] <gateway> [metric <n>]` menerima metrik
  positif. `no ip route NET [[via] <gateway>]` menghapus rute terkait.
  `show route` menandai connected C, static S dan default S* (0.0.0.0/0).
  Uji ping melalui dua router dengan LPM arah pergi dan pulang serta TTL.
- DS7. `ip dhcp excluded-address <awal> [akhir]` inklusif.
  `ip dhcp pool <nama>` diikuti salah satu opsi `network NET`,
  `default-router <ip>`, `dns-server <ip> ...`, `domain-name <nama>`,
  `lease <detik>` (default 86400). Awalan `no` menghapus rentang, opsi
  atau seluruh pool. `show ip dhcp pool` dan `show ip dhcp binding`
  menampilkan konfigurasi dan sewa aktif per HWADDR.
- DC7. `ip addr <if> dhcp` dan `ip dhcp renew <if>` memulai DORA lokal.
  `ip dhcp release <if>` melepas sewa. Tampilkan status dan DNS melalui
  `show interfaces` dan tooltip. Sediakan help dan ? untuk sintaks di atas.
  Jika alamat host 1–10 dikecualikan pada /24 kosong, klien pertama mendapat
  host 11, tetap sama saat renew dan setelah save/load. VLAN lain tidak
  mendapat tawaran. Save lama memulai dengan DHCP nonaktif.
