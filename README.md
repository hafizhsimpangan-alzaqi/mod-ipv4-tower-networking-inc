# Real-World Networking Mod untuk Tower Networking Inc.

**Versi mod: v1.1.1**

Real-World Networking menambahkan konfigurasi jaringan IPv4 realistis ke Tower Networking Inc. Perangkat dipilih dan dikonfigurasi dari terminal `netsh`.

Fitur yang tersedia meliputi IPv4 CIDR dan subnet mask dengan pemeriksaan subnet, VLAN IEEE 802.1Q access dan trunk, router-on-a-stick, routing statis multi-hop dengan longest-prefix match dan default route, serta DHCPv4 server dan client melalui DORA. Konfigurasi disimpan bersama save game. Tooltip perangkat dapat menampilkan alamat IPv4, gateway, VLAN, serta status DHCP dan DNS. CLI menyediakan tabel berkolom rata, bantuan bertingkat, dan perintah penghapusan berawalan `no`.

## Instalasi dan menjalankan mod

### Linux

Dari root repositori, jalankan:

```bash
./launch_rwn_mod.sh
```

Launcher membangun `build/rwn_boot.pck` bila belum ada, lalu menjalankan executable game dari folder `launch/`. Folder tersebut disiapkan sebagai lingkungan lokal launcher. Skrip tidak menulis atau mengganti file instalasi game asli.

### Windows Steam dan Non-Steam

Jalankan `python3 build_rwn_pck.py` sebelum menyalin, bila bundel belum dibuat. Salin dua file berikut ke folder instalasi game Windows:

- `build/rwn_boot.pck`
- `build/launch_rwn_mod.bat`

Klik ganda `launch_rwn_mod.bat`. Launcher juga menerima drag-and-drop `tower_networking_inc.exe` ke file BAT. Jika executable tidak berada di lokasi yang dicari, seret executable tersebut ke launcher.

Launcher mendeteksi folder game Steam standar dan folder di samping launcher. Jika executable game menolak opsi `--main-pack`, launcher menggunakan salinan executable dan PCK di folder sementara. File instalasi asli tidak diganti.

Mod ini berjalan melalui bootstrap `.pck` yang memuat patch dan modul mod ke game. Karena memakai jalur bootstrap ini, mod tidak dipasang atau dikelola sebagai entri di Avril's Mod Manager.

## Konsep dasar terminal netsh

Mulai dengan:

```text
rwn list
rwn use <hwaddr|ip>
```

`rwn list` menampilkan perangkat yang ditemukan, HWADDR, alamat IPv4, dan port. Pilih perangkat menggunakan HWADDR atau alamat yang dikenal game. Setelah target aktif, jalankan satu perintah konfigurasi setiap baris. `rwn status` menunjukkan target terpilih. Perintah konfigurasi juga dapat memakai akhiran `on <hwaddr|ip>`, misalnya `show interfaces on 1001`.

Nama port yang terlihat pada konektor fisik game seperti `p0`, `p1` dipetakan ke nama interface CLI `port0`, `port1`. Gunakan nama interface CLI saat mengatur IPv4, routing, atau sub-interface, dan gunakan ID port CLI pada perintah switchport.

Terminal memproses perintah satu baris. Tempelkan perintah satu per satu, bukan sebagai blok multi-line.

## Referensi perintah CLI

Bantuan umum tersedia dengan `rwn help`, `help rwn`, atau `rwn ?`. Banyak subperintah juga menerima bentuk seperti `ip addr help`, `ip route ?`, `vlan add help`, `port help`, dan `no help`. Bantuan DHCP dapat diminta dengan `ip dhcp ?` atau `show ip dhcp ?`.

### A. Manajemen target dan bantuan

| Perintah | Fungsi | Contoh |
|---|---|---|
| `rwn list` | Daftar perangkat, HWADDR, IPv4, dan port | `rwn list` |
| `rwn use <hwaddr|ip>` | Memilih perangkat untuk perintah berikutnya | `rwn use 1001` |
| `rwn use clear` | Menghapus target aktif | `rwn use clear` |
| `rwn status` | Menampilkan target aktif | `rwn status` |
| `rwn help`, `rwn ?`, `help rwn` | Referensi perintah mod | `rwn help` |
| `<perintah> help`, `<perintah> ?` | Bantuan bertingkat untuk subperintah | `ip route help` |

### B. IPv4, interface, dan gateway

| Perintah | Fungsi dan batasan | Contoh |
|---|---|---|
| `ip addr <if> <ip>/<prefix>` | Mengatur IPv4 CIDR, prefix `/0` sampai `/32`; alamat network/broadcast ditolak untuk prefix di bawah 31 | `ip addr port0 192.168.10.2/24` |
| `ip addr <if> <ip> <mask>` | Bentuk subnet mask desimal kontigu | `ip addr port0 192.168.10.2 255.255.255.0` |
| `ip add`, `ip address` | Alias `ip addr` | `ip add port0 192.168.10.2/24` |
| `ip addr del <if>` | Membersihkan alamat interface | `ip addr del port0` |
| `ip gateway <ip>` | Mengatur gateway; jika interface sudah beralamat, gateway harus berada pada salah satu subnet interface | `ip gateway 192.168.10.1` |
| `ip gw <ip>` | Alias gateway | `ip gw 192.168.10.1` |
| `ip link <if> <up|down>` | Mengubah status administratif interface | `ip link port0 down` |
| `interface <parent>.<id> vlan <vid>` | Membuat sub-interface dan mengaitkannya ke VLAN 1–4094 | `interface port1.10 vlan 10` |
| `interface <if> ip <ip/prefix | ip mask>` | Mengatur alamat pada interface atau sub-interface | `interface port1.10 ip 192.168.10.1/24` |
| `interface <if> <up|down>` | Mengubah status interface | `int port1.10 down` |
| `int`, `if` | Alias `interface` | `int port1.10 vlan 10` |

Untuk IPv4 pada perangkat host, `ip addr` juga membuat connected route. Subnet yang tumpang tindih dengan interface lain pada perangkat yang sama ditolak.

### C. VLAN IEEE 802.1Q dan switchport

VLAN harus terdaftar sebelum dipakai sebagai access VLAN, native VLAN, atau VLAN allowed.

| Perintah | Fungsi dan batasan | Contoh |
|---|---|---|
| `vlan add <vid> [name] <label>` | Membuat atau memberi nama VLAN 1–4094 | `vlan add 10 Staff` |
| `vlan create` | Alias `vlan add` | `vlan create 20 name Guest` |
| `vlan del <vid>` | Menghapus VLAN; VLAN 1 tidak dapat dihapus | `vlan del 20` |
| `port <id> mode <access|trunk>` | Mengatur mode port | `port port0 mode access` |
| `port <id> access vlan <vid>` | Menetapkan VLAN access yang telah dibuat | `port port0 access vlan 10` |
| `port <id> trunk native <vid>` | Menetapkan native VLAN yang telah dibuat | `port port2 trunk native 1` |
| `port <id> trunk allowed all` | Mengizinkan seluruh VLAN terdaftar | `port port2 trunk allowed all` |
| `port <id> trunk allowed <v1,v2,...>` | Membatasi trunk ke daftar VLAN terdaftar | `port port2 trunk allowed 1,10,20` |
| `switchport` | Alias akar perintah `port` | `switchport port2 mode trunk` |

### D. Static routing multi-hop

Router memilih rute dengan prefix terpanjang, kemudian metric terkecil untuk prefix yang sama. Next-hop harus dapat dicapai melalui interface lokal yang terhubung. Default route menggunakan `0.0.0.0/0`.

| Perintah | Fungsi dan batasan | Contoh |
|---|---|---|
| `ip route add <network/prefix> [via] <gateway> [metric <n>]` | Menambah static route; metric 1–65535 | `ip route add 172.16.0.0/16 via 10.0.0.2 metric 5` |
| `ip route add <network> <mask> [via] <gateway> [metric <n>]` | Bentuk subnet mask desimal | `ip route add 172.16.0.0 255.255.0.0 10.0.0.2 metric 5` |
| `ip route add 0.0.0.0/0 via <gateway> [metric <n>]` | Menambah default route | `ip route add 0.0.0.0/0 via 10.0.0.2 metric 1` |
| `no ip route <network/prefix> [via] <gateway>` | Menghapus rute yang cocok | `no ip route 172.16.0.0/16 via 10.0.0.2` |
| `no ip route <network> <mask> [via] <gateway>` | Menghapus rute dengan notasi mask | `no ip route 172.16.0.0 255.255.0.0 10.0.0.2` |

Rute tanpa gateway tidak didukung. Opsi metric memakai bentuk eksplisit `metric <n>`; sintaks lama dengan interface keluaran opsional juga diterima oleh parser.

### E. DHCPv4 server dan client

Pool memakai network dan gateway yang sesuai dengan subnet interface server. Jaringan pool harus ditulis sebagai alamat network dan prefix maksimal `/30`. Excluded range mencakup kedua alamat batas. Alokasi memilih alamat host bebas terendah; server mengecualikan alamat interface sendiri, gateway, rentang excluded, dan binding lain.

| Perintah | Fungsi dan batasan | Contoh |
|---|---|---|
| `ip dhcp excluded-address <awal> [akhir]` | Mengecualikan satu alamat atau rentang inklusif | `ip dhcp excluded-address 192.168.10.1 192.168.10.10` |
| `ip dhcp pool <nama> network <network/prefix>` | Menetapkan network pool | `ip dhcp pool LAN network 192.168.10.0/24` |
| `ip dhcp pool <nama> network <network> <mask>` | Menetapkan network dengan subnet mask | `ip dhcp pool LAN network 192.168.10.0 255.255.255.0` |
| `ip dhcp pool <nama> default-router <ip>` | Gateway yang ditawarkan kepada client | `ip dhcp pool LAN default-router 192.168.10.1` |
| `ip dhcp pool <nama> dns-server <ip> [ip...]` | Satu atau lebih DNS server | `ip dhcp pool LAN dns-server 192.168.10.2` |
| `ip dhcp pool <nama> domain-name <nama-domain>` | Domain untuk client | `ip dhcp pool LAN domain-name lab.example` |
| `ip dhcp pool <nama> lease <detik>` | Durasi sewa positif dalam detik; default 86400 | `ip dhcp pool LAN lease 3600` |
| `ip addr <if> dhcp` | Memulai Discover dan meminta lease melalui DORA pada VLAN lokal | `ip addr port0 dhcp` |
| `ip dhcp renew <if>` | Memulai ulang siklus DORA pada interface | `ip dhcp renew port0` |
| `ip dhcp release <if>` | Melepas lease aktif | `ip dhcp release port0` |

DORA berjalan sebagai frame broadcast pada domain Layer 2 yang sama. Server memerlukan interface aktif dengan alamat pada subnet pool. Lease dan binding disimpan pada state perangkat; konfigurasi client menampilkan DNS dan domain pada `show interfaces` serta tooltip. Renewal saat ini dipicu dengan perintah eksplisit.

### F. Inspeksi dan verifikasi

| Perintah | Alias yang didukung | Fungsi |
|---|---|---|
| `show interfaces` | `show int`, `show interface`, `show if`, `show ip`, `show add`, `show addr`, `show address`, `show ip int`, `show ip interface`, `show ip add`, `show ip addr`, `show ip address` | Status, IPv4/prefix, mask, network, broadcast, VLAN, dan default gateway |
| `show route` | `show routes`, `show ip route`, `show ip routes` | Tabel routing |
| `show vlan` | `show vlans` | Database VLAN dan status port |
| `show port` | `show ports`, `show switchport`, `show switchports` | Mode port, native VLAN, dan allowed VLAN |
| `show ip dhcp pool` | Tidak ada alias tambahan | Konfigurasi pool |
| `show ip dhcp binding` | Tidak ada alias tambahan | Lease per HWADDR |

Kode tabel routing: **C** adalah connected, **S** adalah static, dan **S*** adalah default static route. Semua tabel memakai kolom teks rata.

### G. Membatalkan atau menghapus konfigurasi dengan `no`

| Perintah | Efek |
|---|---|
| `no ip addr <if>` | Membersihkan IPv4 interface |
| `no ip gateway` | Membersihkan default gateway |
| `no ip route <network/prefix> [via] <gateway>` | Menghapus static route |
| `no interface <parent>.<id>` | Menghapus sub-interface, alamat, dan connected route |
| `no vlan <vid>` | Menghapus VLAN; port yang merujuk padanya kembali ke VLAN 1 |
| `no port <id>` | Mengembalikan switchport ke access VLAN 1 |
| `no port <id> trunk allowed <vid>` | Menghapus satu VLAN dari daftar trunk |
| `no ip dhcp excluded-address <awal> [akhir]` | Menghapus rentang yang sama persis dari daftar excluded |
| `no ip dhcp pool <nama>` | Menghapus pool beserta binding dan offer pool itu |
| `no ip dhcp pool <nama> <opsi>` | Menghapus opsi pool, misalnya `no ip dhcp pool LAN domain-name` |
| `no ip addr <if> dhcp` | Mengirim DHCP release untuk interface aktif |
| `no ip dhcp release <if>` | Memulai kembali discovery DORA |

## Studi kasus end-to-end

Topologi contoh ini memakai dua router dan satu switch. Hubungkan host Client ke port access switch `port0`, switch `port1` ke router R1 `port0`, R1 `port1` ke R2 `port1`, dan server tujuan ke R2 `port0`. Pastikan kabel fisik tersebut sesuai dengan port CLI perangkat Anda.

Skema alamat:

| Segmen | Perangkat/interface | Alamat |
|---|---|---|
| Client LAN | R1 `port0` | 192.168.10.1/24 |
| Link R1–R2 | R1 `port1`, R2 `port1` | 10.0.0.1/30, 10.0.0.2/30 |
| Server LAN | R2 `port0`, Server `port0` | 192.168.20.1/24, 192.168.20.2/24 |
| Client DHCP | Client `port0` | Diberikan otomatis, target .11 |

Pilih target memakai `rwn list` dan `rwn use <hwaddr>` sebelum menjalankan blok tiap perangkat. Baris yang dimulai dengan komentar hanyalah penjelasan, jangan tempelkan komentar ke CLI.

**1. Atur switch access VLAN 10.** Jika server DHCP berada pada VLAN 10 default, switch dapat meneruskan frame broadcast tanpa konfigurasi VLAN khusus. Untuk contoh ini, VLAN LAN menggunakan konfigurasi VLAN eksplisit:

```text
rwn use <hwaddr-switch>
vlan add 10 ClientLAN
port port0 mode access
port port0 access vlan 10
port port1 mode access
port port1 access vlan 10
```

**2. Konfigurasikan R1 dan sub-interface VLAN 10.**

```text
rwn use <hwaddr-r1>
interface port0.10 vlan 10
interface port0.10 ip 192.168.10.1/24
ip addr port1 10.0.0.1/30
ip route add 192.168.20.0/24 via 10.0.0.2 metric 1
ip route add 0.0.0.0/0 via 10.0.0.2 metric 10
```

**3. Jadikan link switch–R1 sebagai trunk VLAN 10.** Pada switch, port ke router harus trunk. Port client tetap access.

```text
rwn use <hwaddr-switch>
port port1 mode trunk
port port1 trunk native 1
port port1 trunk allowed 1,10
```

**4. Konfigurasikan R2 dan rute kembali.**

```text
rwn use <hwaddr-r2>
ip addr port1 10.0.0.2/30
ip addr port0 192.168.20.1/24
ip route add 192.168.10.0/24 via 10.0.0.1 metric 1
```

**5. Buat pool DHCP pada R1.**

```text
rwn use <hwaddr-r1>
ip dhcp excluded-address 192.168.10.1 192.168.10.10
ip dhcp pool CLIENTS network 192.168.10.0/24
ip dhcp pool CLIENTS default-router 192.168.10.1
ip dhcp pool CLIENTS dns-server 192.168.20.2
ip dhcp pool CLIENTS domain-name lab.example
ip dhcp pool CLIENTS lease 3600
show ip dhcp pool
```

**6. Minta alamat pada Client.**

```text
rwn use <hwaddr-client>
ip addr port0 dhcp
```

DORA harus berjalan pada VLAN yang sama dengan interface server. Dengan interface router sebagai server, sub-interface yang menerima frame harus terikat ke VLAN yang dipakai switch. Jika server diletakkan pada access port VLAN 10, alamat sub-interface, kabel, dan VLAN ingress harus cocok.

**7. Periksa status dan konektivitas.**

```text
rwn use <hwaddr-client>
show interfaces
ping 192.168.20.2 using <alamat-debugger>
```

Perintah `ping` pada contoh memakai sintaks terminal game, bukan subperintah RWN. Isi `<alamat-debugger>` dengan alamat debugger yang tersedia. Periksa juga `show route`, `show ip dhcp pool`, dan `show ip dhcp binding` pada R1.

**8. Simpan dan muat kembali permainan** menggunakan fungsi save/load bawaan game. Setelah memuat save, jalankan kembali `show interfaces` dan `show ip dhcp binding` untuk memeriksa konfigurasi serta lease.

> Contoh ini menunjukkan bentuk perintah yang didukung. Sesuaikan ID port dan letak server DHCP dengan koneksi fisik topologi. DHCP broadcast tidak melewati router secara otomatis.

## Troubleshooting cepat

| Gejala | Pemeriksaan dan tindakan |
|---|---|
| `ERR: No RWN target device selected` | Jalankan `rwn list`, pilih perangkat dengan `rwn use <hwaddr|ip>`, atau tambahkan akhiran `on <hwaddr|ip>`. |
| `ERR: Subnet overlaps` | Periksa `show interfaces`. Ubah prefix atau alamat agar subnet interface pada perangkat yang sama tidak tumpang tindih. |
| Ping timeout melintasi VLAN | Periksa mode trunk, VLAN native, dan daftar `trunk allowed` di kedua ujung. Pastikan VLAN ada pada database switch dan port client access berada di VLAN yang benar. |
| DHCP tidak menerima Discover | Pastikan client dan server berada pada broadcast domain VLAN yang sama. Router DHCP perlu sub-interface VLAN yang cocok, IP aktif, dan pool dengan network yang sama. |
| Gateway atau next-hop tidak tercapai | Pastikan gateway berada pada subnet lokal dan next-hop static route dapat dicapai melalui interface connected yang aktif. Periksa `show route`. |
| Port fisik tampak tertukar | Bandingkan label konektor `p0`, `p1` dengan interface CLI `port0`, `port1`. Periksa kabel, lalu gunakan `show interfaces` dan `show port`. |
| Interface tidak meneruskan paket | Periksa status dengan `show interfaces`, lalu gunakan `ip link <if> up` bila interface sedang down. |
