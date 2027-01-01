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
- Sabitlenmiş sunucu denetim sırasında yeniden susarsa kuralı kalıcı olarak yerinde kalıyordu
- Yazılamayan günlük dosyası bozuk kuralın kaldırılmasını engelliyordu
- Bir ölçüm turunun bütün sorguları aynı kaynak porttan çıkıyor, porta bağlı kayıpta sonuç tura göre değişiyordu
- Okunamayan `config.json` "sabitleme yok" sayılıyordu; artık kural olduğu gibi kalıyor
- `uninstall.ps1` kurulum klasöründen çalıştırılınca dosyaları silemiyordu
- Yarıda kalan kurulum devralınan kuralı sahipsiz bırakabiliyordu; artık kural geri verilir, görev yeniden açılır ve geçersiz sabitleme dosyalara dokunmadan reddedilir
