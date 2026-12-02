#!/bin/bash

# Màu sắc terminal
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

MOUNT_DIR="$HOME/MayTinh"
SERVICE_DIR="$HOME/.config/systemd/user"
SERVICE_FILE="$SERVICE_DIR/rclone-maytinh.service"
RCLONE_BIN=$(which rclone)
FUSERMOUNT_BIN=$(which fusermount3 || which fusermount)

# Hàm thêm lối tắt vào Dolphin (KDE) và Nemo/Files (GTK)
add_file_manager_bookmark() {
    # 1. Thêm vào GTK Bookmarks (Nemo trên Linux Mint / Files trên Zorin)
    GTK_BOOKMARKS="$HOME/.config/gtk-3.0/bookmarks"
    mkdir -p "$(dirname "$GTK_BOOKMARKS")"
    touch "$GTK_BOOKMARKS"
    if ! grep -q "file://${MOUNT_DIR}" "$GTK_BOOKMARKS"; then
        echo "file://${MOUNT_DIR} MayTinh" >> "$GTK_BOOKMARKS"
    fi

    # 2. Thêm vào Dolphin Places (Kubuntu / KDE Plasma)
    KDE_PLACES="$HOME/.local/share/user-places.xbel"
    if [ -f "$KDE_PLACES" ] && ! grep -q "file://${MOUNT_DIR}" "$KDE_PLACES"; then
        python3 -c "
import xml.etree.ElementTree as ET, os
path = os.path.expanduser('~/.local/share/user-places.xbel')
tree = ET.parse(path)
root = tree.getroot()
bm = ET.SubElement(root, 'bookmark', {'href': 'file://${MOUNT_DIR}'})
title = ET.SubElement(bm, 'title')
title.text = 'MayTinh'
info = ET.SubElement(bm, 'info')
meta = ET.SubElement(info, 'metadata', {'owner': 'http://freedesktop.org'})
ET.SubElement(meta, 'bookmark:icon', {'name': 'folder-remote'})
tree.write(path, encoding='utf-8', xml_declaration=True)
" 2>/dev/null
    fi
}

# Hàm xóa lối tắt khỏi Dolphin và Nemo khi gỡ cài đặt
remove_file_manager_bookmark() {
    GTK_BOOKMARKS="$HOME/.config/gtk-3.0/bookmarks"
    if [ -f "$GTK_BOOKMARKS" ]; then
        sed -i "\|file://${MOUNT_DIR}|d" "$GTK_BOOKMARKS"
    fi

    KDE_PLACES="$HOME/.local/share/user-places.xbel"
    if [ -f "$KDE_PLACES" ]; then
        python3 -c "
import xml.etree.ElementTree as ET, os
path = os.path.expanduser('~/.local/share/user-places.xbel')
tree = ET.parse(path)
root = tree.getroot()
for bm in list(root.findall('bookmark')):
    if bm.get('href') == 'file://${MOUNT_DIR}':
        root.remove(bm)
tree.write(path, encoding='utf-8', xml_declaration=True)
" 2>/dev/null
    fi
}

# Hàm hiển thị thông báo GUI hoặc Terminal
show_msg() {
    local title="$1"
    local text="$2"
    if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ]; then
        if command -v kdialog &> /dev/null; then
            kdialog --title "$title" --msgbox "$text"
            return
        elif command -v zenity &> /dev/null; then
            zenity --info --title="$title" --text="$text" --width=400
            return
        fi
    fi
    echo -e "${GREEN}[$title] $text${NC}"
}

# Hàm gỡ bỏ hoàn toàn mount, service và bookmark
uninstall_maytinh() {
    echo -e "${YELLOW}[*] Dang dung service va go mount thu muc MayTinh...${NC}"
    systemctl --user stop rclone-maytinh.service 2>/dev/null
    systemctl --user disable rclone-maytinh.service 2>/dev/null
    rm -f "$SERVICE_FILE"
    systemctl --user daemon-reload
    systemctl --user reset-failed rclone-maytinh.service 2>/dev/null

    if [ -n "$FUSERMOUNT_BIN" ]; then
        $FUSERMOUNT_BIN -uz "$MOUNT_DIR" 2>/dev/null
    fi
    pkill -9 -f "rclone mount.*MayTinh" 2>/dev/null

    remove_file_manager_bookmark

    if [ -d "$MOUNT_DIR" ] && [ -z "$(ls -A "$MOUNT_DIR")" ]; then
        rmdir "$MOUNT_DIR"
    fi

    echo -e "${GREEN}[+] Da go bo hoan toan cau hinh Google Drive (May Tinh).${NC}"
    show_msg "Hoan tat" "Da go bo hoan toan thu muc MayTinh va dich vu tu khoi dong!"
}

echo -e "${CYAN}==========================================================${NC}"
echo -e "${CYAN}   QUAN LY MOUNT GOOGLE DRIVE (MAY TINH) - SYSTEMD        ${NC}"
echo -e "${CYAN}==========================================================${NC}"

# 1. KIỂM TRA XEM ĐÃ CÀI ĐẶT HOẶC ĐANG MOUNT HAY CHƯA
IS_INSTALLED=false
if [ -f "$SERVICE_FILE" ] || mountpoint -q "$MOUNT_DIR" 2>/dev/null || pgrep -f "rclone mount.*MayTinh" > /dev/null; then
    IS_INSTALLED=true
fi

if [ "$IS_INSTALLED" = true ]; then
    echo -e "${YELLOW}[!] Phat hien he thong da co cau hinh hoac dang mount thu muc MayTinh.${NC}"
    ACTION="cancel"

    if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ]; then
        if command -v kdialog &> /dev/null; then
            kdialog --title "MayTinh da ton tai" \
                --yesnocancel "Thu muc Google Drive (May tinh) da duoc cai dat hoac dang chay.\n\n- Chon 'Yes' de GO BO hoan toan.\n- Chon 'No' de CAI DE (nhap link/ID moi).\n- Chon 'Cancel' de thoat."
            RET=$?
            [ $RET -eq 0 ] && ACTION="uninstall"
            [ $RET -eq 1 ] && ACTION="reinstall"
        elif command -v zenity &> /dev/null; then
            CHOICE=$(zenity --list --radiolist \
                --title="MayTinh da ton tai" \
                --text="Thu muc Google Drive (May tinh) da ton tai. Vui long chon thao tac:" \
                --column="Chon" --column="Hanh dong" \
                TRUE "Go bo hoan toan (Uninstall)" \
                FALSE "Cai de / Cap nhat link moi (Reinstall)" \
                --width=450 --height=220)
            if [[ "$CHOICE" == *"Go bo"* ]]; then
                ACTION="uninstall"
            elif [[ "$CHOICE" == *"Cai de"* ]]; then
                ACTION="reinstall"
            fi
        fi
    else
        echo "1) Go bo hoan toan (Uninstall)"
        echo "2) Cai de / Cap nhat link moi (Reinstall)"
        echo "3) Thoat"
        read -p "Nhap lua chon (1/2/3): " OPT
        [ "$OPT" = "1" ] && ACTION="uninstall"
        [ "$OPT" = "2" ] && ACTION="reinstall"
    fi

    if [ "$ACTION" = "uninstall" ]; then
        uninstall_maytinh
        exit 0
    elif [ "$ACTION" = "reinstall" ]; then
        echo -e "${YELLOW}[*] Dang don dep cau hinh cu de cai dat lai...${NC}"
        systemctl --user stop rclone-maytinh.service 2>/dev/null
        [ -n "$FUSERMOUNT_BIN" ] && $FUSERMOUNT_BIN -uz "$MOUNT_DIR" 2>/dev/null
        pkill -9 -f "rclone mount.*MayTinh" 2>/dev/null
        sleep 1
    else
        echo -e "${CYAN}[*] Huy thao tac. Giu nguyen trang thai hien tai.${NC}"
        exit 0
    fi
fi

# 2. KIỂM TRA VÀ CÀI ĐẶT RCLONE NẾU CHƯA CÓ
if [ -z "$RCLONE_BIN" ]; then
    echo -e "${YELLOW}[*] Dang cai dat rclone...${NC}"
    sudo apt update && sudo apt install -y rclone
    RCLONE_BIN=$(which rclone)
    FUSERMOUNT_BIN=$(which fusermount3 || which fusermount)
fi

# 3. KIỂM TRA REMOTE RCLONE HIỆN CÓ
REMOTE_NAME=$(rclone listremotes | head -n 1 | tr -d ':')

if [ -z "$REMOTE_NAME" ]; then
    echo -e "${YELLOW}[*] Chua co tai khoan Google Drive trong rclone. Dang mo trinh duyet xac thuc...${NC}"
    REMOTE_NAME="drive"
    rclone config create "$REMOTE_NAME" drive scope=drive
    if [ $? -ne 0 ]; then
        echo -e "${RED}[!] Loi xac thuc tai khoan Google. Huy thao tac.${NC}"
        exit 1
    fi
fi

echo -e "${GREEN}[+] Su dung remote rclone: ${REMOTE_NAME}:${NC}"

# 4. HIỂN THỊ Ô NHẬP LINK HOẶC FOLDER ID
PROMPT_TEXT="Dan duong link (URL) hoac ma ID thu muc May tinh (Computers) tren Google Drive:"
INPUT_STR=""

if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ]; then
    if command -v kdialog &> /dev/null; then
        INPUT_STR=$(kdialog --title "Mount Google Drive - May Tinh" --inputbox "$PROMPT_TEXT")
    elif command -v zenity &> /dev/null; then
        INPUT_STR=$(zenity --entry --title="Mount Google Drive - May Tinh" --text="$PROMPT_TEXT" --width=500)
    fi
fi

if [ -z "$INPUT_STR" ]; then
    echo -e "${YELLOW}"
    read -p "$PROMPT_TEXT " INPUT_STR
    echo -e "${NC}"
fi

if [ -z "$INPUT_STR" ]; then
    echo -e "${RED}[!] Khong co link hoac ID nao duoc nhap. Thoat.${NC}"
    exit 1
fi

# 5. BÓC TÁCH FOLDER ID TỪ URL
CLEAN_URL=$(echo "$INPUT_STR" | cut -d'?' -f1 | sed 's:/*$::')
if [[ "$CLEAN_URL" == *"/folders/"* ]]; then
    FOLDER_ID=$(echo "$CLEAN_URL" | awk -F'/folders/' '{print $2}' | cut -d'/' -f1)
else
    FOLDER_ID="$CLEAN_URL"
fi

if [ -z "$FOLDER_ID" ]; then
    echo -e "${RED}[!] Khong trich xuat duoc Folder ID hop le.${NC}"
    exit 1
fi

echo -e "${GREEN}[+] Da nhan dien Folder ID: ${FOLDER_ID}${NC}"

# 6. TẠO THƯ MỤC ĐÍCH VÀ CẤU HÌNH SYSTEMD USER SERVICE
mkdir -p "$MOUNT_DIR"
mkdir -p "$SERVICE_DIR"

cat << EOF > "$SERVICE_FILE"
[Unit]
Description=Mount Google Drive Computers (MayTinh)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=${RCLONE_BIN} mount ${REMOTE_NAME}: %h/MayTinh --drive-root-folder-id=${FOLDER_ID} --vfs-cache-mode writes
ExecStop=${FUSERMOUNT_BIN} -uz %h/MayTinh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
EOF

# 7. KÍCH HOẠT DỊCH VỤ VÀ GHIM VÀO TRÌNH QUẢN LÝ TỆP
systemctl --user daemon-reload
systemctl --user reset-failed rclone-maytinh.service 2>/dev/null
systemctl --user enable --now rclone-maytinh.service

sleep 2

if systemctl --user is-active --quiet rclone-maytinh.service; then
    add_file_manager_bookmark
    echo -e "${GREEN}==========================================================${NC}"
    echo -e "${GREEN} THANH CONG! Thu muc da duoc mount tai: ${MOUNT_DIR}${NC}"
    echo -e "${GREEN} Da ghim loi tat vao trinh quan ly tep va tu khoi dong.${NC}"
    echo -e "${GREEN}==========================================================${NC}"
    
    if command -v notify-send &> /dev/null; then
        notify-send "Google Drive Mount" "Da gan thanh cong thu muc May tinh tai $MOUNT_DIR" -i folder-remote
    fi
else
    echo -e "${RED}[!] Khoi dong service that bai. Kiem tra log bang lenh:${NC}"
    echo "    journalctl --user -u rclone-maytinh.service -n 20"
    exit 1
fi
