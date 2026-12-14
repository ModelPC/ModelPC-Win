# wow64cpu.dll (Wine 11.0) geçiş denetimi. Adresler RVA; CAVE ekin başladığı RVA.
.macro JMP32 target            # E9 rel32: iki kipte de aynı çözülür
  .byte 0xe9
  .long \target - (CAVE + (. - start) + 4)
.endm
.text
start:
# --- 32 -> 64: sistem çağrısı girişi (0x1110 buraya atlar) ---
in1:
  .byte 0x48,0xba,0,0,0,0,0x40,0xeb,(fix1 - (in1 + 9)),0x90   # 64: mov rdx,imm64 | 32: dec eax; mov edx,0; inc eax; jmp fix1
.code64
  xchgq %rsp,%r14
  movl %edi,0x9c(%r13)
  JMP32 0x111a
.code32
fix1:                           # hâlâ 32 bit kipindeyiz: uzak dönüşle yeniden dene
  call 1f
1: popl %edx
  addl $(in1 - 1b),%edx
  pushl $0x2b
  pushl %edx
  lretl
# --- 32 -> 64: unix çağrısı girişi (0x1214 buraya atlar) ---
in2:
  .byte 0x48,0xba,0,0,0,0,0x40,0xeb,(fix2 - (in2 + 9)),0x90
.code64
  xchgq %rsp,%r14
  movl %edi,0x9c(%r13)
  JMP32 0x121e
.code32
fix2:
  call 1f
1: popl %edx
  addl $(in2 - 1b),%edx
  pushl $0x2b
  pushl %edx
  lretl
# --- 64 -> 32: dönüş (0x1191 ve 0x127a buraya atlar) ---
.code64
out:
  movl 0xb8(%r13),%edx
  movl 0xc4(%r13),%r14d
  movl %edx,-4(%r14)            # dönüş adresi, programın yığınındaki eski yerine
  leaq land(%rip),%rdx
  movl %edx,(%rsp)
  movl 0xbc(%r13),%edx
  movl %edx,4(%rsp)
  xchgq %rsp,%r14
again:
  ljmpl *(%r14)
land:
  .byte 0x48,0xba,0,0,0,0,0x40,0xeb,(ok32 - (land + 9)),0x90
  jmp again                     # hâlâ 64 bit kipindeyiz: yeniden dene
.code32
ok32:
  leal -4(%esp),%esp
  ret
end:
