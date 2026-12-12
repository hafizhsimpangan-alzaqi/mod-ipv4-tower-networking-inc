# Technical Design Document (TDD)
## Real-World IPv4 Addressing & IEEE 802.1Q VLAN Mod untuk *Tower Networking Inc.*

| Atribut | Detail |
| :--- | :--- |
| **Nama Proyek** | TNI Real-World Networking Mod (IPv4 CIDR/Subnetting/VLSM & VLAN 802.1Q) |
| **Rilis Mod** | v1.1.0 — Static routing multi-hop dan DHCPv4 |
| **Versi Dokumen** | 1.0 |
| **Acuan Baseline** | `PRD_TNI_CIDR_VLAN_Mod.md` (v2.0) & `SRS_TNI_CIDR_VLAN_Mod.md` (v1.0) |
| **Target Engine** | Godot Engine (*Godot Mod Loader* — GDScript) |
| **Status** | Final Draft — Siap untuk Eksekusi AI Coding Agent |

---

## 1. Arsitektur Sistem & Struktur Direktori Mod

Mod ini dibangun menggunakan arsitektur *non-invasive extension* di atas **Godot Mod Loader**. Seluruh logika inti jaringan (Layer 2, Layer 3, dan kalkulasi *bitwise*) dipisahkan ke dalam modul-modul independen agar mudah diuji dan tidak terikat erat (*loosely coupled*) dengan skrip bawaan game.

### 1.1 Struktur Direktori Mod
```text
mods-unpacked/
└── AuthorName-RealWorldNetworking/
    ├── manifest.json                 # Metadata mod untuk Godot Mod Loader
    ├── mod_main.gd                   # Entry point & registrasi script extensions
    ├── core/                         # Logika protokol murni (independen dari node game)
    │   ├── ipv4_utils.gd             # Kalkulasi bitwise 32-bit, CIDR, VLSM, validasi
    │   ├── device_net_state.gd       # Struktur data interface, VLAN DB, & routing table
    │   ├── switch_l2_engine.gd       # Logika IEEE 802.1Q (Ingress, Filtering, Egress)
    │   ├── router_l3_engine.gd       # Logika Sub-interface & Inter-VLAN Routing (LPM)
    │   └── netsh_parser.gd           # Parser perintah CLI dual-format (vendor-neutral)
    └── extensions/                   # Script hooks yang menimpa/memperluas skrip game asli
        ├── netsh_terminal_ext.gd     # Hook ke terminal debugger (netsh) bawaan game
        ├── packet_pipeline_ext.gd    # Hook ke pemrosesan pengiriman/penerimaan paket
        └── save_manager_ext.gd       # Hook ke serialisasi Save/Load game
```

### 1.2 Diagram Alur Integrasi
```text
[ Pemain / Terminal netsh ]
            │ (Input CLI String)
            ▼
[ extensions/netsh_terminal_ext.gd ] ──► [ core/netsh_parser.gd ] ──► [ core/ipv4_utils.gd ]
                                                   │
                                        (Update State Konfigurasi)
                                                   ▼
                                        [ core/device_net_state.gd ] ◄──► [ extensions/save_manager_ext.gd ]
                                                   │
                                      (Dibaca saat paket melintas)
                                                   ▼
[ Engine Game: Paket Melintas ] ──► [ extensions/packet_pipeline_ext.gd ]
                                       ├──► Host: Same-Subnet & Gateway Check
                                       ├──► Switch: [ core/switch_l2_engine.gd ] (802.1Q)
                                       └──► Router: [ core/router_l3_engine.gd ] (Inter-VLAN LPM)
```

---

## 2. Strategi Hooking (Godot Mod Loader)

Pada `mod_main.gd`, mod akan mendaftarkan *script extension* menggunakan API standar Godot Mod Loader (`ModLoaderMod.install_script_extension`). AI Coding Agent **wajib** memetakan path skrip asli dari *Tower Networking Inc.* terlebih dahulu sebelum menuliskan path target di bawah ini:

1. **CLI Hook (`netsh_terminal_ext.gd`):**
   * Mencegat fungsi eksekusi perintah pada terminal `netsh`.
   * Memeriksa apakah perintah cocok dengan pola perintah mod (`ip`, `vlan`, `interface`, `port`, `encapsulation`, `show`).
   * Jika cocok, perintah ditangani oleh `NetshParser` dan mengembalikan string *output* ke layar terminal tanpa meneruskannya ke *parser* bawaan. Jika tidak cocok, panggil `super(...)` agar perintah bawaan game tetap bekerja normal.
2. **Packet Pipeline Hook (`packet_pipeline_ext.gd`):**
   * Mencegat metode *receive/forward packet* pada node perangkat jaringan (Host, Switch, Router).
   * Menyisipkan atau membaca metadata `vlan_id` dan `ttl` pada objek paket sebelum diteruskan ke port/node berikutnya.
3. **Save/Load Hook (`save_manager_ext.gd`):**
   * Mencegat fungsi `serialize()` / `deserialize()` pada perangkat untuk menyisipkan key khusus (misal: `"rwn_mod_state"`) ke dalam *save dictionary* perangkat.

---

## 3. Desain Modul & Struktur Data (GDScript)

### 3.1 Modul `core/ipv4_utils.gd` (Kalkulasi Bitwise 32-Bit)
> **Catatan Teknis Penting GDScript:** Tipe data `int` di Godot Engine adalah **64-bit signed integer**. Oleh karena itu, setiap operasi *bit-shifting* ke kiri (`<<`) atau negasi bitwise (`~`) **wajib** di-masking dengan `& 0xFFFFFFFF` agar tetap berada dalam rentang *unsigned 32-bit* ($0$ hingga $4294967295$) dan tidak menghasilkan angka negatif.

* **Konstanta:** `const MASK_32BIT: int = 0xFFFFFFFF`
* **Antarmuka Fungsi Utama:**
  * `ip_to_int(ip_str: String) -> int`: Memecah 4 oktet, memvalidasi tiap oktet ($0 \le o \le 255$), dan mengembalikan integer 32-bit (atau `-1` jika tidak valid).
  * `int_to_ip(ip_int: int) -> String`: Mengonversi 32-bit integer kembali ke string `"A.B.C.D"`.
  * `cidr_to_mask(prefix: int) -> int`:
    * Jika `prefix == 0`, kembalikan `0`.
    * Jika $0 < \text{prefix} \le 32$, kembalikan `(MASK_32BIT << (32 - prefix)) & MASK_32BIT`.
  * `is_valid_netmask(mask_int: int) -> bool`: Memastikan bit `1` kontigu dari kiri ke kanan menggunakan trik bitwise:
    ```gdscript
    var inv: int = (~mask_int) & MASK_32BIT
    return ((inv + 1) & inv) == 0
    ```
  * `mask_to_cidr(mask_int: int) -> int`: Menghitung jumlah bit `1` pada `mask_int` yang sudah tervalidasi.
  * `get_network_address(ip_int: int, mask_int: int) -> int`: `return ip_int & mask_int`
  * `get_broadcast_address(ip_int: int, mask_int: int) -> int`: `return (ip_int & mask_int) | ((~mask_int) & MASK_32BIT)`
  * `is_same_subnet(ip1: int, ip2: int, mask_int: int) -> bool`: `return (ip1 & mask_int) == (ip2 & mask_int)`
  * `is_valid_host_ip(ip_int: int, mask_int: int, prefix: int) -> bool`: Jika `prefix <= 30`, pastikan `ip_int != network` dan `ip_int != broadcast`.
  * `parse_ip_args(arg1: String, arg2: String = "") -> Dictionary`: Mendukung dual-format (`"x.x.x.x/n"` atau `"x.x.x.x"`, `"255.255.255.0"`). Mengembalikan `{ "valid": bool, "ip_int": int, "mask_int": int, "cidr": int, "network_int": int, "error": String }`.

### 3.2 Modul `core/device_net_state.gd` (Struktur Data Perangkat)
Setiap perangkat jaringan di dalam game akan memiliki instance state yang menyimpan konfigurasi mod secara terstruktur:

#### A. State Host (End-Device)
```gdscript
var host_state: Dictionary = {
    "ip_int": 0,
    "mask_int": 0,
    "cidr": 0,
    "network_int": 0,
    "gateway_int": 0
}
```

#### B. State Switch Manageable (Layer 2)
```gdscript
var switch_state: Dictionary = {
    "vlan_db": {
        1: "default" # Dinamis: { <vlan_id: int>: <label: String> }
    },
    "ports": {
        # Key: port_id (String, misal nama/index port dari game)
        "port_0": {
            "mode": "access",      # "access" | "trunk"
            "access_vlan": 1,      # int (1..4094)
            "native_vlan": 1,      # int (1..4094)
            "allow_all_vlans": true,
            "allowed_vlans": {}    # Dictionary sebagai Set { <vlan_id>: true } untuk O(1) lookup
        }
    }
}
```

#### C. State Router (Layer 3)
```gdscript
var router_state: Dictionary = {
    "interfaces": {
        # Key: parent_port_id (String)
        "port_0": {
            "ip_int": 0,           # Digunakan jika bertindak sebagai routed physical port
            "mask_int": 0,
            "cidr": 0,
            "network_int": 0,
            "subinterfaces": {
                # Key: sub_if_name (String, misal "port_0.100")
                "port_0.100": {
                    "vlan_id": 100,
                    "ip_int": 0,
                    "mask_int": 0,
                    "cidr": 0,
                    "network_int": 0
                }
            },
            # Index cepat O(1) untuk mencocokkan frame masuk bertag VLAN ke sub-interface
            "vlan_to_subif": {
                # <vlan_id: int>: <sub_if_name: String>
            }
        }
    },
    # Routing table selalu diurutkan descending berdasarkan 'cidr' untuk Longest Prefix Match
    "routing_table": [
        # { "network_int": int, "mask_int": int, "cidr": int, "out_port": String, "out_subif": String, "out_vlan": int, "next_hop_int": int }
    ]
}
```

### 3.3 Metadata Paket (`PacketMeta`)
Agar tidak merusak struktur paket bawaan game, mod menyisipkan properti/metadata berikut pada objek paket yang melintas:
* `rwn_vlan_id: int` — Nilai `0` menandakan *untagged frame*; nilai $1 \dots 4094$ menandakan *tagged frame* IEEE 802.1Q.
* `rwn_ttl: int` — Nilai awal `64`. Dikurangi `1` setiap kali melewati proses *routing* Layer 3 untuk mencegah *infinite loop*.

---

## 4. Alur Pemrosesan Paket (Packet Processing Pipeline)

### 4.1 Host Egress (`host_send_packet`)
1. Ambil `dest_ip_int` dari paket.
2. Periksa apakah `IPv4Utils.is_same_subnet(host.ip_int, dest_ip_int, host.mask_int)` bernilai `true`.
3. Jika **true**: Tetapkan target pengiriman Layer 2 langsung ke `dest_ip_int`.
4. Jika **false**:
   * Periksa apakah `host.gateway_int != 0` dan `IPv4Utils.is_same_subnet(host.ip_int, host.gateway_int, host.mask_int)`.
   * Jika valid, arahkan paket ke `host.gateway_int`.
   * Jika tidak valid, batalkan pengiriman dan kembalikan error `Network Unreachable`.
5. Pastikan `packet.rwn_vlan_id = 0` (*untagged*).

### 4.2 Switch Layer 2 Engine (`core/switch_l2_engine.gd`)
1. **Ingress Processing:**
   * Ambil konfigurasi `in_port = switch_state.ports[ingress_port_id]`.
   * Jika `in_port.mode == "access"`:
     * Tetapkan `working_vlan = in_port.access_vlan`.
   * Jika `in_port.mode == "trunk"`:
     * Jika `packet.rwn_vlan_id == 0`: Tetapkan `working_vlan = in_port.native_vlan`.
     * Else: Tetapkan `working_vlan = packet.rwn_vlan_id`.
     * Validasi apakah `working_vlan` diizinkan di `in_port` (`allow_all_vlans` atau `allowed_vlans.has(working_vlan)`). Jika tidak, **DROP** paket.
2. **Forwarding & Filtering (Broadcast Domain Isolation):**
   * Iterasi port tujuan (berdasarkan tabel MAC atau *flooding* untuk *broadcast*/unknown unicast), kecualikan `ingress_port_id`.
   * Untuk setiap kandidat `out_port`:
     * Jika `out_port.mode == "access"`: Hanya teruskan jika `out_port.access_vlan == working_vlan`.
     * Jika `out_port.mode == "trunk"`: Hanya teruskan jika `out_port.allow_all_vlans` atau `out_port.allowed_vlans.has(working_vlan)`.
3. **Egress Processing:**
   * Jika `out_port.mode == "access"`: Set `out_packet.rwn_vlan_id = 0` (*untagging*).
   * Jika `out_port.mode == "trunk"`:
     * Jika `working_vlan == out_port.native_vlan`: Set `out_packet.rwn_vlan_id = 0`.
     * Else: Set `out_packet.rwn_vlan_id = working_vlan` (*tagging 802.1Q*).

### 4.3 Router Layer 3 Engine (`core/router_l3_engine.gd`)
1. **Ingress Validation (Encapsulation Check):**
   * Ambil `parent_if = router_state.interfaces[ingress_port_id]`.
   * Jika `packet.rwn_vlan_id > 0`:
     * Cek `parent_if.vlan_to_subif.has(packet.rwn_vlan_id)` ($O(1)$ lookup).
     * Jika tidak ada, **DROP** paket.
     * Jika ada, identifikasi `in_subif` sebagai antarmuka penerima.
   * Jika `packet.rwn_vlan_id == 0`:
     * Pastikan `parent_if.ip_int != 0`. Jika tidak, **DROP** paket.
2. **Local Delivery Check (misal: `ping` ke Gateway):**
   * Jika `packet.dest_ip_int` cocok dengan IP milik salah satu interface atau sub-interface aktif pada Router ini, proses secara lokal (misal: balas ICMP Echo Reply).
3. **TTL Check & Decrement:**
   * Kurangi `packet.rwn_ttl -= 1`. Jika `packet.rwn_ttl <= 0`, **DROP** paket (TTL Exceeded).
4. **Routing Table Lookup (Longest Prefix Match / VLSM):**
   * Karena `routing_table` selalu diurutkan berdasarkan `cidr` secara menurun (*descending*), iterasi dari indeks `0`:
     * Temukan entri pertama yang memenuhi `(packet.dest_ip_int & route.mask_int) == route.network_int`.
   * Jika tidak ada rute yang cocok, **DROP** paket (*Destination Host/Net Unreachable*).
5. **Egress & Re-Tagging (Inter-VLAN / Router-on-a-Stick):**
   * Jika `route.out_vlan > 0` (keluar melalui sub-interface):
     * Set `packet.rwn_vlan_id = route.out_vlan`.
     * Kirim paket keluar melalui `route.out_port` (meskipun `route.out_port == ingress_port_id`).
   * Jika `route.out_vlan == 0` (keluar melalui port fisik non-VLAN):
     * Set `packet.rwn_vlan_id = 0` (*untagged*).
     * Kirim paket keluar melalui `route.out_port`.

---

## 5. Desain Parser CLI (`core/netsh_parser.gd`)

*Parser* dirancang bersifat *stateless* maupun mendukung *context* ringan (menyesuaikan perilaku `netsh` bawaan game) dan memisahkan token menggunakan spasi (*whitespace splitting*).

* **Tabel Pemetaan Perintah Utama:**
  * `ip address <arg1> [arg2]` $\rightarrow$ Panggil `IPv4Utils.parse_ip_args(arg1, arg2)`. Validasi host IP, perbarui state interface/sub-interface/host, lalu panggil `rebuild_routing_table()` jika pada Router.
  * `ip gateway <ip>` $\rightarrow$ Validasi format IP dan kesamaan subnet dengan IP Host.
  * `vlan create <id> [name <label>]` $\rightarrow$ Validasi $1 \le \text{id} \le 4094$, simpan ke `switch_state.vlan_db`.
  * `vlan delete <id>` $\rightarrow$ Tolak jika `id == 1` (Default VLAN); hapus dari `vlan_db`.
  * `port mode <access|trunk>` $\rightarrow$ Ubah `mode` pada port Switch yang sedang dipilih.
  * `port access vlan <id>` $\rightarrow$ Pastikan `id` valid ($1 \dots 4094$), set `access_vlan`.
  * `port trunk allowed vlan <list|all>` $\rightarrow$ Parse daftar VLAN yang dipisahkan koma (misal `10,20,30`) atau keyword `all`.
  * `interface <parent>.<sub_id>` $\rightarrow$ Buat atau pilih sub-interface pada Router.
  * `encapsulation dot1q <vlan_id>` $\rightarrow$ Validasi keunikan `vlan_id` pada *parent port* yang sama, perbarui `vlan_to_subif`.
  * `show <interfaces|vlan|route>` $\rightarrow$ Format state aktif menjadi tabel teks yang rapi untuk ditampilkan di terminal `netsh`.

---

## 6. Persistensi Data (Save/Load) & Backward Compatibility

* **Serialisasi:** Saat game menyimpan progres, `save_manager_ext.gd` mengambil `Dictionary` state dari `device_net_state.gd` dan menyimpannya ke dalam data perangkat. Kunci integer pada `Dictionary` (seperti `vlan_db` dan `vlan_to_subif`) dikonversi ke `String` saat serialisasi JSON dan dikembalikan ke `int` saat deserialisasi (*load*).
* **Backward Compatibility:** Saat memuat *save file* lama yang tidak memiliki key `"rwn_mod_state"`, sistem secara otomatis memanggil `init_default_state()` (VLAN 1, mode `access`, dan mempertahankan IP bawaan game jika ada) sehingga tidak terjadi error atau putus koneksi pada *save* lama.

---

## 7. Strategi Pengujian (Testing Plan)

1. **Unit Testing (`ipv4_utils.gd`):**
   * Uji konversi CIDR `/0` hingga `/32` dan verifikasi tidak ada *integer overflow* / tanda negatif di GDScript 64-bit.
   * Uji VLSM: pastikan subnet `/27`, `/28`, `/30` pada blok jaringan yang sama tidak saling tumpang tindih dan *Longest Prefix Match* memilih prefix yang lebih spesifik.
   * Uji penolakan *non-contiguous subnet mask* (misal `255.0.255.0`).
2. **Integration Testing (In-Game):**
   * **Tes 1 (Isolasi L2):** 2 Host di Switch yang sama dengan Access VLAN berbeda $\rightarrow$ `ping` wajib *timeout*.
   * **Tes 2 (Intra-VLAN):** 2 Host di Access VLAN sama & subnet sama $\rightarrow$ `ping` wajib sukses.
   * **Tes 3 (Router-on-a-Stick):** 2 Host di VLAN berbeda terhubung ke Switch $\rightarrow$ Trunk ke 1 port Router dengan 2 sub-interface $\rightarrow$ `ping` antar-Host wajib sukses.
   * **Tes 4 (Mixed-Port):** Host di dalam VLAN melakukan `ping` ke Host yang terhubung ke port fisik non-VLAN pada Router yang sama $\rightarrow$ `ping` wajib sukses.
   * **Tes 5 (Save/Load):** Simpan game setelah konfigurasi Tes 3, muat ulang game, dan jalankan `ping` kembali $\rightarrow$ wajib tetap sukses.
## Rilis v1.1.0

- Ikuti [SRS](SRS.md#rilis-v110). RoutingTable memilih prefix terpanjang
  lalu metrik terkecil. Resolusi gateway harus berakhir di interface aktif
  connected, termasuk sub-interface. Simpan tujuan IPv4 akhir terpisah dari
  next-hop L2. Hanya router penerus mengurangi TTL. Echo reply melakukan
  lookup baru dari tujuan kembali ke sumber.
- DhcpEngine menggunakan antrean PacketControl dan tag VLAN switch untuk
  RWN_DHCP_DISCOVER → OFFER → REQUEST → ACK sesuai alur pemilihan
  [RFC 2131 §3.1](https://www.rfc-editor.org/rfc/rfc2131.html#section-3.1).
  Cocokkan transaksi, HWADDR, server dan subnet ingress. Reservasi sementara
  mencegah tawaran ganda. Periksa ulang sebelum commit binding. Pilih host
  bebas terendah selain network, broadcast, alamat lokal dan pengecualian.
  ACK memasang alamat dan opsi. Release atau kedaluwarsa membebaskan alamat.
  Simulasi memakai pesan internal tanpa relay atau encoding UDP eksternal.
- DeviceNetState menyimpan static_routes, dhcp_pools, dhcp_excluded_ranges,
  dhcp_bindings dan opsi per interface di rwn_mod_state. Gunakan waktu Unix
  untuk akhir sewa, default kosong untuk data lama dan bangun ulang indeks
  setelah load. Transaksi yang belum selesai tidak dipersistenkan.
