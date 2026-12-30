#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=BRAVIA-Remote.app
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Remote.js "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
icons="$temp/AppIcon.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" AppIcon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -z "$((2*size))" "$((2*size))" AppIcon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/perl -e '
use strict;
my $dir=shift;
my $data="";
for my $icon (qw(icp4:16 ic11:16@2x icp5:32 ic12:32@2x ic07:128 ic13:128@2x ic08:256 ic14:256@2x ic09:512 ic10:512@2x)) {
    my ($key,$size) = split /:/,$icon;
    my ($base) = split /@/,$size;
    open my $file,"<","$dir/icon_${base}x$size.png" or die $!;
    local $/;
    my $png=<$file>;
    $data.=$key.pack("N",length($png)+8).$png;
}
print "icns",pack("N",length($data)+8),$data;
' "$icons" > "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -module-cache-path "$TMPDIR"BRAVIACache -swift-version 5 -O -target arm64-apple-macosx14.0 main.swift Address.swift -o "$app/Contents/MacOS/BRAVIA-Remote"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
