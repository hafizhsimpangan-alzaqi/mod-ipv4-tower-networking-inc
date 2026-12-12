# Product Requirements Document (PRD)
## Real-World IPv4 Addressing & IEEE 802.1Q VLAN Mod untuk *Tower Networking Inc.*

| Atribut | Detail |
| :--- | :--- |
| **Nama Proyek** | TNI Real-World Networking Mod (IPv4 CIDR/Subnetting & VLAN 802.1Q) |
| **Target Game** | *Tower Networking Inc.* (Godot Engine) |
| **Rilis Mod** | v1.1.0 — Static routing multi-hop dan DHCPv4 |
| **Versi Dokumen** | 2.0 (Revisi Vendor-Neutral & Detail Teknis) |
| **Status** | Final Draft — Siap untuk Penyusunan SRS, TDD, dan Master Prompt |
| **Target Eksekusi** | AI Coding Agent (Antigravity / Codex) & Developer Mod |

---

## 1. Ringkasan Eksekutif
Mod ini dirancang untuk menghadirkan mekanisme jaringan komputer standar industri dunia nyata ke dalam ekosistem simulasi game *Tower Networking Inc.* Mod ini bersifat **vendor-neutral**—tidak terikat pada satu merek perangkat tertentu (seperti Cisco, MikroTik, Huawei, atau TP-Link), melainkan mengimplementasikan standar protokol universal **IPv4 (RFC 791 / RFC 4632)** dan **IEEE 802.1Q (VLAN Tagging)**.

Melalui integrasi langsung dengan terminal debugger (`netsh`) di dalam game, pemain diberikan kebebasan penuh untuk merancang topologi jaringan realistis menggunakan rentang IP, *subnet mask*, dan *VLAN ID* secara dinamis sesuai kebutuhan skenario masing-masing. Seluruh lalu lintas paket, isolasi *broadcast domain* di Layer 2, hingga *inter-VLAN routing* di Layer 3 akan berjalan secara fungsional dan dapat diuji langsung menggunakan perangkat serta utilitas diagnostik bawaan game (seperti `ping`).

---

## 2. Latar Belakang & Masalah yang Diselesaikan
Pada mekanik standar game simulasi jaringan, sistem pengalamatan IP dan segmentasi trafik sering kali disederhanakan demi kemudahan bermain. Bagi pemain yang ingin menerapkan ilmu *networking* dasar hingga menengah (seperti *subnetting*, pemisahan segmen jaringan dengan VLAN, dan *Router-on-a-Stick*), keterbatasan tersebut menghambat eksperimen topologi nyata.

Mod ini menyelesaikan masalah tersebut dengan:
1. Menyuntikkan lapisan logika jaringan virtual melalui *Godot Mod Loader* tanpa merusak *core engine* game.
2. Membuka dukungan penuh terhadap format pengalamatan IPv4 asli (CIDR maupun Subnet Mask desimal bertitik).
3. Menerapkan aturan *switching* Layer 2 (Access/Trunk) dan *routing* Layer 3 (Sub-interface & Inter-VLAN Routing) yang ketat dan akurat.

---

## 3. Tujuan Proyek & Indikator Keberhasilan
1. **Universalitas & Kebebasan Konfigurasi:** Pemain bebas menentukan alamat IPv4, panjang prefix/subnet mask, VLAN ID (1–4094), dan nama/label VLAN secara dinamis tanpa dibatasi oleh nilai *hardcoded*.
2. **Akurasi Protokol Dunia Nyata:** Mekanisme pemrosesan paket di dalam game mencerminkan cara kerja perangkat jaringan fisik (isolasi Layer 2, *tagging/untagging* 802.1Q, dan *routing lookup* berbasis *bitwise*).
3. **Integrasi Mulus dengan `netsh`:** Seluruh perintah konfigurasi dapat dijalankan dari terminal/debugger in-game (`netsh`) dengan sintaks yang intuitif, konsisten, dan memberikan umpan balik (*feedback*) yang jelas.
4. **Fungsionalitas End-to-End:** Perangkat in-game (Router, Switch Manageable, Host/PC) mampu bertukar paket dan merespons utilitas diagnostik (`ping`) secara akurat sesuai aturan subnetting dan VLAN yang dikonfigurasi.

---

## 4. Ruang Lingkup (Scope)

### 4.1 In-Scope (Termasuk dalam Pengembangan)
* **Pengalamatan IPv4 & Kalkulasi Subnetting:**
  * Dukungan penuh untuk input format **CIDR** (`<IP>/<Prefix>`, contoh: `x.x.x.x/n`) dan format **Dotted-Decimal Subnet Mask** (`<IP> <SubnetMask>`, contoh: `x.x.x.x 255.255.255.0`).
  * Perhitungan *bitwise* 32-bit untuk menentukan *Network Address*, *Broadcast Address*, *Valid Host Range*, dan kecocokan subnet (*Same-Subnet Check*).
* **Manajemen VLAN IEEE 802.1Q (Layer 2 — Switch Manageable):**
  * Pembuatan, pengubahan, dan penghapusan VLAN secara dinamis dengan rentang standar **1 hingga 4094** beserta dukungan label/nama opsional.
  * Konfigurasi mode port switch menjadi **Access Port** (terikat pada satu VLAN ID, melakukan *tagging* saat *ingress* dari host dan *untagging* saat *egress* ke host).
  * Konfigurasi mode port switch menjadi **Trunk Port** (meneruskan *frame* bertag 802.1Q untuk satu, beberapa, atau seluruh VLAN yang diizinkan).
  * Isolasi *broadcast domain* mutlak antar-VLAN pada perangkat Layer 2.
* **Sub-Interface Virtual & Inter-VLAN Routing (Layer 3 — Router):**
  * Pembuatan sub-interface virtual pada satu interface fisik Router (pola *Router-on-a-Stick*), di mana setiap sub-interface dapat dikaitkan dengan satu VLAN ID (enkapsulasi 802.1Q) dan memiliki IP Gateway serta subnet mask masing-masing.
  * Dukungan antarmuka campuran pada satu Router: beberapa port fisik dapat berjalan sebagai *routed port* biasa (tanpa VLAN), sementara port fisik lainnya dapat menjalankan *trunking* dengan banyak sub-interface VLAN.
  * Penerusan paket otomatis antar-VLAN (*Inter-VLAN Routing*) untuk semua subnet yang terhubung secara langsung (*directly connected*) pada Router yang sama.
* **Integrasi Terminal `netsh` & Diagnostik:**
  * Perluasan *command parser* pada terminal `netsh` bawaan game.
  * Kompatibilitas penuh dengan perintah diagnostik in-game (`ping` dan inspeksi paket di debugger).
* **Kompatibilitas Mundur (Backward Compatibility):**
  * Perangkat yang tidak dikonfigurasi VLAN oleh pemain secara otomatis beroperasi pada **Default VLAN (VLAN 1)** agar mekanik bawaan game dan *save file* lama tetap berjalan normal tanpa *crash*.

### 4.2 Out-of-Scope (Di Luar Pengembangan Fase 1)
* Protokol *dynamic routing* (OSPF, BGP, EIGRP, RIP).
* Pengalamatan IPv6.
* Protokol redundansi Layer 2 seperti Spanning Tree Protocol (STP/RSTP) dan Link Aggregation (LACP/EtherChannel).
* Aturan *Firewall* kompleks / *Access Control List* (ACL) tingkat lanjut.
* Manajemen DHCP Server dinamis per VLAN (pada fase 1, fokus utama adalah konfigurasi IP statis dan validasi konektivitas).

---

## 5. Arsitektur Konseptual & Alur Kerja Sistem

### 5.1 Alur Paket pada Host / PC (End Device)
* Host mengirimkan paket IP standar tanpa tag VLAN (*untagged frame*).
* Sebelum mengirim paket, Host memeriksa apakah IP tujuan berada dalam subnet yang sama menggunakan operasi *bitwise* (`(Source_IP & Subnet_Mask) == (Dest_IP & Subnet_Mask)`).
  * Jika **sama**, paket dikirim langsung ke MAC tujuan di segmen Layer 2.
  * Jika **berbeda**, paket diarahkan ke alamat **Default Gateway** (IP sub-interface/interface Router pada subnet tersebut).

### 5.2 Alur Paket pada Switch Manageable (Layer 2)
* **Ingress (Paket Masuk):**
  * Jika masuk melalui **Access Port**, Switch menempelkan metadata `vlan_id` sesuai konfigurasi port tersebut ke dalam *frame*.
  * Jika masuk melalui **Trunk Port**, Switch membaca metadata `vlan_id` (tag 802.1Q) yang sudah ada pada *frame*. Jika *frame* tidak bertag, Switch mengasumsikan *Native/Default VLAN* (VLAN 1).
* **Forwarding & Filtering:**
  * Switch hanya meneruskan *frame* ke port tujuan yang memiliki `vlan_id` yang sama (untuk Access Port) atau ke Trunk Port yang mengizinkan `vlan_id` tersebut.
  * *Frame* tidak pernah diizinkan menyeberang ke Access Port dengan `vlan_id` berbeda.
* **Egress (Paket Keluar):**
  * Jika keluar melalui **Access Port**, Switch melepas tag `vlan_id` (*untagged*) sebelum diterima oleh Host.
  * Jika keluar melalui **Trunk Port**, Switch mempertahankan tag `vlan_id` (*tagged*) untuk dikirim ke Switch lain atau Router.

### 5.3 Alur Paket pada Router (Layer 3 — Inter-VLAN Routing)
* Router menerima *frame* bertag `vlan_id` pada port fisik yang memiliki sub-interface.
* Router mencocokkan `vlan_id` pada *frame* dengan sub-interface yang sesuai (enkapsulasi 802.1Q).
* Router melakukan *routing lookup* berdasarkan IP tujuan pada tabel routing internal:
  * Mencari subnet tujuan yang cocok menggunakan *longest prefix match* berbasis *bitwise*.
  * Menentukan interface keluar (*egress interface*), baik berupa sub-interface VLAN lain pada port fisik yang sama (*Router-on-a-Stick*) maupun port fisik non-VLAN lainnya.
* Jika keluar melalui sub-interface VLAN tujuan, Router mengganti tag `vlan_id` pada *frame* sesuai VLAN tujuan, lalu mengirimkannya kembali ke Switch.

---

## 6. Kebutuhan Fungsional (Functional Requirements)

### 6.1 Parser CLI (`netsh`) & Validasi Input
* **FR-01 (Dual-Format IP Input):** Parser `netsh` harus menerima konfigurasi alamat IPv4 dalam format CIDR (`<ip>/<prefix>`) maupun Dotted-Decimal Subnet Mask (`<ip> <netmask>`).
* **FR-02 (Normalisasi Internal):** Kedua format input harus dinormalisasi ke dalam struktur integer 32-bit internal untuk menghindari inkonsistensi kalkulasi.
* **FR-03 (Validasi Ketat):** Sistem wajib menolak input yang melanggar standar IPv4, meliputi:
  * Format oktet di luar rentang `0–255`.
  * Prefix CIDR di luar rentang `0–32` atau Subnet Mask yang tidak kontigu (*non-contiguous mask*, misal `255.0.255.0`).
  * Penggunaan *Network Address* atau *Broadcast Address* sebagai alamat IP Host/Interface (kecuali untuk kasus khusus point-to-point `/31` atau host route `/32` jika diaktifkan).
  * VLAN ID di luar rentang `1–4094`.
* **FR-04 (Inspeksi Konfigurasi):** Terminal `netsh` harus menyediakan perintah `show` (atau setara) untuk melihat daftar interface, sub-interface, IP/subnet, tabel VLAN, dan tabel routing aktif pada perangkat.

### 6.2 Fungsionalitas Switch & VLAN
* **FR-05 (Database VLAN Dinamis):** Switch harus dapat menyimpan daftar VLAN yang dibuat pengguna secara dinamis (ID dan nama opsional).
* **FR-06 (Mode Port Switch):** Setiap port fisik pada Switch dapat diatur secara independen ke mode `access` (dengan satu VLAN ID) atau mode `trunk` (dengan daftar VLAN yang diizinkan atau `all`).
* **FR-07 (Isolasi Layer 2):** Trafik *unicast* maupun *broadcast* Layer 2 dari satu VLAN wajib terisolasi dan tidak boleh mencapai perangkat di VLAN lain tanpa melewati perangkat Layer 3.

### 6.3 Fungsionalitas Router & Sub-Interface
* **FR-08 (Manajemen Sub-Interface):** Router harus mendukung pembuatan dan penghapusan sub-interface virtual yang terikat pada *parent interface* fisik secara dinamis (misal: `<parent_if>.<id>`).
* **FR-09 (Enkapsulasi 802.1Q):** Setiap sub-interface wajib dapat dikaitkan dengan satu `vlan_id` unik pada *parent interface* yang sama.
* **FR-10 (Inter-VLAN Routing):** Router wajib meneruskan paket antar-VLAN yang berbeda apabila kedua subnet tersebut aktif pada interface/sub-interface Router.
* **FR-11 (Mixed-Port Support):** Router tetap dapat menjalankan komunikasi normal pada port fisik non-VLAN secara bersamaan dengan port fisik yang menggunakan sub-interface VLAN.

### 6.4 Diagnostik In-Game
* **FR-12 (ICMP / Ping):** Perintah `ping` dari satu Host ke Host lain dalam VLAN yang sama, ke Default Gateway, maupun ke Host di VLAN/subnet berbeda (melalui Router) harus berfungsi dan mengembalikan status keberhasilan atau *timeout/unreachable* secara akurat.

---

## 7. Kebutuhan Non-Fungsional (Non-Functional Requirements)
* **Arsitektur Modding:** Dikembangkan menggunakan **Godot Mod Loader** (GDScript) dengan pendekatan *hooking* / *extension* yang bersih terhadap kelas jaringan dan terminal bawaan *Tower Networking Inc.*, tanpa memodifikasi biner inti game.
* **Efisiensi Performa:** Seluruh pengecekan subnet dan pencocokan VLAN pada alur paket (*packet pipeline*) wajib menggunakan operasi *bitwise* integer 32-bit dan pencarian kamus (*dictionary lookup* $O(1)$) agar tidak menyebabkan *lag* atau penurunan FPS pada topologi besar.
* **Persistensi (Save/Load):** Seluruh konfigurasi IP CIDR, subnet mask, database VLAN, mode port switch, dan sub-interface router harus tersimpan ke dalam data *save* game dan dapat dimuat kembali dengan utuh.
* **Kestabilan & Error Handling:** Kesalahan pengetikan perintah di `netsh` tidak boleh menyebabkan *crash* pada game; sistem cukup menampilkan pesan error yang informatif di terminal.

---

## 8. Referensi Pola Perintah CLI (`netsh`) — Vendor-Neutral
*Catatan: Sintaks di bawah ini adalah pola abstrak (placeholder) yang bersifat general dan harus disesuaikan dengan struktur parser `netsh` bawaan game saat tahap implementasi teknis.*

```text
# 1. Konfigurasi IP (Dual-Format pada Interface / Sub-Interface / Host)
ip address <ipv4_address>/<cidr_prefix>
ip address <ipv4_address> <subnet_mask>
ip gateway <gateway_ipv4_address>

# 2. Konfigurasi VLAN pada Switch Manageable
vlan create <vlan_id> [name <label_opsional>]
vlan delete <vlan_id>
interface <port_id>
  port mode access
  port access vlan <vlan_id>
interface <port_id>
  port mode trunk
  port trunk allowed vlan <vlan_list | all>

# 3. Konfigurasi Sub-Interface pada Router (Router-on-a-Stick)
interface <parent_port_id>.<sub_id>
  encapsulation dot1q <vlan_id>
  ip address <ipv4_address>/<cidr_prefix>   # atau <ipv4_address> <subnet_mask>

# 4. Diagnostik & Verifikasi
show interfaces
show vlan
show route
ping <target_ipv4_address>
```

---

## 9. Kriteria Penerimaan (Acceptance Criteria)
Mod dinyatakan memenuhi syarat dan siap digunakan di dalam game apabila seluruh poin pengujian berikut berhasil:
1. [ ] **Dual-Format Parsing:** Pemain dapat mengonfigurasi IP menggunakan format CIDR maupun Subnet Mask desimal bertitik pada `netsh` dengan hasil kalkulasi subnet yang identik.
2. [ ] **Validasi Error:** Input IP tidak valid, subnet mask tidak valid, atau VLAN ID di luar rentang `1–4094` ditolak dengan pesan error yang jelas tanpa membuat game *crash*.
3. [ ] **Isolasi Layer 2:** Dua perangkat di Switch yang sama dengan konfigurasi *Access Port* pada VLAN ID berbeda gagal melakukan `ping` apabila tidak ada Router yang menghubungkan kedua VLAN tersebut.
4. [ ] **Konektivitas Intra-VLAN:** Dua perangkat di VLAN ID yang sama dan subnet yang sama berhasil melakukan `ping` secara langsung melalui Switch.
5. [ ] **Konektivitas Inter-VLAN (Router-on-a-Stick):** Perangkat di VLAN A berhasil melakukan `ping` ke perangkat di VLAN B melalui satu jalur *trunk* menuju Router yang memiliki sub-interface untuk kedua VLAN tersebut.
6. [ ] **Konektivitas Port Campuran:** Perangkat pada port non-VLAN di Router tetap dapat berkomunikasi dengan perangkat di dalam VLAN melalui proses *routing* Layer 3.
7. [ ] **Kompatibilitas & Persistensi:** *Save file* lama tetap dapat dimuat tanpa error, dan konfigurasi mod yang baru dibuat tetap tersimpan setelah game di-*save* dan di-*load* ulang.
## Rilis v1.1.0 — Tahap 7

Cakupan ini menggantikan penundaan DHCP pada fase pertama. Pemain dapat
menghubungkan beberapa router dengan rute statis spesifik atau default,
lalu menguji ping dua arah. Router menyediakan alamat, gateway, DNS dan
domain melalui pool per subnet. Host, server dan router dapat meminta,
memperbarui atau melepas sewa pada interface pilihan. Broadcast tetap di
VLAN lokal. Pemain dapat memeriksa rute, pool, binding dan status klien
tanpa mengubah save v1.0.0 secara manual. Sintaks dan kriteria ada di [SRS](SRS.md#rilis-v110).
