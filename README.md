# Лабораторная работа № 1. Резервное копирование по FTP

**Задание выдано 14 сентября 2026 года.** Написать Bash-скрипт для архивации
каталога и передачи копии на первый доступный FTP-сервер. Настроить запуск
через cron и systemd.

[Скрипт](backup.sh) · [Проверка восстановления](check.sh) · [cron](lab-backup.cron) · [Служба systemd](lab-backup.service) · [Таймер](lab-backup.timer)

**Результат.** Оба планировщика запустили резервное копирование. После
скачивания и распаковки архива `diff -r` не обнаружил различий с исходным
каталогом. В архиве сохранились `demo/.hidden` и `demo/sub folder/data.txt`.

## Стенд

Две машины Debian 12 соединены внутренней сетью VirtualBox. Клиент
`192.168.77.1` запускает Bash-скрипт, сервер `192.168.77.2` принимает файлы
через vsftpd. FTP передаёт данные и пароль открытым текстом. Используются
отдельная учебная учётная запись, изолированная сеть и тестовый каталог.

## Запуск на подготовленном клиенте

```bash
bash backup.sh /srv/lab/demo 192.168.77.0/29
bash backup.sh /srv/lab/demo 192.168.77.1 255.255.255.248
bash check.sh
```

Для сети `/29` последний октет маски равен `11111000₂ = 248`. Операция
`IP & маска` даёт адрес сети `.0`, установка всех битов узла в 1 даёт
широковещательный адрес `.7`. Диапазон узлов — `.1…6`. Скрипт пересекает
его со списком разрешённых машин стенда (`.1`, `.2`) и перебирает их в порядке
возрастания. Это ограничение исключает отправку архива постороннему серверу.
Для демонстрации диапазона ровно из этих двух узлов можно задать `/30`.
В `/31` и `/32` адреса по краям сохраняются.

На `.1` FTP отключён, поэтому первая попытка возвращает `curl: (7)`.
Следующая попытка отправляет архив на `.2`. Успех фиксируется после загрузки
и переименования `.part` в `.tar.gz`. Если загрузка нигде не удалась, код
возврата ненулевой. Временный каталог удаляется при выходе.

`tar -C` переходит к родителю каталога, `basename` выделяет его имя.
Поэтому архив начинается с `demo/`, содержит подкаталоги и скрытые файлы.
`check.sh` скачивает архив, распаковывает его во временный каталог, выполняет
`diff -r` и проверяет ошибочные аргументы и недоступность FTP.

## Настройка на чистых машинах

<details>
<summary>Установка vsftpd и подготовка клиента</summary>

На FTP-сервере с адресом `192.168.77.2/29`, из каталога работы:

```bash
sudo apt install vsftpd
sudo useradd -M -d /srv/labftp -s /bin/bash labftp
sudo passwd labftp
sudo install -d -o root -g root -m755 /srv/labftp
sudo install -d -o labftp -g labftp -m700 /srv/labftp/incoming
echo labftp | sudo tee /etc/vsftpd.lab-users
sudo install -m644 vsftpd.conf /etc/vsftpd.conf
sudo install -Dm644 network.conf /etc/systemd/system/vsftpd.service.d/network.conf
sudo systemctl daemon-reload
sudo systemctl enable vsftpd
sudo systemctl restart vsftpd
```

На клиенте `192.168.77.1/29`, пользователь `student`:

```bash
sudo apt install curl tar gzip cron nano
sudo install -m755 backup.sh /usr/local/bin/backup.sh
sudo install -d -o student -g student /srv/lab/demo
mkdir -p '/srv/lab/demo/sub folder'
echo hello > /srv/lab/demo/.hidden
echo hello-world > '/srv/lab/demo/sub folder/data.txt'
sudo install -m600 -o student -g student /dev/null /etc/lab-backup.netrc
nano /etc/lab-backup.netrc
```

В файл добавить одну строку `machine 192.168.77.2 login labftp password ПАРОЛЬ`,
подставив пароль из `passwd`. Файл остаётся на клиенте.

</details>

## Планировщики

Оба варианта запускают скрипт ежедневно в 02:00 по времени клиента.
На стенде включён таймер. Для проверки второго варианта его следует отключить,
чтобы не делать две копии одновременно.

**systemd:**

```bash
sudo install -m644 lab-backup.service lab-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now lab-backup.timer
sudo systemctl start lab-backup.service
systemctl list-timers lab-backup.timer
sudo journalctl -u lab-backup.service -n 10 --no-pager
```

**cron:** файл формата `/etc/cron.d` содержит имя пользователя в шестом поле.
В личном `crontab -e` поле `student` надо убрать.

```bash
sudo systemctl disable --now lab-backup.timer
sudo install -m644 lab-backup.cron /etc/cron.d/lab-backup
sudo systemctl enable --now cron
```

На сервере проверить результат: `sudo ls -lt /srv/labftp/incoming`.
Для проверки обоих планировщиков использовалось ускоренное расписание.
После проверки на стенде остался включён ежедневный таймер.
