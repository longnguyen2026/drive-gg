#!/bin/bash

# Màu sắc terminal
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${CYAN}==========================================================${NC}"
echo -e "${CYAN}   TU DONG MOUNT GOOGLE DRIVE (MAY TINH) - SYSTEMD        ${NC}"
echo -e "${CYAN}==========================================================${NC}"

# 1. Kiểm tra và cài đặt rclone nếu chưa có
if ! command -v rclone &> /dev/null; then
    echo -e "${YELLOW}[*] Dang cai dat rclone...${NC}"
    sudo apt update && sudo apt install -y rclone
fi

# 2. Kiểm tra tên remote rclone hiện có (mặc định tìm 'drive' hoặc 'gdrive')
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

# 3. Hiển thị ô nhập link (ưu tiên giao diện đồ họa KDE/GTK, dự phòng Terminal)
PROMPT_TEXT="Dan duong link (URL) hoac ma ID thu muc May tinh (Computers) tren Google Drive:"
INPUT_STR=""

if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ]; then
    if command -v kdialog &> /dev/null; then
        INPUT_STR=$(kdialog --title "Mount Google Drive - May Tinh" --inputbox "$PROMPT_TEXT")
    elif command -v zenity &> /dev/null; then
        INPUT_STR=$(zenity --entry --title="Mount Google Drive - May Tinh" --text="$PROMPT_TEXT" --width=500)
    fi
fi

# Nếu người dùng bấm Cancel trên GUI hoặc chạy qua SSH/TTY
if [ -z "$INPUT_STR" ]; then
    echo -e "${YELLOW}"
    read -p "$PROMPT_TEXT " INPUT_STR
    echo -e "${NC}"
fi

# Kiểm tra rỗng
if [ -z "$INPUT_STR" ]; then
    echo -e "${RED}[!] Khong co link hoac ID nao duoc nhap. Thoat.${NC}"
    exit 1
fi

# 4. Tự động trích xuất Folder ID từ URL (hỗ trợ cả dán full link lẫn dán thẳng ID)
# Bỏ phần query string (?usp=...) nếu có và lấy đoạn sau /folders/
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

# 5. Tạo thư mục đích và cấu hình systemd user service chạy vĩnh viễn
MOUNT_DIR="$HOME/MayTinh"
SERVICE_DIR="$HOME/.config/systemd/user"
SERVICE_FILE="$SERVICE_DIR/rclone-maytinh.service"

mkdir -p "$MOUNT_DIR"
mkdir -p "$SERVICE_DIR"

# Ngắt kết nối cũ nếu đang chạy
systemctl --user stop rclone-maytinh.service 2>/dev/null
fusermount3 -u "$MOUNT_DIR" 2>/dev/null || fusermount -u "$MOUNT_DIR" 2>/dev/null

# Ghi file service
cat << EOF > "$SERVICE_FILE"
[Unit]
Description=Mount Google Drive Computers (MayTinh)
After=network-online.target
Wants=network-online.target

[Service]
Type=notify
ExecStart=/usr/bin/rclone mount ${REMOTE_NAME}: %h/MayTinh --drive-root-folder-id=${FOLDER_ID} --vfs-cache-mode writes
ExecStop=/bin/fusermount3 -u %h/MayTinh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
EOF

# 6. Kích hoạt dịch vụ
systemctl --user daemon-reload
systemctl --user enable --now rclone-maytinh.service

sleep 2

if systemctl --user is-active --quiet rclone-maytinh.service; then
    echo -e "${GREEN}==========================================================${NC}"
    echo -e "${GREEN} THANH CONG! Thu muc da duoc mount tai: ${MOUNT_DIR}${NC}"
    echo -e "${GREEN} Dich vu da luu vinh vien va tu chay khi khoi dong may.${NC}"
    echo -e "${GREEN}==========================================================${NC}"
    
    # Thông báo pop-up trên desktop nếu có
    if command -v notify-send &> /dev/null; then
        notify-send "Google Drive Mount" "Da gan thanh cong thu muc May tinh tai $MOUNT_DIR" -i folder-remote
    fi
else
    echo -e "${RED}[!] Khoi dong service that bai. Kiem tra log bang lenh:${NC}"
    echo "    journalctl --user -u rclone-maytinh.service -n 20"
    exit 1
fi
