@ Weak import of Wi-Fi Turbo's kernel mailbox (SceWifiTurbo, syscall library) for vhwifi.
@ Same layout as VitaSDK's *_stub_weak.a entries: flags (8 = weak), library NID, function NID.
@ NIDs read from the installed 0.7.2 wifiturbo_kernel.skprx export table (and equal to the
@ upstream wifiturbo_kernel.yml names). Without Wi-Fi Turbo the module still loads and the call
@ returns -1 (vita-elf-create's unresolved stub body: mvn r0, #0; bx lr).
  .section .vitalink.fstubs.SceWifiTurbo,"ax",%progbits
  .align 4
  .global wqUiSubmit
  .type wqUiSubmit, %function
wqUiSubmit:
  .word 0x00000008
  .word 0xDDC3C340
  .word 0x2A3ADF8E
  nop
