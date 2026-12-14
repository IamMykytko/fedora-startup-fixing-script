#!/usr/bin/env bash
set -Eeuo pipefail

# Налаштування призначене для звичайної Fedora Workstation/KDE,
# не для Silverblue, Kinoite чи іншої Atomic Fedora.

if [[ $EUID -eq 0 ]]; then
    echo "Не запускай цей файл через sudo."
    echo "Запусти його звичайним користувачем — скрипт сам запросить пароль sudo."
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
echo "  • додано відеоакселерацію та встановлення необхідних драйверів для вашої відеокарти для декодування кодеків."
echo
echo "Не вимикай комп'ютер під час встановлення. DNF попросить підтвердити зміни."
echo "Транзакції DNF підтверджуватимуться автоматично."
echo "Після підтвердження запуску скрипт може попросити пароль sudo."
read -r -p "Продовжити? [y/N] " answer
case "$answer" in
    y|Y|так|Так|ТАК) ;;
    *) echo "Скасовано."; exit 0 ;;
esac

if ! sudo -v; then
    echo "Не вдалося отримати права адміністратора."
    exit 1
fi

echo
echo "Крок 1 із 5: додаю RPM Fusion..."
sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm"

echo
echo "Крок 2 із 5: перевіряю репозиторій Terra..."

if ! repo_list="$(sudo dnf repolist --all 2>&1)"; then
    echo "Не вдалося перевірити репозиторії DNF:"
    printf '%s\n' "$repo_list"
    exit 1
fi

if awk '$1 == "terra" { found = 1 } END { exit !found }' <<< "$repo_list"; then
    echo "Terra вже налаштований — пропускаю додавання."
else
    echo "Додаю Terra..."
    sudo dnf install -y --nogpgcheck \
        --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
        terra-release
fi

echo
echo "Крок 3 із 5: замінюю ffmpeg-free на повну версію FFmpeg..."
sudo dnf -y --refresh swap ffmpeg-free ffmpeg --allowerasing

echo
echo "Крок 4 із 5: оновлюю мультимедійні компоненти..."
sudo dnf install -y @multimedia \
    --setopt="install_weak_deps=False" \
    --exclude=PackageKit-gstreamer-plugin

echo
echo "Крок 5 із 5: додаю підтримку відеоакселерації (декодування відео під час програвання на відеокарті)..."
if ! command -v lspci >/dev/null 2>&1; then
    echo "lspci не знайдено — встановлюю pciutils..."
    sudo dnf install -y pciutils
fi

GPU_INFO="$(lspci -nn | grep -Ei 'vga|3d controller|display controller' || true)"

has_gpu() {
    grep -qiE "$1" <<<"$GPU_INFO"
}

pkg_installed() {
    rpm -q "$1" >/dev/null 2>&1
}

install_intel_va() {
    echo "  • Intel: intel-media-driver (iHD, Broadwell+) і libva-utils"
    sudo dnf install -y intel-media-driver libva-utils
}

install_amd_va() {
    echo "  • AMD: mesa-va-drivers-freeworld (VA-API)"
    if ! pkg_installed mesa-va-drivers-freeworld; then
        if (( FEDORA_VERSION >= 44 )); then
        sudo dnf -y --refresh \
            --enablerepo=rpmfusion-free \
            --enablerepo=rpmfusion-free-updates \
            install mesa-va-drivers-freeworld
        else
        sudo dnf -y --refresh \
            --enablerepo=rpmfusion-free \
            --enablerepo=rpmfusion-free-updates \
            swap mesa-va-drivers mesa-va-drivers-freeworld
        fi
    fi
    sudo dnf install -y libva-utils
}

install_nvidia() {
    echo "  • NVIDIA: akmod-nvidia (RPM Fusion Nonfree), CUDA, libva-nvidia-driver"
    sudo dnf install -y akmod-nvidia xorg-x11-drv-nvidia-cuda libva-nvidia-driver libva-utils
    NVIDIA_INSTALLED=1
}

NVIDIA_INSTALLED=0

if has_gpu 'intel'; then install_intel_va; fi
if has_gpu 'amd|ati|radeon'; then install_amd_va; fi
if has_gpu 'nvidia'; then install_nvidia; fi

if [[ -z "$GPU_INFO" ]]; then
    echo "lspci не виявив GPU. Драйвери не встановлено."
fi

if [[ "$NVIDIA_INSTALLED" -eq 1 ]]; then
    echo
    echo "NVIDIA: akmod збирає модуль ядра у фоні (може тривати кілька хвилин)."
    echo "Якщо ввімкнено Secure Boot, потрібно підписати модуль через MOK."
    echo "Перевірка: mokutil --sb-state; після перезавантаження — modinfo -F version nvidia."
fi

echo
echo "Після перезавантаження перевір VA-API: vainfo"

echo
echo "Якщо DNF повідомив про помилку, не запускай скрипт повторно навмання — збережи текст помилки."
