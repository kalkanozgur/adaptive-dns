# HANDOFF — Adaptive DNS
**Güncelleme:** 2027-01-01 · **Güncelleyen:** Claude Code

## Durum
İlk sürüm yazıldı, testler geçiyor ve araç gerçek bir bilgisayarda sabitlenmiş ağla çalışıyor. Ağ değişimi henüz denenmedi.

## Açık sorun / blokaj
- Yok

## Açık sorular
- (yok)

## Yapılacaklar
- (yok)

## Sıradaki adımlar
1. Gerçek ağ değişimini dene: ev → telefon hotspot'u → ev
2. VPN açıkken ve uykudan uyanınca günlüğü kontrol et
3. Sorun yoksa `v0.1.0` etiketi

## Dokunma
- Kendi yorum etiketimizi (`adaptive-dns`) taşımayan NRPT kuralları

## Kritik dosyalar
- `software/src/AdaptiveDns.psm1` — ölçüm, karar ve sistem erişimi
- `software/tests/run-tests.ps1` — testler

## Doğrulama
- `powershell -ExecutionPolicy Bypass -File software\tests\run-tests.ps1`

## Kısıtlar / kararlar
- `docs/requirements.md`, `docs/decisions/ADR-0001-project-kickoff.md`
