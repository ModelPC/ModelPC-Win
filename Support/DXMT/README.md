# DXMT köprüsü

[DXMT](https://github.com/3Shain/dxmt) v0.81, çizim yüzeyini Wine'ın Mac sürücüsündeki (`winemac.so`) işlevlerle oluşturur.
Resmî Wine 11.0 yapısında (`Gcenx/macOS_Wine_builds` 11.0_1) bu işlevler dışarıya kapalıdır; DXMT yüklenir ama
"Failed to create metal view" deyip kapanır.

`kopru.m`, DXMT'nin aradığı `macdrv_functions` tablosunu sağlar ve yüzeyi Wine'ın kendi Objective-C sınıflarıyla oluşturur.
Wine'ın iç yapısına (sınıf adları, `NtUserCallHwndParam` kodları) bağlıdır: Wine sürümü değişince yeniden denenmelidir.
Derlenmiş hali `ModelPC Win/Resources/DXMTKopru-x86_64.bin` dosyasıdır; `DYLD_INSERT_LIBRARIES` ile yüklenir.

```bash
clang -arch x86_64 -mmacosx-version-min=14.0 -Os -fno-objc-arc -fvisibility=hidden -Wno-incompatible-pointer-types \
  -dynamiclib -framework Cocoa -framework Metal -framework QuartzCore -install_name @rpath/modelpc-dxmt.dylib \
  kopru.m -o DXMTKopru-x86_64.bin
strip -x DXMTKopru-x86_64.bin && codesign -s - -f DXMTKopru-x86_64.bin
```

`d3d11-deneme.cpp` bir DirectX 11 çizim testidir (64 bit; `SteamWebHelperWrapper/minilink.py` ile bağlanır):

```bash
clang -target x86_64-pc-windows-msvc -std=c++17 -ffreestanding -fno-stack-protector -mno-stack-arg-probe \
  -fno-exceptions -fno-rtti -O1 -w -c d3d11-deneme.cpp -o deneme.o
python3 ../SteamWebHelperWrapper/minilink.py deneme.o deneme.exe
```

Beklenen: mavi zeminde turuncu üçgen, `kose=ff800000`, `orta=ff007fff`, bütün `hr` değerleri 0. Seçenekler: `-alt` (alt pencere),
`-gec` (sonradan gösterilen pencere), `-menu`, `-boyut`.
