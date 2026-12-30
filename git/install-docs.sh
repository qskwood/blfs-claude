#!/bin/bash
# Installs git's HTML documentation, sorted the way the BLFS book does it.
# Run with sudo. A folder name as argument installs there instead, to try it out.
set -e
V=2.98.0
DOC=$1/usr/share/doc/git-$V
[ ! -e "$DOC" ] || { echo "$DOC already exists; nothing done"; exit 1; }
mkdir -vp "$DOC"
tar -xf "${TOP:-/sources/blfs}/git-htmldocs-$V.tar.xz" -C "$DOC" --no-same-owner --no-overwrite-dir
find "$DOC" -type d -exec chmod 755 {} \;
find "$DOC" -type f -exec chmod 644 {} \;
mkdir -vp "$DOC"/man-pages/{html,text}
mv "$DOC"/{git*.adoc,man-pages/text}
mv "$DOC"/{git*.,index.,man-pages/}html
mkdir -vp "$DOC"/technical/{html,text}
mv "$DOC"/technical/{*.adoc,text}
mv "$DOC"/technical/{*.,}html
mkdir -vp "$DOC"/howto/{html,text}
mv "$DOC"/howto/{*.adoc,text}
mv "$DOC"/howto/{*.,}html
sed -i '/^<a href=/s|howto/|&html/|' "$DOC/howto-index.html"
sed -i '/^\* link:/s|howto/|&html/|' "$DOC/howto-index.adoc"
echo "Documentation installed in $DOC"
