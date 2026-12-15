# Прошивки для встроенных драйверов (generic linux-firmware)

Эти файлы — обычные публичные бинарники из Debian-пакета `firmware-realtek`
(версия `20250410-2_all`), не per-unit и не из OTA. Они кладутся в initramfs
при сборке ESP, чтобы встроенные драйверы ядра (`rtl8xxxu`, `rtw88_8812au`,
`rtw88_8821au`, `btrtl`) могли поднять USB-донглы Wi‑Fi/Bluetooth без
вендорских out-of-tree модулей.

| Файл | Куда кладётся в initramfs | Драйвер / устройство | Размер | SHA-256 |
| --- | --- | --- | ---: | --- |
| `rtlwifi/rtl8192eu_nic.bin` | `lib/firmware/rtlwifi/` | `rtl8xxxu`, RTL8192EU (`0bda:818b`) | 32 286 | `b15bc955fba2fc3abc093affe62c9f7284a0b84d4f13f8ce55366488dc9aad8b` |
| `rtw88/rtw8812a_fw.bin` | `lib/firmware/rtw88/` | `rtw88_8812au`, Tenda U12 (`2604:0012`) | 27 030 | `abdcca4e8bf76ebfba23d433de310ffefebd0ff9d01990639d4cd9602b32b71a` |
| `rtw88/rtw8821a_fw.bin` | `lib/firmware/rtw88/` | `rtw88_8821au`, комбо (`0bda:0823`) | 31 898 | `4693ece655044d96f81bd3f3e8db14dc352b493219c4fd0a75788a6fbd9eac3c` |
| `rtl_bt/rtl8821a_fw.bin` | `lib/firmware/rtl_bt/` | `btrtl`, BT-часть комбо (`0bda:0823`) | 37 420 | `3ed5077f8f02ff2b06be257691dc72061efac976cd2dc174057833624c820b9d` |
| `rtl_bt/rtl8821a_config.bin` | `lib/firmware/rtl_bt/` | `btrtl`, конфиг BT-части комбо | 10 | `292717b0610ce920f66b734c299d349ea59a4c4400044078d8fc65625f17e382` |

Примечание: в Debian `rtl8821a_config.bin` — символическая ссылка на
`rtl8821c_config.bin` (10 байт); здесь она сохранена как обычный файл с тем же
содержимым.
