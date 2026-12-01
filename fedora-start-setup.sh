#!/usr/bin/env bash
set -Eeuo pipefail

# Налаштування призначене для звичайної Fedora Workstation/KDE,
# не для Silverblue, Kinoite чи іншої Atomic Fedora.

if [[ $EUID -eq 0 ]]; then
    echo "Не запускай цей файл через sudo."
    echo "Запусти його звичайним користувачем — sudo буде запитано за потреби."
    exit 1
fi

if ! command -v dnf >/dev/null 2>&1 || ! command -v rpm >/dev/null 2>&1; then
    echo "Не знайдено dnf або rpm. Цей скрипт призначений для Fedora."
    exit 1
fi

if [[ ! -r /etc/os-release ]]; then
    echo "Не вдалося визначити операційну систему."
    exit 1
fi

. /etc/os-release
if [[ "${ID:-}" != "fedora" ]]; then
    echo "Виявлено '${ID:-невідома система}', а потрібна Fedora."
    exit 1
fi

if rpm-ostree status >/dev/null 2>&1; then
    echo "Схоже, це Atomic Fedora (наприклад, Kinoite або Silverblue)."
    echo "Цей скрипт для звичайної Fedora Workstation і тут не запускатиметься."
    exit 1
fi

FEDORA_VERSION="$(rpm -E %fedora)"
if [[ ! "$FEDORA_VERSION" =~ ^[0-9]+$ ]]; then
    echo "Не вдалося визначити версію Fedora."
    exit 1
fi

echo "Буде виконано такі дії:"
echo "  • додано RPM Fusion Free і Nonfree;"
echo "  • додано репозиторій Terra;"
echo "  • встановлено повну версію FFmpeg і мультимедійні компоненти."
echo
echo "Не вимикай комп'ютер під час встановлення. DNF попросить підтвердити зміни."
read -r -p "Продовжити? [y/N] " answer
case "$answer" in
    y|Y|так|Так|ТАК) ;;
    *) echo "Скасовано."; exit 0 ;;
esac

echo
echo "Крок 1 із 4: додаю RPM Fusion..."
sudo dnf install \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm"

echo
echo "Крок 2 із 4: додаю Terra..."
sudo dnf install --nogpgcheck \
    --repofrompath="terra,https://repos.fyralabs.com/terra\$releasever" \
    terra-release

echo
echo "Крок 3 із 4: замінюю ffmpeg-free на повну версію FFmpeg..."
sudo dnf swap ffmpeg-free ffmpeg --allowerasing

echo
echo "Крок 4 із 4: оновлюю мультимедійні компоненти..."
sudo dnf upgrade @multimedia \
    --setopt="install_weak_deps=False" \
    --exclude=PackageKit-gstreamer-plugin

echo
echo "Якщо DNF повідомив про помилку, не запускай скрипт повторно навмання — збережи текст помилки."
