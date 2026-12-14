# Düzeltilmiş MoltenVK

`ModelPC Win/Resources/MoltenVK-x86_64.bin`, [MoltenVK](https://github.com/KhronosGroup/MoltenVK) kaynak kodunun
`5189f8de86ec365860f63bf1da736815cfaea5cd` sürümünden değiştirilmeden derlenmiştir (Apache 2.0).

Wine 11.0 ile gelen MoltenVK 1.4.1, boş tanımlayıcı kümesi bağlanınca `bindDescriptorSets` içinde çöker; Counter-Strike 2 takım
seçimi ekranında kapanır. Hata MoltenVK'de düzeltildi ([#2828](https://github.com/KhronosGroup/MoltenVK/issues/2828)), ancak
düzeltmeyi içeren bir sürüm henüz yayımlanmadı. Yayımlanıp Wine yapısına girince bu dosya kaldırılabilir.

Yeniden derlemek için:

```bash
git clone https://github.com/KhronosGroup/MoltenVK.git && cd MoltenVK
git checkout 5189f8de86ec365860f63bf1da736815cfaea5cd
./fetchDependencies --macos
xcodebuild build -project MoltenVKPackaging.xcodeproj -scheme "MoltenVK Package (macOS only)" \
  -destination "generic/platform=macOS" ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO
```
