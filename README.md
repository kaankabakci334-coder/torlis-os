Torlis os

Torlis OS, Debian 12 "Bookworm" depolarını temel alarak geliştirilmiş, KDE Plasma ve GNOME masaüstü ortamlarını destekleyen bir Linux tabanlı işletim sistemidir. Canlı ISO kalıbı olarak dağıtılan sistem, kurulum adımından önce donanım uyumluluğunu test etmeyi ve kullanıcıya güçlü bir sistem kurtarma altyapısı, performans odaklı optimizasyonlar ve oyun dostu bir yapı sunmayı hedefler. Türkiye'de geliştirilmekte olan Torlis OS, Türkçe arayüz desteğiyle birlikte yerel kullanıcılara özelleştirilmiş bir deneyim sunmaktadır. Sistem, düşük donanımlı bilgisayarlarda bile verimli çalışabilmesi için optimize edilmiştir ve işletim sistemi boşta iken RAM tüketimi 700 MB ile 1 GB arasında kalır.

<img width="1919" height="1011" alt="Ekran görüntüsü 2026-11-28 201326" src="https://github.com/user-attachments/assets/63f1eee7-c37a-46af-a496-064ba9a14b57" />

<img width="1919" height="1012" alt="Ekran görüntüsü 2026-11-07 121012" src="https://github.com/user-attachments/assets/11844853-5ab1-41f7-bbb2-bdd77907533e" />

Sürüm 1.2'de sistemin kararlılığı ve kurtarma yetenekleri büyük ölçüde geliştirilmiştir. Sistem dosyası bozulması, çekirdek hatası veya önyükleme sorunları gibi durumlarda kullanıcının müdahale edebilmesi için bir kernel panik ekranı eklenmiştir. Bu ekran, sistem açılmadığında RAM üzerinde çalışan bir arayüz sunarak kullanıcıyı bilgilendirir ve kurtarma seçenekleri açar. Aynı sürümde bir "Kurtarma Menüsü" de devreye alınmıştır. Bu menü sayesinde fsck dosya sistemi denetimi, bozuk paket onarımı, GRUB önyükleyici onarımı, initramfs yeniden oluşturma ve kullanıcı şifre sıfırlama gibi işlemler tek bir arayüzden gerçekleştirilebilmektedir. Ayrıca kurulum sırasında kullanıcıya hangi yazılımların yükleneceği konusunda seçim yapma imkanı sunan bir uygulama seçici eklenmiştir.


Sürüm 1.3 ise performans ve kullanıcı deneyimi üzerine yoğunlaşmıştır. CachyOS'dan esinlenen hızlı ve görsel bir Plymouth açılış animasyonu eklenmiştir. Bu animasyon, açılış sırasında sistemin ne kadar ilerlediğini gösteren bir ilerleme çubuğu ve dönen logo ile kullanıcıya profesyonel bir görünüm sunar. Aynı zamanda sistemin açılış süresinin kısaltılması, gereksiz arka plan işlemlerinin kapatılması ve donanıma uygun optimizasyonlarla sistem daha hızlı yanıt vermesini sağlamıştır. Oyun severlere yönelik olarak bir "Oyun Karşılama Ekranı" eklenmiştir. Bu ekran, Steam, Lutris, GameMode, MangoHud gibi oyun platformları ve araçlarının kolayca yüklenebilmesini sağlar. Yazılım seçici bölümü ise ofis, internet, medya, oyun, geliştirici ve güvenlik kategorilerinde kullanıcının istediği paketleri kurulum esnasında seçmesini mümkün kılar. Bu sürümde sistemin boşta kalırken RAM tüketiminin 700 MB ile 1 GB arasında tutulması hedeflenmiş ve başarıyla gerçekleştirilmiştir.


Masaüstü Ortamları
Torlis OS, kullanıcılara iki farklı masaüstü ortamı seçeneği sunmaktadır:

KDE Plasma (Varsayılan)
Sistem varsayılan olarak KDE Plasma masaüstü ortamını kullanır. Breeze Koyu Tema ile modern ve göz yormayan bir görünüm sunulur. Animasyonlar varsayılan olarak kapalı tutularak, özellikle sanal makineler ve eski donanımlar üzerinde sistemin daha akıcı çalışması sağlanmıştır. SDDM oturum yöneticisi ile otomatik giriş yapılandırılabilir ve kullanıcı sisteme hızlıca erişebilir. Masaüstü etkileri (kompozitör) varsayılan olarak devre dışı bırakılmıştır, bu sayede eski ekran kartlarında sistem daha hızlı yanıt verir.

GNOME (İsteğe Bağlı)
Kullanıcılar isteğe bağlı olarak GNOME masaüstü ortamını da yükleyebilir veya kurulum sırasında seçebilir. GNOME, sade ve modern bir arayüz sağlar. GNOME Shell ile düzenli bir iş akışı sunulur ve Uzantılar (Extensions) aracılığıyla işlevsellik genişletilebilir. GNOME seçimi, minimalist bir masaüstü tercih eden kullanıcılar için idealdir. Her iki masaüstü ortamı da Türkçe dil desteğiyle tamamen kullanılabilir.


Sistem Kurtarma ve Güvenlik
Torlis OS'nin en güçlü yanlarından biri, sistem bozulması durumunda kullanıcıya sunduğu kurtarma araçlarıdır. Kernel panik ekranı, sistem dosyası bozulduğunda veya çekirdek hatası verdiğinde RAM üzerinde çalışan bir arayüzle kullanıcıyı bilgilendirir. Kullanıcı bu ekrandan sistemi yeniden başlatabilir, kurtarma kabuğuna geçebilir veya GRUB menüsünden eski bir çekirdeği seçebilir.

Kurtarma Menüsü ise fsck dosya sistemi denetimi, bozuk paket onarımı (dpkg ve apt ile), GRUB onarımı, initramfs yeniden oluşturma, kullanıcı verileri yedekleme ve geri yükleme, kullanıcı şifre sıfırlama, başarısız servisleri temizleme, ağ servisini yeniden başlatma ve root komut istemi gibi işlemleri tek bir masaüstü uygulaması üzerinden sunar.

Güvenlik方面da UFW güvenlik duvarı varsayılan olarak yapılandırılmış durumdadır. MELES Browser adlı gizlilik odaklı web tarayıcısı, reklam engelleyici ve Tor modu desteğiyle kullanıcının internet gizliliğini korumayı amaçlamaktadır.

Performans Optimizasyonu ve Düşük Kaynak Tüketimi
Torlis OS, sistem kaynaklarının verimli kullanılmasına yönelik birçok optimizasyon içerir. zRAM ile sıkıştırılmış bellek takası kullanılarak fiziksel RAM verimli yönetilir. Swappiness değeri düşük tutularak diske yazma işlemleri azaltılır. CPU governor "performance" modunda çalıştırılarak işlemci maksimum performansta tutulur. Ağ에서는 BBR köşüntü kontrol algoritması kullanılarak internet bağlantısı daha hızlı ve kararlı hale getirilir. Disk I/O zamanlayıcıları ise donanım türüne göre optimize edilmiştir: NVMe disklerde "none", SSD'lerde "mq-deadline", HDD'lerde ise "bfq" zamanlayıcıları kullanılır.

Sistem boşta iken RAM tüketimi 700 MB ile 1 GB arasında tutulmuştur. Bu, özellikle eski bilgisayarlara ve sanal makinelere oldukça uygun bir değerdir. earlyoom servisi ise RAM'in tamamen bitmesi durumunda en çok kaynak tüketen işlemi kapatarak sistemin donmasını önler.

<img width="1916" height="1011" alt="Ekran görüntüsü 2026-12-07 175728" src="https://github.com/user-attachments/assets/c1bd0e61-2c3c-4160-b485-83e2eb2f68dd" />        <img width="1919" height="1017" alt="Ekran görüntüsü 2026-11-07 122345" src="https://github.com/user-attachments/assets/bcbafa6c-84ac-4c24-979b-9f5dce73738c" />

Yazılım ve Uygulama Desteği
Sistem, ofis yazılımları (LibreOffice), internet tarayıcıları (Firefox, Chromium), medya oynatıcıları (VLC, OBS Studio), görüntü düzenleme araçları (GIMP), geliştirici araçları (Visual Studio Code, Git, Python) ve güvenlik araçları (Nmap, Wireshark) gibi geniş bir yazılım yelpazesini destekler. Kurulum sırasında kullanıcı hangi grupların yükleneceği konusunda seçim yapabilir. Ayrıca oyun kullanıcıları için Steam, Lutris, Wine, DXVK, GameMode ve MangoHud gibi araçlar kolayca yüklenebilmektedir.

<img width="1919" height="1001" alt="Ekran görüntüsü 2026-12-07 175329" src="https://github.com/user-attachments/assets/46f35193-0713-4cec-b19a-e7eb09c2c960" />

Diğer İşletim Sistemleriyle Karşılaştırma
Aşağıdaki tabloda Torlis OS, bazı popüler işletim sistemleri ile karşılaştırılmıştır:



Teknik Mimarisi
Torlis OS, x86_64 (amd64) mimarisi için derlenmiş olup, APT paket yöneticisiyle dpkg tabanlı paketleri kullanır. Sabit diske kurulumu Calamares kurulum sihirbazı ile gerçekleştirilir. Sistem, canlı ortamdan doğrudan diske kopyalanabilen bir squashfs dosya sistemi kullanır.

Önyükleme aşamasında GRUB 2 kullanılır. UEFI sistemlerde shim ile Secure Boot desteği sağlanır, BIOS sistemler ise i386-pc GRUB modülüyle önyükleme yapılır. Çekirdek panik durumlarında initramfs üzerinde çalışan özel bir hata ekranı devreye girer ve kullanıcıya kurtarma seçenekleri sunar.

Sistem hafızasında zRAM kullanılarak sıkıştırılmış bellek takası oluşturulur. Bu sayede fiziksel RAM belli bir oranda sanal olarak genişletilmiş olur ve yoğun işlem yüklerinde sistem donma riski azaltılır. earlyoom servisi ise RAM'in tamamen bitmesi durumunda en çok kaynak tüketen işlemi kapatarak sistemin kiletlenmesini önler.


<img width="1913" height="978" alt="Ekran görüntüsü 2026-12-07 175227" src="https://github.com/user-attachments/assets/fa465d60-2d72-48f9-8939-3694846b63e1" />         <img width="1915" height="1006" alt="Ekran görüntüsü 2026-11-28 201140" src="https://github.com/user-attachments/assets/28de4404-46c6-4ce4-84aa-e37c7bcbc65c" />

Oyun ve Çoklu Ortim Desteği
Torlis OS, oyun kullanıcılarına özel bir yer ayırmaktadır. Steam, Lutris ve Heroic Games Launcher gibi oyun platformları kolayca yüklenebilmektedir. Wine ve DXVK sayesinde Windows oyunları ve uygulamaları Linux üzerinde çalıştırılabilir. GameMode, oyun açıldığında sistem kaynaklarını oyun için optimize ederken, MangoHud ekran üstünde FPS ve sıcaklık bilgilerini gösterir. Bu özellikler, Torlis OS'nin sadece masaüstü kullanımı için değil, aynı zamanda oyun platformu olarak da kullanılabilir olmasını sağlar.

sürüm  torlis os 1.3-kde-plasma  https://huggingface.co/datasets/qwer324567/torlis-os/resolve/main/torlis%20os%201.3%20kde-plasma.iso?download=true


sürüm  torlis os 1.2-kde-plasma  linki https://huggingface.co/datasets/qwer324567/torlis-os/resolve/main/torlis-os%201.2-kde-plasma.iso?download=true

sürüm torlis os 1.1-kde-plasma   https://huggingface.co/datasets/qwer324567/torlis-os/resolve/main/torlis%20os%201.1%20kde-plasma.iso?download=true

| Uygulama / Komut | Amaç ve Özellikler |
| --- | --- |
| MELES Browser 4.0 (`meles-browser`) | PyQt5 WebEngine tabanlı, gizlilik odaklı web tarayıcısı. Dahili reklam/izleyici engelleyici (`DNT`, `Sec-GPC`, özel `blocklist.txt`), otomatik HTTPS yükseltme, gizli pencere ve tek tıkla Tor (`--tor`) yönlendirmesi içerir. |
| Torlis Telefon Bağlantısı (`torlis-phone-connect`) | Telefon ile bilgisayar arasında köprü kuran özel Python/Tkinter uygulaması. Wi-Fi (KDE Connect) ve USB Android (ADB) üzerinden çalışır; `qrencode` ile QR eşleştirme, gelen arama/bildirim takibi, doğrudan SMS gönderme, pano paylaşımı, dosya aktarımı ve USB üzerinden ekran görüntüsü alma sunar. |
| Torlis Güncelleme & Paket Merkezi (`torlis-updater`) | Kullanıcıların arama çubuğundan `apt-cache` ile istedikleri Debian paketini arayıp tek tıkla kurabilmesini/kaldırabilmesini sağlar. Alt bölümdeki Sistemi Güncelle düğmesi doğrudan `deb.debian.org` ve `security.debian.org` resmi depolarından sistem ve güvenlik yamalarını indirir. |
| Torlis Karşılama Ekranı (`torlis-hosgeldin`) | Canlı oturumda kullanıcıyı karşılar; işletim sisteminin amacını, kurulu bileşenleri ve hızlı araç kısayollarını tek ekranda sunar. |
| Uygulama Mağazası & Flatpak Kurucu (`torlis-store`, `torlis-flatpak-setup`) | Sistem paketleri için KDE Discover'ı açar; oyun ve medya dünyası için Flathub üzerinden Heroic Games Launcher, Bottles, ProtonUp-Qt, Discord, Spotify, OBS Studio, Flatseal, VS Code kurulumunu kolaylaştırır. |

<img width="1918" height="1012" alt="Ekran görüntüsü 2026-12-07 175500" src="https://github.com/user-attachments/assets/ff96ae69-2846-4ba2-9fc4-430bf04c024f" />


| Uygulama / Komut | Amaç ve Özellikler |
| --- | --- |
| Torlis Araç Kutusu (`torlis-tools`) | MX Linux araçlarına benzer şekilde tüm Torlis ve sistem yardımcılarını (sürücü, kurtarma, disk, ağ, oyun modu, temizlik, izleme) 25 düğmeli tek bir panelde toplar. |
| Sürücü Yöneticisi (`torlis-driver-manager`) | NVIDIA (DKMS + 32-bit Vulkan + PAT desteği), AMD ve Intel ekran kartı sürücülerini canlı günlük çıktısıyla tek tıkla kurar, onarır veya `nouveau` sürücüsüne geri döner. |
| Gelişmiş Ayarlar & Hızlı DNS (`torlis-advanced-settings`, `torlis-dns`) | Güç profilleri (`performance` / `balanced` / `power-saver`), oyun modu, `vm.swappiness`, SSD TRIM, tek tıkla Cloudflare / AdGuard / Quad9 DNS, CPU `mitigations` aç/kapa, UFW güvenlik duvarı ve KDE Plasma tema/animasyon ayarlarını yönetir. |
| Önyükleme Yöneticisi (`torlis-boot-manager`) | `efibootmgr` ile UEFI önyükleme sırasını düzenler, Secure Boot durumunu gösterir ve `torlis-grub-edit` aracılığıyla GRUB bekleme süresi, varsayılan giriş ve tema ayarlarını değiştirir. |
| Sistem Temizleyici (`torlis-cleaner`) | APT paket önbelleğini, eski `journalctl` günlüklerini, `/tmp` artıklarını ve kullanıcı küçük resim önbelleğini güvenle temizler. |
| Donanım & İzleme Araçları (`torlis-hw-report`, `btop`, `nvtop`, `Conky`) | Masaüstüne tam donanım ve `dmesg` hata raporu (`torlis-donanim-raporu.txt`) üretir; CPU/RAM/GPU kullanımını canlı izler. |


| Bileşen | Amaç ve Özellikler |
| --- | --- |
| Torlis Kurulum Özelleştirici (`torlis-installer` + `torliscustomize`) | Calamares başlamadan önce açılan 3 sekmeli ve tikli (`[✓]`) sihirbazdır. Kullanıcıya Yazılım & Uygulamalar, Oyun & Entegrasyonları ve Torlis GPU/CPU/RAM Optimizasyonu bölümlerinde tam kontrol verir; tiksiz bırakılan uygulamaları kurulum sırasında hedef diskten temizler. |
| Mavi Kurulum Oturumu (`torlis-installer-session`, `torlis-boot-mode`) | ISO'dan Kurulum seçildiğinde ağır masaüstü servislerini yüklemeden doğrudan şık mavi arka planda kurulum sihirbazını açar; istenirse üst çubuktan (`torlis-installer-bar`) tek tıkla tam KDE Plasma canlı masaüstüne geçilebilir. |


| Uygulama / Komut | Amaç ve Özellikler |
| --- | --- |
| Veri & Sistem Kurtarma Merkezi (`torlis-recovery`) | Sistem dosyaları veya önyükleme bozulduğunda bozuk disk bölümünü bağlayıp `/home/*` kullanıcı verilerini (Masaüstü, Belgeler, İndirilenler, Resimler vb.) `rsync` ile USB/harici diske kurtarır. Ayrıca bozuk sistem üzerinde `chroot` ile `dpkg --verify`, `fsck`, GRUB/UEFI onarımı, `initramfs` yenileme ve parola sıfırlama yapar. |
| Konsol Kurtarma Menüsü (`torlis-recovery-cli`) | `rescue.target` veya `emergency.target` modunda root hesabı kilitli olsa bile kilitlenmeden çalışan Türkçe terminal kurtarma menüsüdür. |
| Acil Kurtarma Komutu (`torlis-panic`) | Masaüstünden çalıştırıldığında `torlis-recovery` arayüzünü, grafik ortam yoksa Torlis Kernel Panic bilgi ekranının ardından `torlis-recovery-cli` menüsünü açar. |
| Onarım Merkezi (`torlis-repair`) | Yarım kalmış APT işlemlerini düzeltme, NVIDIA DKMS yeniden derleme, NetworkManager/PipeWire servislerini yeniden başlatma ve KDE masaüstü düzenini sıfırlama işlemlerini sunar. |

<img width="1919" height="1008" alt="Ekran görüntüsü 2026-11-07 121049" src="https://github.com/user-attachments/assets/059ab10d-8d87-479a-8d6a-616643284cb8" />



| Dosya / Dizin Yolu | Görevi ve Açıklaması |
| --- | --- |
| `/usr/bin/torlis-hosgeldin` | İlk açılış Karşılama Merkezi (Tkinter). |
| `/usr/bin/torlis-tools` | Torlis Araç Kutusu (MX Tools tarzı 25 araçlık merkez). |
| `/usr/bin/torlis-updater` | Güncelleme & Paket Merkezi (APT arama çubuğu + Debian resmi güncelleme). |
| `/usr/bin/torlis-phone-connect` | Torlis Telefon Bağlantısı (Wi-Fi KDE Connect + USB ADB + QR). |
| `/usr/bin/torlis-driver-manager` | Ekran Kartı Sürücü Yöneticisi (NVIDIA DKMS / AMD / Intel). |
| `/usr/bin/torlis-advanced-settings` | Gelişmiş Ayarlar (Güç, DNS, CPU Mitigations, UFW, Tema). |
| `/usr/bin/torlis-boot-manager` | UEFI & GRUB Önyükleme Yöneticisi. |
| `/usr/bin/torlis-cleaner` | Sistem Temizleyici (APT, journalctl, `/tmp`, küçük resim önbelleği). |
| `/usr/bin/torlis-repair` | Onarım Merkezi (Tek tıkla servis, DKMS, initramfs, ağ/ses onarımı). |
| `/usr/bin/torlis-recovery` | Veri & Sistem Kurtarma Merkezi (GUI dosya kurtarma + `chroot` onarım). |
| `/usr/bin/torlis-recovery-cli` | TTY Konsol Kurtarma Menüsü (`rescue` / `emergency` modları için). |
| `/usr/bin/torlis-panic` | Acil kurtarma tetikleyicisi (GUI veya TTY kurtarma menüsüne gider). |
| `/usr/bin/torlis-panic-preview` | Torlis Kernel Panic ekranı önizleme aracı. |
| `/usr/bin/torlis-installer` | 3 sekmeli tikli (Yazılım / Oyun / Optimizasyon) kurulum seçici + Calamares. |
| `/usr/bin/torlis-installer-session` | Mavi Kurulum Oturumu yöneticisi (Openbox + Calamares). |
| `/usr/bin/torlis-recovery-session` | Canlı ISO Kurtarma Oturumu yöneticisi. |
| `/usr/bin/torlis-game-boost` | CPU/GPU oyun performans modu aç/kapa aracı. |
| `/usr/bin/torlis-flatpak-setup` | Flathub önerilen uygulama kurucusu (Heroic, Bottles, Discord vb.). |
| `/usr/bin/torlis-dns` | Tek tıkla DNS değiştirici (Cloudflare, AdGuard, Quad9, Otomatik). |
| `/usr/bin/torlis-hw-report` | Masaüstüne ayrıntılı donanım ve `dmesg` raporu oluşturucu. |
| `/usr/bin/torlis-wallpaper` | KDE Plasma duvar kağıdı seçici. |
| `/usr/bin/torlis-store` | KDE Discover uygulama mağazası başlatıcısı. |
| `/usr/bin/torlis-notify` | Masaüstü bildirim gönderici. |
| `/usr/bin/torlis-usb-listener` | USB tak/çıkar ses ve bildirim dinleyicisi. |
| `/usr/bin/torlis-fix-bootlabel` | Kurulum sonrası UEFI girdisini `Torlis OS` olarak düzenler. |
| `/usr/bin/meles-browser` | MELES Browser 4.0 (gizlilik, reklam engelleyici, Tor modlu tarayıcı). |
| `/usr/lib/torlis/torlis-boot-mode` | Live açılışta Kurulum / Kurtarma / KDE Plasma oturum seçici. |
| `/usr/lib/torlis/torlis-grub-edit` | `/etc/default/grub` güvenli düzenleyicisi. |
| `/usr/lib/torlis/torlis-installer-bar` | Kurulum/kurtarma oturumu üst kontrol çubuğu. |
| `/usr/lib/x86_64-linux-gnu/calamares/modules/torliscustomize/` | Calamares özel Python modülü (tikli yazılım/oyun/optimizasyon uygular). |
| `/usr/share/backgrounds/torlis/` | 8 özel tasarım duvar kağıdı + mavi kurulum arka planı. |
| `/usr/share/plymouth/themes/torlis-boot/` | `Torlis Minimal Dark` (CachyOS tarzı saf siyah açılış teması). |
| `/usr/share/pixmaps/torlis-logo.png` | Torlis OS resmi logosu. |
| `/usr/share/xsessions/` | `torlis-installer.desktop` & `torlis-recovery.desktop` oturum tanımları. |
| `/boot/grub/themes/torlis/` | UEFI/BIOS Boot Menu görünümlü GRUB teması (9-patch çerçeve). |
| `/etc/calamares/` | Calamares markalama (`stylesheet.qss`, `show.qml`) ve modül ayarları. |
| `/etc/sysctl.d/99-cachyos-torlis-performance.conf` | RAM, CPU zamanlayıcı ve TCP BBR ağ optimizasyonları. |
| `/etc/environment.d/90-torlis-gaming.conf` | NVIDIA/AMD/Intel GPU shader önbelleği, RADV GPL, Wine ESYNC/FSYNC. |
| `/etc/default/grub.d/99-torlis.cfg` | Kurulum sonrası GRUB Boot Menu temasını koruyan yapılandırma. |
| `/etc/grub.d/45_torlis_bootmenu` | Kurulu GRUB ekranına Kurtarma, UEFI Ayarları, Yeniden Başlat ekler. |
| `/etc/initramfs-tools/scripts/panic/torlis-panic` | Başlatma hatası / Kernel Panic bilgilendirme betiği. |
| `/etc/systemd/system/cachyos-cpu-governor.service` | Açılışta CPU Governor ve P-State EPP performans ayarı. |
| `/etc/systemd/system/torlis-boot-mode.service` | Canlı ISO açılış modu yönlendiricisi. |
| `/etc/systemd/system/torlis-nvidia-dkms.service` | Çekirdek güncellemesinde NVIDIA DKMS modülü güvenlik kontrolü. |

| Uygulama / Komut | Amaç ve Özellikler |
| --- | --- |
| Veri & Sistem Kurtarma Merkezi (`torlis-recovery`) | Sistem dosyaları veya önyükleme bozulduğunda bozuk disk bölümünü bağlayıp `/home/*` kullanıcı verilerini (Masaüstü, Belgeler, İndirilenler, Resimler vb.) `rsync` ile USB/harici diske kurtarır. Ayrıca bozuk sistem üzerinde `chroot` ile `dpkg --verify`, `fsck`, GRUB/UEFI onarımı, `initramfs` yenileme ve parola sıfırlama yapar. |
| Konsol Kurtarma Menüsü (`torlis-recovery-cli`) | `rescue.target` veya `emergency.target` modunda root hesabı kilitli olsa bile kilitlenmeden çalışan Türkçe terminal kurtarma menüsüdür. |
| Acil Kurtarma Komutu (`torlis-panic`) | Masaüstünden çalıştırıldığında `torlis-recovery` arayüzünü, grafik ortam yoksa Torlis Kernel Panic bilgi ekranının ardından `torlis-recovery-cli` menüsünü açar. |
| Onarım Merkezi (`torlis-repair`) | Yarım kalmış APT işlemlerini düzeltme, NVIDIA DKMS yeniden derleme, NetworkManager/PipeWire servislerini yeniden başlatma ve KDE masaüstü düzenini sıfırlama işlemlerini sunar. |

Torlis OS 1.3 XFCE

Torlis OS 1.3 XFCE, Debian 12 (Bookworm) tabanı üzerine geliştirilmiş; düşük bellek tüketimi (~580 MB RAM), yüksek sistem tepkiselliği ve tam kullanıcı kontrolü hedefleyen bir masaüstü Linux dağıtımıdır. Gereksiz arka plan servislerinden arındırılmış yapısı sayesinde hem eski donanımlarda hem de güncel sistemlerde akıcı bir deneyim sunar.
<img width="1917" height="1004" alt="Ekran görüntüsü 2026-12-26 003938" src="https://github.com/user-attachments/assets/b8eb2c4d-4bcd-4375-a9dc-481f8fcdac8c" />


Masaüstü ve Görünüm (XFCE)
Tema ve Simgeler: Arc-Dark pencere/sistem teması ve Papirus-Dark simge paketiyle tutarlı koyu arayüz.
Panel ve Menü: Alt kısımda özelleştirilmiş koyu alt panel ve Torlis logolu Whisker Menu uygulama başlatıcısı.
Pencere ve Terminal: Ekran kenarına sürükleyerek pencere bölme (Aero Snap), pencere gölgeleri ve özelleştirilmiş saydam koyu Torlis Terminal (Ctrl + Alt + T).
Oturum Yöneticisi: LightDM (lightdm-gtk-greeter) ile hızlı oturum açılışı.
Duvar Kağıtları: 8 adet özel tasarım duvar kağıdı ve dahili duvar kağıdı seçici.


Kurulum ve Kurtarma Altyapısı
Doğrudan Boot Kurulumu: GRUB önyükleme menüsünden doğrudan grafiksel kurulum sihirbazını (PyQt5) başlatabilir veya tek tıkla canlı masaüstüne geçebilirsiniz.
C++/Qt5 Kurtarma Menüsü (F5): Açılışta GRUB menüsünden F5 tuşuyla doğrudan girilebilen yerel C++/Qt5 kurtarma ortamı. Paket onarımı, initramfs yenileme, GRUB yeniden kurulumu, kullanıcı verisi yedekleme, SMART disk sağlığı kontrolü ve dahili Root Terminal erişimi sunar.
Siyah Hata Ekranı: Kritik sistem hatalarında kullanıcıyı doğrudan kurtarma ortamına yönlendiren siyah hata ekranı.
Açılış Ekranı: Siyah zemin üzerinde altıgen T logolu Plymouth açılış animasyonu.
<img width="1919" height="1032" alt="Ekran görüntüsü 2026-12-26 162535" src="https://github.com/user-<img width="1915" height="1009" alt="Ekran görüntüsü 2026-12-26 162556" src="https://github.com/user-attachments/assets/900cfdd6-9b22-4f25-abf4-7edf0dde754d" />
attachments/assets/48e65203-77ca-4bd8-bab8-d5906a3f77c7" /><img width="1919" height="1032" alt="Ekran görüntüsü 2026-12-26 162535" src="https://github.com/user-attachments/assets/57020ea5-c53b-4d72-9bc4-5bf1fc700aa8" />


Performans Optimizasyonları
Bellek ve Takas: zstd sıkıştırmalı zram (%75), düşük vm.swappiness=10 ayarı ve earlyoom bellek koruma servisi.
İşlemci ve Disk: cpu-performance.service (Performance CPU Governor), NVMe/SSD/HDD için özel I/O zamanlayıcı kuralları (60-torlis-ioschedulers.rules) ve zstd sıkıştırmalı initramfs.
Ağ ve Süreç Yönetimi: BBR ağ tıkanıklık kontrolü ve ön plandaki masaüstü/ses süreçlerine öncelik veren torlis-auto-nice.service.
Torlis Performans Merkezi (torlis-perf-center): Canlı RAM/CPU/BBR takibi, tek tıkla güç profili değiştirme, RAM önbelleği temizleme ve XFCE efektlerini açıp kapatma aracı.

Güncelleme Sistemi (GitHub Entegrasyonu)
Torlis Güncelleme Merkezi (torlis-updater): Güncellemeleri doğrudan https://github.com/kaankabakci334-coder/torlis-os deposundan ve Debian 12 resmi depolarından alır.
Nasıl Çalışır? Depodaki version.txt dosyasından güncel sürümü okur; packages.txt içinde listelenen .deb paketlerini (torlis-xfce-mod_1.4_all.deb, torlis-test-merkezi_1.0_all.deb vb.) otomatik olarak indirip dpkg ile kurar ve varsa update.sh betiğini uygular.
Akıllı Bildirim İzleyici (torlis-watchdog-notify): GitHub'da yeni sürüm yayınlandığında, disk doluluğu %85/%95 seviyesine ulaştığında, RAM %90'ı veya işlemci sıcaklığı 85°C'yi geçtiğinde masaüstüne bildirim gönderir.

Dahili Araçlar ve Oyun Desteği
Torlis Linux Komutları Akademisi (torlis-linux-ogren): 13 kategori ve 70+ komut ile sıfırdan ileri seviyeye uygulamalı Linux komut rehberi.
Oyun ve Sürücüler: Dahili NVIDIA (DKMS) kurulumu ve Sürücü Yöneticisi, AMD/Intel Mesa Vulkan sürücüleri, GameMode, MangoHud (Shift + F12), Wine/DXVK, Steam ve Lutris uyumluluğu.
Diğer Araçlar: MELES Browser 4.0 (gizlilik odaklı tarayıcı), Torlis Telefon Bağlantısı (Wi-Fi KDE Connect + USB ADB), Torlis Araç Kutusu ve Torlis Sistem Test Merkezi.




destek 
Discord Sunucusu: https://discord.gg/rHcmN6AYK




