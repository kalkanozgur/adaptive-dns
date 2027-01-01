# Adaptive DNS

Windows'ta ad çözümlemeyi her ağda hızlı tutar. Ağın verdiği DNS sunucularından biri düzgün yanıt vermiyorsa Windows bir sorguda yaklaşık 11 saniye takılabilir, indirmeler de onunla birlikte durur. Adaptive DNS bulunduğun ağın sunucularını ölçer ve Windows'un yalnız sağlam olanları kullanmasını sağlar. Ağ değiştirdiğinde yeniden uyarlanır.

English: [README.md](README.md)

| Alan | Değer |
|---|---|
| Durum | Prototip |
| Platform | Windows 10/11, Windows PowerShell 5.1 veya üstü |
| Bağımlılık | Yok |
| Başlangıç | 2027-01-01 |

## Sorunun bu mu?

- Steam veya başka indirmeler tam hız ile sıfır arasında gidip geliyor, ping ise kusursuz.
- Web siteleri bazen ancak 10 saniye kadar sonra açılmaya başlıyor.
- Modem kendini IPv6 DNS sunucusu (`fe80::1`) olarak duyuruyor ve sorguların bir kısmını yanıtsız bırakıyor.

Kurulum yapmadan ve ayar değiştirmeden ölç:

```powershell
powershell -ExecutionPolicy Bypass -File software\src\adaptive-dns.ps1 check
```

Bir sunucu `Bad`, diğeri `Good` çıkıyorsa araç tam bu durum için. Hepsi `Good` ise araca ihtiyacın yok. `Unsure` sınırda bir sonuçtur, mevcut durumu değiştirmez. `UsableInRule: False`, sunucunun kurala giremeyeceğini gösterir: adresi bağlantı-yereldir ya da bir VPN rotası o adresi başka cihaza götürüyordur.

## Kurulum

Depo klasöründe, yönetici PowerShell'inde:

```powershell
powershell -ExecutionPolicy Bypass -File software\scripts\install.ps1
```

Bulunduğun ağı sağlam olduğunu bildiğin bir sunucuya da sabitlemek için:

```powershell
powershell -ExecutionPolicy Bypass -File software\scripts\install.ps1 -PinDnsServer 192.168.1.1
```

Bütün adlar (`.`) için kendi yazdığın bir DNS kuralı varsa kurulum onu yorumundan bulup devralabilir: `-AdoptRuleComment "<yorum>"` ekle. Bundan sonra araç onu değiştirebilir veya kaldırabilir; aracı kaldırınca kural da silinir.

## Ne yapar

| Durum | Davranış |
|---|---|
| Bütün DNS sunucuları sağlam | Kural yok; Windows her zamanki gibi çalışır |
| Bazıları güvenilmez | Adlar yalnız bu ağın sağlam sunucularına sorulur |
| Hiçbiri sağlam değil | Kural yok; kararı Windows verir |
| Sabitlenmiş ağ | Ölçüm beklenmeden senin sunucuların kullanılır. Kural zaten doğruysa hiçbir şey yazılmaz |
| Sabitlenmiş sunucular tamamen suskun | Kural askıya alınır, yanıt gelince geri konur |
| Bağlantı kopuk | Kural kalır; aynı ağa dönünce değişiklik gerekmez |
| Başka ağ | Önce eski kural kaldırılır, sonra ölçülür |
| Varsayılan rota VPN'de veya `.` kuralı başka programın | Kural kaldırılır, araç karışmaz |
| DNS sunucusunun rotası başka bağdaştırıcıda (VPN) | Sabitlenmiş olsa da o sunucu kurala girmez |
| DNS kuralları Grup İlkesi ile yönetiliyor | Kendi kuralımız kaldırılır, kararı ilke verir |

- Yalnız ağının verdiği veya senin sabitlediğin DNS sunucularını kullanır. Seni hiçbir zaman herkese açık bir DNS hizmetine geçirmez.
- Yalnız kendi kuralını veya `-AdoptRuleComment` ile devrettiğin kuralı değiştirir. Tailscale ve diğer programların kuralları olduğu gibi kalır.
- Zamanlanmış görev olarak ağ değişiminde, uyanmada, açılışta ve 15 dakikada bir çalışır. Arada çalışan bir şey yoktur.
- Ölçüm, ağın en çok sekiz sunucusunun her birine 24 küçük sorgu gönderir (sabitlenmiş sunucuya 12–36): yaygın adlar ile `akamaized.net` ve `cloudfront.net` altında rastgele adlar. Telemetri yoktur.
- Ağ, modemin MAC adresi ve alt ağın özetiyle (hash) tanınır. Bu özet yalnız bilgisayarında saklanır.

Hat hızını artırmaz; yanıtsız DNS sorgularının yol açtığı duraklamaları giderir.

## Komutlar

Kurulum yeri: `C:\Program Files\AdaptiveDns`. Windows betikleri varsayılan olarak engeller, bu yüzden şöyle çalıştır:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Program Files\AdaptiveDns\adaptive-dns.ps1" status
```

| Komut | İşlev | Yönetici |
|---|---|---|
| `adaptive-dns.ps1 status` | Geçerli ağ, sabitleme ve kural | Hayır |
| `adaptive-dns.ps1 check` | DNS sunucularını ölçer | Hayır |
| `adaptive-dns.ps1 pin [-DnsServer <ip>]` | Bu ağı sabitler; adres verilmezse sağlam sunucularına | Evet |
| `adaptive-dns.ps1 unpin` | Sabitlemeyi kaldırır | Evet |
| `adaptive-dns.ps1 run` | Hemen uyarlar | Evet |
| `uninstall.ps1` | Görevi, kuralı ve dosyaları kaldırır | Evet |

Sonuç her değiştiğinde aynı klasördeki `adaptive-dns.log` dosyasına yazılır.

## Sınırlar

- Başka ağa geçince eski kural, görev çalışana kadar birkaç saniye etkin kalabilir.
- Kurala bağlantı-yerel (`fe80::`) sunucu yazılamaz. Yalnız böyle bir sunucu sağlamsa kural konmaz.
- Tailscale gibi bir VPN ağınla aynı alt ağı (çoğu zaman `192.168.1.0/24`) yönlendiriyorsa modemin kurala giremez. İki alt ağdan birini değiştir.
- Yeni modem yeni ağ demektir: yeniden sabitle.
- Harici Hyper-V anahtarında varsayılan rota sanal bağdaştırıcıdadır ve VPN gibi değerlendirilir.

## Geliştirme

```powershell
powershell -ExecutionPolicy Bypass -File software\tests\run-tests.ps1
```

Testler modül istemez ve sistem ayarlarına dokunmaz. CI ayrıca aracı temiz bir Windows makinesinde kurar, çalıştırır ve kaldırır. Son durum: `HANDOFF.md`. Kurallar: `AGENTS.md`.

## Lisans

[MIT](LICENSE)
