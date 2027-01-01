# Adaptive DNS — proje kuralları
Windows'un DNS kuralını (NRPT) bulunulan ağa göre uyarlayan, bağımlılıksız PowerShell aracı.

## Önce oku
1. `HANDOFF.md` — son durum, sıradaki adımlar, "Dokunma" listesi
2. `docs/requirements.md` — davranış şartları
3. `docs/decisions/ADR-0001-project-kickoff.md` — tasarım gerekçesi

## Modül kuralları
@docs/rules/powershell.md

## Proje özel
- Doküman Türkçe, kod ve kod yorumu İngilizce. Conventional Commits; dal → PR → squash merge.
- Sabitlenmiş ağda kural doğruysa hiçbir şey yazılmaz. Bu şartı bozan değişiklik kabul edilmez.
- NRPT kuralını yalnız zamanlanmış görev yazar (kurulumdaki devralma ve kaldırma hariç).
- Görev SYSTEM olarak çalışır: betik, yapılandırma ve durum dosyası `Program Files` dışına taşınmaz.
- Gerçek ağ bilgisi (SSID, MAC, ağ kimliği, tailnet adı) depoya girmez.

## Değişirse ne etkilenir
| Değişen | Birlikte güncelle |
|---|---|
| `README.md` | `README.tr.md` |
| Karar mantığı (`Invoke-Pass`, `Select-RuleServer`) | `software/tests/run-tests.ps1`, `docs/requirements.md`, README davranış tablosu |
| Kurulan dosya veya görev | `install.ps1`, `uninstall.ps1`, `.github/workflows/ci.yml` |

## Oturum sonu
`HANDOFF.md`'yi güncelle, devlog'a ekle. Eksik bilgiyi varsayma, sor.
