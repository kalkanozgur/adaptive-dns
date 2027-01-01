# ADR-0001: Proje başlangıcı
- Tarih: 2027-01-01
- Durum: Kabul

## Bağlam
Modem, DNS için hem IPv4 hem bağlantı-yerel IPv6 adresini veriyordu. IPv6 yolu sorguların yaklaşık üçte birini yanıtsız bıraktı. Windows çözümleyicisi arada 11 s kilitlendi, indirme sıfıra düştü. Bütün adları sağlam IPv4 adresine yönlendiren NRPT kuralı sorunu giderdi, ancak sabit kural başka ağda DNS'i bozar.

## Karar
| Konu | Seçim | Neden |
|---|---|---|
| Yöntem | NRPT `.` kuralı | Bağdaştırıcı ayarlarına dokunmaz, tek adımda geri alınır, daha özel kurallarla (Tailscale) birlikte çalışır |
| Çalışma | SYSTEM zamanlanmış görevi; ağ, uyanma, açılış olayları + 15 dk | Sürekli çalışan servis gerekmez |
| Sunucular | Yalnız ağın verdiği veya kullanıcının sabitlediği | Gizlilik; kurumsal ve karşılama sayfalı ağlarda uyum |
| Ağ kimliği | Ağ geçidi MAC + alt ağ özeti | SSID izni gerektirmez, kablo ve Wi-Fi'da aynı |
| Ev ağı | Sabitleme (pin) | Hız bir ölçümün sonucuna bağlı kalmaz |
| Belirsizlik | Sabitlenmiş ağda kuralı koru, başka yerde kaldır | Güvenli durum Windows'un varsayılanıdır |

## Sonuçlar
- Artı: bağımlılık yok; yabancı kurallar korunur.
- Eksi: ağ değişiminden sonra eski kural birkaç saniye etkin kalabilir.
- Açık risk: harici Hyper-V anahtarı VPN gibi görülür.
