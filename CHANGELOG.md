# Changelog
Format: Keep a Changelog. Sürümleme: SemVer.

## [Unreleased]
### Eklendi
- Ağ başına DNS ölçümü ve NRPT kuralının uyarlanması
- Ağ sabitleme (pin), durum ve ölçüm komutları
- Kurulum ve kaldırma betikleri, CI
- `check` çıktısında `UsableInRule` sütunu

### Düzeltildi
- VPN aynı alt ağı yönlendirdiğinde kural sorguları ölçülenden başka bir cihaza gidiyordu; böyle sunucular artık kurala girmiyor
