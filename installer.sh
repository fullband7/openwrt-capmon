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

ARCH=$(. /etc/openwrt_release 2>/dev/null && printf '%s' "$DISTRIB_ARCH")
[ -n "$ARCH" ] || fail "Cannot detect the router architecture."
echo "Router architecture: $ARCH"

meta_field() {
	printf '%s\n' "$META" | sed -n "s/^$1: *//p" | head -n 1
}

read_metadata() {
	case "$1" in
		*.apk)
			META=$(apk adbdump "$1" 2>/dev/null)
			META_NAME=$(meta_field '  name')
			META_VERSION=$(meta_field '  version')
			META_ARCH=$(meta_field '  arch')
			;;
		*.ipk)
			META=$(tar -xzOf "$1" ./control.tar.gz 2>/dev/null | tar -xzOf - ./control 2>/dev/null)
			META_NAME=$(meta_field 'Package')
			META_VERSION=$(meta_field 'Version')
			META_ARCH=$(meta_field 'Architecture')
			;;
	esac
	[ "$META_NAME" = "luci-app-capmon" ] && [ -n "$META_VERSION" ] && [ -n "$META_ARCH" ] ||
		fail "Cannot read the package metadata of ${1##*/}."
}

fetch_asset() {
	url="$1"

	case "$url" in
		"$URL_PREFIX"?*) ;;
		*) fail "The release file is not hosted in the official repository." ;;
	esac

	digest=$(jsonfilter -s "$RELEASE" -e "@.assets[@.browser_download_url=\"$url\"].digest" 2>/dev/null)
	[ -n "$digest" ] || fail "The release does not provide a checksum for this file."

	dest="$TMP_DIR/${url##*/}"
	echo "Downloading: $url"
	wget -O "$dest" "$url" && [ -s "$dest" ] || fail "Download failed!"
	sum=$(sha256sum "$dest") || fail "Cannot compute the checksum."
	[ "sha256:${sum%% *}" = "$digest" ] || fail "Checksum mismatch, the download is damaged or was replaced."
}

select_package() {
	ext="$1"
	urls=$(printf '%s' "$RELEASE" | grep -o '"browser_download_url": *"[^"]*"' | sed -e 's/^"browser_download_url": *"//' -e 's/"$//' | grep -E "/luci-app-capmon[-_][A-Za-z0-9._+-]*\\.$ext\$")
	[ -n "$urls" ] || fail "No .${ext} file found in the latest release!"

	PKG_FILE=""
	for asset in $urls; do
		fetch_asset "$asset"
		read_metadata "$dest"
		echo "Package architecture: $META_ARCH"

		case "$META_ARCH" in
			"$ARCH") ;;
			all|noarch) [ -z "$PKG_FILE" ] || continue ;;
			*) continue ;;
		esac

		PKG_FILE="$dest"
		PKG_ARCH="$META_ARCH"
		PKG_VERSION="$META_VERSION"
		PKG_DIGEST="$digest"
		[ "$META_ARCH" != "$ARCH" ] || break
	done

	[ -n "$PKG_FILE" ] || fail "The latest release has no package for $ARCH."
	say "1;32" "Selected: ${PKG_FILE##*/} ($PKG_ARCH)"
}

if command -v apk >/dev/null 2>&1; then
	echo "Detected: apk (OpenWrt 25.12)"

	echo "Installing the embedded public key"
	mkdir -p /etc/apk/keys || fail "Cannot create /etc/apk/keys."
	printf '%s\n' "$KEY_APK" > /etc/apk/keys/capmon.pem || fail "Cannot install the public key."
	chmod 0644 /etc/apk/keys/capmon.pem

	select_package apk
	apk add "$PKG_FILE" || fail "Package signature verification or installation failed!"
elif command -v opkg >/dev/null 2>&1; then
	echo "Detected: opkg (OpenWrt 24.10)"

	select_package ipk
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
