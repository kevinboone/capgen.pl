#!/usr/bin/bash

SHARE=/usr/share/capgen
BIN=/usr/bin

mkdir -p $SHARE/bin
mkdir -p $SHARE/skeleton_site

cp -pr share/bin/* $SHARE/bin/
cp -pr share/skeleton_site/* $SHARE/skeleton_site/

ln -sf $SHARE/bin/capgen.pl $BIN/

