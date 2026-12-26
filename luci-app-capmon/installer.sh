#!/bin/sh

REPO_API="https://api.github.com/repos/fullband7/openwrt-capmon/releases/latest"
URL_PREFIX="https://github.com/fullband7/openwrt-capmon/releases/download/"

KEY_APK='-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEyIrN0Z/fqpDzB/9IUbViZKj3YgRF
tRW/onSXkQgpTAo5v8TVX4O1qMICi0YMdhpDMaEqugInL2fCO/XlPJ0CmA==
-----END PUBLIC KEY-----'

say() {
	printf '\033[%sm%s\033[0m\n' "$1" "$2"
}

fail() {
	say "1;31" "Error: $1"
	exit 1
}

[ "$(id -u)" = "0" ] || fail "This installer must be run as root."

TMP_DIR=$(mktemp -d /tmp/capmon-install.XXXXXX) || fail "Cannot create a temporary directory."
trap 'rm -rf "$TMP_DIR"' EXIT
trap 'exit 1' INT TERM HUP

say "38;2;38;147;255" "Capmon Installer"

RELEASE=$(wget -qO- "$REPO_API" 2>/dev/null)
[ -n "$RELEASE" ] || fail "Cannot reach the GitHub API. Check your internet connection and HTTPS support."

download_asset() {
	ext="$1"
	url=$(printf '%s' "$RELEASE" | grep -o '"browser_download_url": *"[^"]*"' | sed -e 's/^"browser_download_url": *"//' -e 's/"$//' | grep -E "/luci-app-capmon[-_][A-Za-z0-9._-]*\\.$ext\$" | head -n 1)

	[ -n "$url" ] || fail "No .${ext} file found in the latest release!"

	case "$url" in
		"$URL_PREFIX"?*) ;;
		*) fail "The release file is not hosted in the official repository." ;;
	esac

	PKG_DIGEST=$(jsonfilter -s "$RELEASE" -e "@.assets[@.browser_download_url=\"$url\"].digest" 2>/dev/null)
	[ -n "$PKG_DIGEST" ] || fail "The release does not provide a checksum for this file."

	PKG_VERSION=${url##*/}
	PKG_VERSION=${PKG_VERSION#luci-app-capmon?}
	PKG_VERSION=${PKG_VERSION%.apk}
	PKG_VERSION=${PKG_VERSION%_all.ipk}

	dest="$TMP_DIR/luci-app-capmon.$ext"
	echo "Downloading: $url"
	wget -O "$dest" "$url" && [ -s "$dest" ] || fail "Download failed!"
	sum=$(sha256sum "$dest") || fail "Cannot compute the checksum."
	[ "sha256:${sum%% *}" = "$PKG_DIGEST" ] || fail "Checksum mismatch, the download is damaged or was replaced."
	PKG_FILE="$dest"
}

if command -v apk >/dev/null 2>&1; then
	echo "Detected: apk (OpenWrt 25.12)"

	echo "Installing the embedded public key"
	mkdir -p /etc/apk/keys || fail "Cannot create /etc/apk/keys."
	printf '%s\n' "$KEY_APK" > /etc/apk/keys/capmon.pem || fail "Cannot install the public key."
	chmod 0644 /etc/apk/keys/capmon.pem

	download_asset apk
	apk add "$PKG_FILE" || fail "Package signature verification or installation failed!"
elif command -v opkg >/dev/null 2>&1; then
	echo "Detected: opkg (OpenWrt 24.10)"

	download_asset ipk
	opkg install --force-reinstall "$PKG_FILE" || fail "Package installation failed!"
else
	fail "Neither apk nor opkg found!"
fi

(umask 077 && mkdir -p /etc/capmon && printf '%s %s\n' "$PKG_VERSION" "$PKG_DIGEST" > /etc/capmon/release)
rm -f /var/run/capmon/update.cache

rm -f /usr/libexec/rpcd/capmon
rm -rf /usr/libexec/capmon
rm -f /www/luci-static/resources/capmon/svg/awk.svg /www/luci-static/resources/capmon/svg/shell.svg
chmod 0755 /usr/sbin/capmon 2>/dev/null
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null
rm -rf /tmp/luci-modulecache/ 2>/dev/null
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart 2>/dev/null

say "1;32" "Capmon Installed Successfully!"
