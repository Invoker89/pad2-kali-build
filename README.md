# OnePlus Pad 2 (OPD2403 / caihong) — сборка Kali Linux в GitHub Actions

> **Авторство:** всё портирование и адаптация Kali Linux для OnePlus Pad 2 (исследование, патчи ядра и драйверов, CI‑сборка, отладка и документация) выполнены ИИ‑агентом. Владелец репозитория предоставил устройство для тестов и не присваивает себе авторство портирования.

Публичный набор файлов для сборки нативной Kali Linux (`kali-rolling`, arm64) для OnePlus Pad 2: workflow GitHub Actions, скрипты, патчи ядра/драйверов, конфиг USB‑донглов и прошивки для встроенных драйверов. Здесь **нет** готовых образов и персональных данных — каждый собирает образы из своих собственных (per‑unit) данных в своей **приватной** копии этого репозитория.

> ⚠️ **Только для OnePlus Pad 2 `OPD2403` (`caihong`, Snapdragon 8 Gen 3 / SM8650).** Не подходит для Pad 2 Pro (`OPD2413`, `erhai`) и других устройств.
> Все действия — на ваш риск. Никогда не прошивайте OTA и разделы загрузочной цепочки (`xbl*`, `tz`, `abl`, `hyp`, `aop`, `uefi`, `devinfo`, `persist`, `modem*`), не используйте EDL. После установки не ставьте OTA OxygenOS (anti‑rollback).
> Пошаговая инструкция по самой установке на планшет — в соседнем репозитории **[Invoker89/oneplus-pad-2-kali-install](https://github.com/Invoker89/oneplus-pad-2-kali-install)**.

---

## Что лежит в репозитории

| Путь | Что это |
| --- | --- |
| `.github/workflows/pad2-kali-build.yml` | Сборка: ядро, UEFI Shelf, Kali rootfs (`rootfs.img`), GPT‑план, UKI ESP |
| `.github/workflows/pad2-kali-native-esp.yml` | Главная ESP для меню Shelf: ядро с USB‑донглами, патч панели, initramfs, `esp-native-dbg.img.xz` |
| `.github/workflows/pad2-kali-blobs-prepare.yml` | Опционально: сборка `pad2-blobs.tar` из вашего `pad2-blobs-inputs.tar.xz` |
| `.github/workflows/pad2-kali-layout.yml` | Опционально: пересборка GPT + макета ESP под другой размер `linux` |
| `.github/workflows/pad2-kali-publish-rootfs.yml` | Опционально: выкладка `rootfs.img.zst` частями в релиз (удобно скачивать) |
| `scripts/` | Патчи (`patch-nt36532.py`, `patch-kernel-logs.py`, `patch-debug-init.py`), сборка модуля панели, rootfs‑hook, `make-pad2-blobs.sh`, `provision-esp-native.sh`, `make-splash.py` и др. |
| `config/usb-dongles.fragment` | Фрагмент конфига ядра: встроенные драйверы `RTL8XXXU`, `RTW88_8812AU`, `RTW88_8821AU` и др. |
| `config/firmware/` | Generic‑прошивки из Debian `firmware-realtek` для встроенных драйверов донглов (подробности — в `config/firmware/README.md`) |
| `config/splash-bg.png`, `config/kali-logo.png` | Картинка загрузочного splash и логотип |
| `config/bt_bdaddr` | **Не хранится в репозитории** — per‑unit Bluetooth‑адрес передаётся параметром workflow или через ваши приватные данные |

## Что НЕЛЬЗЯ публиковать (только приватная копия)

Эти файлы принадлежат только вашему экземпляру планшета или содержат данные из OTA. Они загружаются в релиз `pad2-artifacts` вашей **приватной** копии репозитория и никогда не коммитятся в публичный GitHub:

- `pad2-blobs.tar` и `pad2-blobs-inputs.tar.xz` — firmware/калибровки/сенсоры вашего экземпляра, `unit/stock-boot.img`, `unit/bt_bdaddr`, `unit/wlan_mac`, `unit/aw_cali.bin`;
- `sda-gpt-primary.img`, `sda-gpt-backup.img` — дампы оригинального GPT вашего планшета;
- `OTA.zip` — полный OTA OxygenOS;
- `stock-boot.img`, `boot_a.img` и любые другие образы разделов;
- приватный SSH‑ключ (в релиз кладётся **только** публичная часть `ssh-public-key.pub`);
- собранные `rootfs.img*`, `esp*.img*`, `pad2-uefi-shelf-avb.img`, `sda-gpt-*-new.img` — они содержат ваши per‑unit данные.

## Требования

- OnePlus Pad 2 `OPD2403` (`caihong`) с разблокированным загрузчиком.
- Аккаунт GitHub (public‑репозитории с GitHub Actions бесплатны; приватная копия использует ваши лимиты Actions — первый запуск сборки ядра занимает ~45–50 минут, обычно этого хватает).
- Компьютер с `adb`, `fastboot`, `gh` (GitHub CLI) по желанию и USB‑2.0 кабелем/хабом для прошивки.
- Ваши per‑unit данные (см. следующий раздел).

---

## Шаг 1. Сделайте приватную копию репозитория

Публичный репозиторий — только источник файлов сборки. Работать нужно в **своей приватной копии**, потому что туда вы загрузите свои бэкапы и blob’ы.

**Через браузер (проще всего):**

1. Откройте страницу этого репозитория и нажмите **Use this template → Create a new repository**.
2. В поле имени укажите, например, `my-pad2-kali-build`.
3. Выберите **Private** и нажмите **Create repository**.
4. Убедитесь, что во вкладке **Actions** workflow видны (если нет — включите Actions в настройках репозитория: *Settings → Actions → General → Allow all actions and reusable workflows*).

**Через терминал:**

```bash
gh repo clone Invoker89/pad2-kali-build my-pad2-kali-build
cd my-pad2-kali-build
git remote remove origin
gh repo create <ваш-ник>/my-pad2-kali-build --private --source=. --remote=origin --push
```

## Шаг 2. Подготовьте свои per‑unit данные (один раз)

Нужные файлы берутся **только с вашего планшета** и из OTA ровно вашей версии OxygenOS. Полная процедура бэкапа и извлечения blob’ов описана в upstream‑репозитории `conasg/pad2-os`, файл `docs/INSTALL.md`, раздел **2. Full Read‑Only Device Backup & Blob Extraction**:

```bash
# 1) Резервная копия разделов и GPT (на компьютере, по инструкции upstream)
bash scripts/extract/backup_partitions.sh /path/to/pad2-backup

# 2) Инвентаризация железа/прошивок (на планшете/в recovery, по инструкции upstream)
bash scripts/extract/collect_inventory.sh /path/to/pad2-backup/inventory

# 3) Сборка blobs/ из вашего бэкапа и OTA (на Linux-машине, offline)
bash scripts/extract/extract-blobs.sh --backup /path/to/pad2-backup ...
```

В результате у вас должно быть:

- `pad2-backup/gpt/sda-gpt-primary.img` и `pad2-backup/gpt/sda-gpt-backup.img` — оригинальный GPT (проверяются workflow автоматически);
- `blobs/` — дерево `firmware/`, `sensors/`, `unit/` (в `unit/` лежат `stock-boot.img` = ваш оригинальный boot, `aw_cali.bin`, при наличии `bt_bdaddr`, `wlan_mac`).

Соберите архив blob’ов и контрольную сумму **в правильном формате**:

```bash
tar -C /path/to/blobs -cf pad2-blobs.tar firmware sensors unit
sha256sum pad2-blobs.tar > pad2-blobs.tar.sha256
```

> **Альтернатива — наш автоматизированный путь (если вы уже собрали `pad2-blobs-inputs.tar.xz`).** Загрузите `pad2-blobs-inputs.tar.xz` в релиз `pad2-artifacts` своей приватной копии и запустите workflow **`pad2-kali-blobs-prepare`** — он соберёт `pad2-blobs.tar` и сам положит его в релиз. Требуемая структура входа (`partitions/`, `inventory/`, `extra/`) описана в шапке `scripts/make-pad2-blobs.sh`; проверки рассчитаны на OxygenOS `16.0.5.1302` — если версия другая и sha256 не совпадают, используйте upstream `extract-blobs.sh`.
>
> Для этого варианта релиз `pad2-artifacts` нужно создать заранее (см. шаг 3): *Releases → Draft a new release → tag `pad2-artifacts` → Publish release*, затем прикрепить туда `pad2-blobs-inputs.tar.xz`.

Также понадобятся:

- **Ваш SSH‑публичный ключ.** Создайте новую пару ключей, если её ещё нет:
  ```bash
  ssh-keygen -t ed25519 -f ~/.ssh/pad2_kali_ed25519
  ```
  В релиз кладётся только файл `~/.ssh/pad2_kali_ed25519.pub` под именем `ssh-public-key.pub`. **Приватный ключ никуда не загружайте.**
- **Bluetooth‑адрес встроенного контроллера (необязательно подумать заранее):** он нужен workflow `pad2-kali-native-esp` для патча DTB. Workflow ищет его в таком порядке: параметр запуска `bt_bdaddr` → локальный `config/bt_bdaddr` (не коммитится) → `unit/bt_bdaddr` внутри `pad2-blobs.tar`. Формат: `AA:BB:CC:DD:EE:FF`. Если `unit/bt_bdaddr` в вашем архиве отсутствует, просто укажите адрес при запуске workflow (его можно посмотреть в Android: *Настройки → О планшете* или в вашем `inventory/system/getprop.txt` по ключу `persist.vendor.service.bdroid.bdaddr`).

## Шаг 3. Создайте релиз `pad2-artifacts` и загрузите входные файлы

1. В вашей **приватной** копии репозитория откройте **Releases → Draft a new release**.
2. В поле **Choose a tag** введите `pad2-artifacts` (нажмите «Create new tag»), название и описание — любые, нажмите **Publish release**.
3. Прикрепите к релизу файлы (drag & drop в браузере или командой `gh`):

   ```bash
   gh release upload pad2-artifacts \
     pad2-blobs.tar pad2-blobs.tar.sha256 \
     sda-gpt-primary.img sda-gpt-backup.img \
     ssh-public-key.pub \
     --repo <ваш-ник>/my-pad2-kali-build
   ```

Проверьте, что в релизе лежат все пять файлов:
`pad2-blobs.tar`, `pad2-blobs.tar.sha256`, `sda-gpt-primary.img`, `sda-gpt-backup.img`, `ssh-public-key.pub`.

> Если вы используете `pad2-kali-blobs-prepare`, сначала загрузите только `pad2-blobs-inputs.tar.xz`, запустите этот workflow, дождитесь окончания — и он сам добавит `pad2-blobs.tar` и `.sha256` в релиз.

## Шаг 4. Запустите сборку

Все workflow запускаются вручную: вкладка **Actions → выбрать workflow → Run workflow → ветка `main` → Run workflow**.

### 4.1. `pad2-kali-build` — rootfs, Shelf, GPT и UKI

Параметры запуска (можно оставить значения по умолчанию):

| Параметр | По умолчанию | Смысл |
| --- | --- | --- |
| `kali_packages` | `kali-linux-default,kali-desktop-xfce` | Пакеты Kali (базовые pad2‑os компоненты добавляются автоматически) |
| `kali_gib` | `180` | Планируемый размер раздела `linux` в ГиБ (меняет будущий GPT, сам планшет не трогает) |
| `kali_rootfs_size` | `16G` | Размер файла `rootfs.img` (на первом запуске Kali расширяется до всего раздела `linux`) |
| `build_camera` | `false` | Сборка стека камер (требует отдельные per‑unit OTA‑blob’ы; по умолчанию выкл.) |
| `publish_release` | `true` | Положить результаты в релиз `pad2-artifacts` вашей приватной копии |

Первый запуск занимает **~1–1,5 часа** (ядро ~45–50 минут, потом rootfs и упаковка), повторные — быстрее благодаря кэшу ядра. После успешного завершения:

- **артефакт workflow** `pad2-kali-arm64-<run_id>`: внутри `pad2-os/out/rootfs/rootfs.img.zst` (это будущий `rootfs.img`), а также `Image`, UKI, GPT‑образы, `esp.img` и `SHA256SUMS`;
- **релиз `pad2-artifacts`**: `pad2-uefi-shelf-avb.img` (UEFI Shelf), `esp.img`, `pad2-kali-<...>.efi` (UKI), `sda-gpt-primary-new.img`, `sda-gpt-backup-new.img`, `esp-layout.json`, `SHA256SUMS`.

> `esp.img` из этого шага — UKI‑вариант; для рабочего меню Shelf с нативным Linux используйте ESP из шага 4.2 (`esp-native-dbg.img.xz`). `esp-layout.json` из релиза нужен для шага 4.2.

### 4.2. `pad2-kali-native-esp` — native ESP для Shelf

Параметры запуска:

| Параметр | Обязателен | Смысл |
| --- | --- | --- |
| `bt_bdaddr` | нет | Ваш Bluetooth‑адрес (`AA:BB:CC:DD:EE:FF`). Если пусто — берётся из `config/bt_bdaddr` (локально) или `unit/bt_bdaddr` в `pad2-blobs.tar`; если адреса нигде нет, шаг остановится с понятной ошибкой |

Этот workflow скачивает из релиза `pad2-artifacts` ваш `pad2-blobs.tar`, `.sha256` и `esp-layout.json`, собирает ядро с USB‑донглами и патчами (первый раз ~45–50 минут, потом кэш), пересобирает модуль панели, собирает initramfs со встроенными прошивками донглов, splash, патчит DTB (ramoops и Bluetooth‑адрес) и публикует в релиз:

- `esp-native-dbg.img.xz` — сжатый образ ESP (это тот самый образ для раздела `esp`);
- `SHA256SUMS.native` — контрольные суммы.

Скачать файлы из релиза:

```bash
gh release download pad2-artifacts --repo <ваш-ник>/my-pad2-kali-build \
  --pattern 'esp-native-dbg.img.xz' --pattern 'SHA256SUMS.native' --dir out
xz -d out/esp-native-dbg.img.xz        # получится out/esp-native-dbg.img
```

Проверьте sha256 по `SHA256SUMS.native` перед прошивкой.

### 4.3. Опционально: `pad2-kali-layout`

Если вы хотите изменить размер `linux` (`kali_gib`) или ESP (`esp_mib`), не пересобирая всё: запустите `pad2-kali-layout` с нужными значениями. Он пересоберёт `sda-gpt-*-new.img` и `esp-layout.json` (и UKI‑`esp.img`) в релизе. После этого **обязательно перезапустите `pad2-kali-native-esp`**, чтобы нативная ESP была собрана под новый `esp-layout.json`.

### 4.4. Опционально: `pad2-kali-publish-rootfs`

Чтобы скачать `rootfs.img.zst` не из артефактов, а из релиза: запустите `pad2-kali-publish-rootfs`, указав `run_id` успешного запуска `pad2-kali-build`. Он разобьёт `rootfs.img.zst` на части `< 2 ГиБ` и положит их в релиз с файлом со списком частей и sha256; склеиваются команды `cat rootfs.img.zst.part-* > rootfs.img.zst`.

## Шаг 5. Скачайте итоговые файлы и установите

Итоговый комплект для установки (все sha256 сверяйте с `SHA256SUMS` / `SHA256SUMS.native`):

| Файл | Откуда | Куда |
| --- | --- | --- |
| `rootfs.img` | артефакт `pad2-kali-build`: `rootfs.img.zst` → `zstd -d rootfs.img.zst -o rootfs.img` | `fastboot flash linux rootfs.img` |
| `esp-native-dbg.img` | релиз `pad2-artifacts`: `esp-native-dbg.img.xz` → `xz -d` | `fastboot flash esp esp-native-dbg.img` (или `dd` из Kali при обновлении) |
| `pad2-uefi-shelf-avb.img` | релиз `pad2-artifacts` | сначала `fastboot boot`, после проверки — `fastboot flash boot_a` |
| `sda-gpt-primary-new.img`, `sda-gpt-backup-new.img` | релиз `pad2-artifacts` | запись GPT из shell Shelf по инструкции |

Полный порядок установки, разметки, отката, отключения OTA и настройки — в **[Invoker89/oneplus-pad-2-kali-install](https://github.com/Invoker89/oneplus-pad-2-kali-install)**. Ничего не прошивайте, пока не прочитаете её целиком.

## Частые проблемы

- **`release not found` / workflow не может скачать `pad2-artifacts`** — в вашей приватной копии не создан релиз с тегом `pad2-artifacts` или в нём нет нужных входных файлов (см. шаг 3).
- **`bt_bdaddr не задан или неверного формата`** — укажите `bt_bdaddr` при запуске `pad2-kali-native-esp` или добавьте `unit/bt_bdaddr` в `pad2-blobs.tar`.
- **Workflow `pad2-kali-build` долго идёт на первом запуске** — это нормально: собирается ядро (~45–50 минут) и rootfs. Повторные запуски используют кэш.
- **Не запускаются Actions** — включите их в *Settings → Actions → General* вашей приватной копии.
- **Публичный репозиторий и приватность** — не делайте свою копию публичной после загрузки per‑unit файлов и не прикладывайте свои `pad2-blobs.tar`, GPT‑дампы и OTA ни к issue, ни к релизам публичных репозиториев.

## Лицензия и благодарности

Код в репозитории распространяется под **GPL‑2.0-only**, если в файле не указано иное. Проект основан на открытых наработках **[conasg/pad2-os](https://github.com/conasg/pad2-os)** и **[conasg/pad2-linux](https://github.com/conasg/pad2-linux)**; прошивки в `config/firmware/` — generic‑файлы из Debian‑пакета `firmware-realtek` (см. `config/firmware/README.md`). Проект не связан с OnePlus, OPPO или Qualcomm.
