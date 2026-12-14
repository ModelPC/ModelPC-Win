# 32 bit programların Rosetta altında çökmesi

**Belirti:** 32 bit oyunlar (ör. Left 4 Dead 2) açıldıktan sonra ilk 5–25 saniyede rastgele çöker:
`Unhandled page fault on read access to 00004DC9 at address 7BE0123D` veya `call_seh_handlers invalid frame`.

**Neden:** Her iki çökme de Wine'ın `wow64cpu.dll` kitaplığında, 32 ↔ 64 bit geçişinde olur. `movl 0x4dc9(%rip),%edx` komutu
32 bit kipinde `movl 0x4dc9,%edx` diye çalışır; yani uzak atlama (`ljmp`) hedefe gitmiş ama işlemci kipi değişmemiştir.
Yalnızca Rosetta 2'de görülür.

**Çözüm:** `gecis-denetimi.s`. Geçişin hedefine, iki kipte farklı çözülen bir bayt dizisi konur:

    48 BA 00 00 00 00 40 EB xx 90
    64 bit: mov rdx, imm64                              → devam
    32 bit: dec eax / mov edx,0 / inc eax / jmp short   → geçişi yinele

Yama dosya olarak dağıtılmaz; `Wow64Patch.swift`, kullanıcının Wine kurulumundaki özgün dosyayı SHA-256 ile doğrulayıp değiştirir.
Özgün dosya `wow64cpu.dll.orijinal` adıyla saklanır.

**Ölçüm** (Apple M2, macOS 26.6, Wine 11.0): yamasız 12 açılışta 4, yamalı 29 açılışta 0 çökme.

Derlemek için:

    clang -target x86_64-pc-linux-gnu -c -Wa,-defsym,CAVE=0x1a00 gecis-denetimi.s

`wow64cpu.dll`, Wine projesinin parçasıdır (LGPL 2.1+); bu klasördeki ek kod da aynı lisansla sunulur.
