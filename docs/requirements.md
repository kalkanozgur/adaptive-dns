# Gereksinimler

## Amaç
Bozuk bir DNS sunucusu yüzünden Windows'un sorgularda takılmasını her ağda kendiliğinden önlemek.

## Fonksiyonel gereksinimler
| # | Şart |
|---|---|
| F1 | Sabitlenmiş ağda kural doğruysa yazma ve önbellek temizleme yok |
| F2 | Sabitlenmiş ağda paket kaybı, geçici hata ve kopma kuralı düşürmez; yalnız üç turda hiç yanıt gelmezse askıya alınır |
| F3 | Farklı ağda eski kural, ölçümden önce kaldırılır |
| F4 | Kural yalnız o ağın verdiği sağlam sunucuları içerir; herkese açık DNS'e geçilmez |
| F5 | Ölçüm sırasında ağ değişirse sonuç uygulanmaz |
| F6 | Yabancı NRPT kuralları değişmez; VPN veya yabancı `.` kuralı varsa araç çekilir |
| F7 | Kaldırma görev, kural ve dosya bırakmaz |
| F8 | Rotası başka bağdaştırıcıdan (VPN) geçen sunucu, sabitlenmiş olsa da kurala girmez; rota düzelince kural geri gelir |

## Ölçüm eşikleri
Sunucu başına 2 × 12 UDP sorgusu, 100 ms aralık, 1 s zaman aşımı. Her sorgu ayrı kaynak porttan çıkar: kayıp porta bağlı olabilir. Ağın ilk sekiz sunucusu ölçülür; daha uzun liste görevin 5 dakikasını aşabilir.

| Sonuç | Ölçüt |
|---|---|
| Good | yanıt ≥ %91 ve medyan ≤ 500 ms |
| Bad | yanıt ≤ %85 veya medyan > 500 ms |
| Unsure | arası; mevcut durum korunur |

NOERROR ve NXDOMAIN yanıt sayılır; SERVFAIL ve REFUSED sayılmaz. F2'deki "hiç yanıt" ölçütünde her yanıt sayılır: internet kesikken modem SERVFAIL döner, kural kalır.

## Kabul kriterleri
- Testler Windows PowerShell 5.1 ve PowerShell 7'de geçer.
- CI'da kurulum, görev ve kaldırma hatasız tamamlanır.
- Sabitlenmiş ağda kurulum öncesi ve sonrası indirme hızı eşdeğerdir, sıfıra düşüş yoktur.
