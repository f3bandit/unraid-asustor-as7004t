@echo -off
echo AS7004T: starting Unraid from the internal boot drive
if exist fs0:\grub_version then
  fs0:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs1:\grub_version then
  fs1:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs2:\grub_version then
  fs2:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs3:\grub_version then
  fs3:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs4:\grub_version then
  fs4:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs5:\grub_version then
  fs5:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs6:\grub_version then
  fs6:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
if exist fs7:\grub_version then
  fs7:
  cd \EFI\BOOT
  BOOTX64.EFI
endif
echo Unraid boot drive not found on fs0..fs7.
