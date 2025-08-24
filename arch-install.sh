#!/bin/bash

# Arch Linux Auto-Install Script
# Run this from the Arch Linux live ISO

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration variables (modify these as needed)
DISK="/dev/sda"
HOSTNAME="arch-vm"
USERNAME="user"
TIMEZONE="America/New_York"
KEYMAP="us"
LOCALE="en_US.UTF-8"

# Function to print colored output
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   print_error "This script must be run as root"
   exit 1
fi

# Check if we're in the live environment
if ! grep -q "archiso" /proc/cmdline; then
    print_error "This script should be run from the Arch Linux live ISO"
    exit 1
fi

print_status "Starting Arch Linux installation..."

# Update system clock
print_status "Updating system clock..."
timedatectl set-ntp true

# Wait for network connectivity
print_status "Waiting for network connectivity..."
for i in {1..30}; do
    if ping -c 1 archlinux.org &>/dev/null; then
        break
    fi
    sleep 1
done

# Update package databases
print_status "Updating package databases..."
pacman -Sy --noconfirm

# Detect disk
if [[ ! -b "$DISK" ]]; then
    print_error "Disk $DISK not found!"
    lsblk
    exit 1
fi

print_status "Installing on disk: $DISK"
lsblk "$DISK"

# Confirm installation
echo
print_warning "This will COMPLETELY ERASE $DISK and install Arch Linux"
echo -n "Type 'YES' to continue: "
read -r confirmation
if [[ "$confirmation" != "YES" ]]; then
    print_error "Installation cancelled"
    exit 1
fi

# Partition the disk
print_status "Partitioning disk..."
parted -s "$DISK" mklabel msdos
parted -s "$DISK" mkpart primary fat32 1MiB 1GiB
parted -s "$DISK" set 1 boot on
parted -s "$DISK" mkpart primary ext4 1GiB 100%

# Wait for partition creation
sleep 2
partprobe "$DISK"
sleep 2

# Define partition variables
BOOT_PART="${DISK}1"
ROOT_PART="${DISK}2"

# Format partitions
print_status "Formatting partitions..."
mkfs.fat -F32 "$BOOT_PART"
mkfs.ext4 -F "$ROOT_PART"

# Mount filesystems
print_status "Mounting filesystems..."
mount "$ROOT_PART" /mnt
mkdir -p /mnt/boot
mount "$BOOT_PART" /mnt/boot

# Install base system
print_status "Installing base system (this may take a while)..."
pacstrap /mnt base base-devel linux linux-firmware

# Generate fstab
print_status "Generating fstab..."
genfstab -U /mnt >> /mnt/etc/fstab

# Create chroot configuration script
print_status "Creating chroot configuration script..."
cat > /mnt/root/configure.sh << 'CHROOT_EOF'
#!/bin/bash
set -e

# Set timezone
ln -sf /usr/share/zoneinfo/TIMEZONE_PLACEHOLDER /etc/localtime
hwclock --systohc

# Set locale
echo "LOCALE_PLACEHOLDER UTF-8" > /etc/locale.gen
locale-gen
echo "LANG=LOCALE_PLACEHOLDER" > /etc/locale.conf

# Set keymap
echo "KEYMAP=KEYMAP_PLACEHOLDER" > /etc/vconsole.conf

# Set hostname
echo "HOSTNAME_PLACEHOLDER" > /etc/hostname
cat > /etc/hosts << EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   HOSTNAME_PLACEHOLDER.localdomain HOSTNAME_PLACEHOLDER
EOF

# Install essential packages
pacman -S --noconfirm grub dosfstools os-prober mtools network-manager-applet \
    wireless_tools wpa_supplicant dialog reflector git curl wget vim nano \
    bash-completion sudo networkmanager dhcpcd

# Enable NetworkManager
systemctl enable NetworkManager
systemctl enable dhcpcd

# Install and configure bootloader
grub-install --target=i386-pc DISK_PLACEHOLDER
grub-mkconfig -o /boot/grub/grub.cfg

# Set root password
echo "Setting root password..."
echo "root:root" | chpasswd
echo "Root password set to: root"

# Create user
useradd -m -G wheel,storage,power -s /bin/bash USERNAME_PLACEHOLDER
echo "USERNAME_PLACEHOLDER:password" | chpasswd
echo "User password set to: password"

# Configure sudo
echo "%wheel ALL=(ALL) ALL" >> /etc/sudoers

echo "Chroot configuration completed!"
CHROOT_EOF

# Replace placeholders in the chroot script
sed -i "s/TIMEZONE_PLACEHOLDER/$TIMEZONE/g" /mnt/root/configure.sh
sed -i "s/LOCALE_PLACEHOLDER/$LOCALE/g" /mnt/root/configure.sh
sed -i "s/KEYMAP_PLACEHOLDER/$KEYMAP/g" /mnt/root/configure.sh
sed -i "s/HOSTNAME_PLACEHOLDER/$HOSTNAME/g" /mnt/root/configure.sh
sed -i "s|DISK_PLACEHOLDER|$DISK|g" /mnt/root/configure.sh
sed -i "s/USERNAME_PLACEHOLDER/$USERNAME/g" /mnt/root/configure.sh

# Make script executable and run it
chmod +x /mnt/root/configure.sh

print_status "Entering chroot and configuring system..."
arch-chroot /mnt /root/configure.sh

# Clean up
rm /mnt/root/configure.sh

# Final message
print_status "Installation completed successfully!"
echo
echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}  Arch Linux Installation Done! ${NC}"
echo -e "${GREEN}================================${NC}"
echo
echo "Default credentials:"
echo "  Root password: root"
echo "  User: $USERNAME"
echo "  User password: password"
echo
echo -e "${YELLOW}IMPORTANT:${NC} Change these passwords after first login!"
echo
echo "The system will now reboot in 10 seconds..."
echo "Press Ctrl+C to cancel reboot and stay in live environment"

# Countdown
for i in {10..1}; do
    echo -n "$i "
    sleep 1
done
echo

# Unmount and reboot
umount -R /mnt
reboot