# HANDOFF — Adaptive DNS
**Güncelleme:** 2027-01-01 · **Güncelleyen:** Claude Code

## Durum
İlk sürüm yazıldı; VPN rotası açığı ve denetimde çıkan beş hata düzeltildi. Testler PowerShell 5.1 ve 7'de geçiyor.

## Açık sorun / blokaj
- Windows'un yerleşik VPN'i (L2TP/IKEv2/SSTP) algılanmayabilir, doğrulanmadı: bağlıyken 0.0.0.0/0 rotasının `ifIndex`'i `Get-NetAdapter -IncludeHidden` çıktısında var mı bak (`Get-NetworkContext`)

## Açık sorular
- (yok)

## Yapılacaklar
- Testsiz kalanlar: ölçüm eşikleri, `/1` VPN rotası, `Test-ServerRoute`'un "başka bağdaştırıcı" yanıtı, `Get-OwnRule`'un yabancı kuralı elemesi; CI'da gerçek kural yazıp silme
- `install.ps1`: dosya kopyalamadan önce doğrula, görevi önce devre dışı bırak, devralmayı her hatada geri al
- Ölçülen DNS sunucusu sayısını sınırla; IPv6 sabitlemesini standart biçimde sakla (`2001:db8:0:0::1` her çalışmada yeniden yazılıyor)
- README: `Unsure` sonucu, `-AdoptRuleComment`, komutlarda `-ExecutionPolicy Bypass`

## Sıradaki adımlar
1. Gerçek ağ değişimini dene: ev → telefon hotspot'u → ev
2. Aynı alt ağı yönlendiren VPN ile kurulu aracı dene (yalnız birim testi ve `Test-ServerRoute` denendi)
3. VPN açıkken ve uykudan uyanınca günlüğü kontrol et
4. Sorun yoksa `v0.1.0` etiketi

## Dokunma
- Kendi yorum etiketimizi (`adaptive-dns`) taşımayan NRPT kuralları

## Kritik dosyalar
- `software/src/AdaptiveDns.psm1` — ölçüm, karar ve sistem erişimi
- `software/tests/run-tests.ps1` — testler

## Doğrulama
- `powershell -ExecutionPolicy Bypass -File software\tests\run-tests.ps1`

## Kısıtlar / kararlar
- `docs/requirements.md`, `docs/decisions/ADR-0001-project-kickoff.md`
