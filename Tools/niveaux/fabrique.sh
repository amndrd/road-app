#!/bin/zsh
# Fabrique App/Resources/bruxelles.niveaux depuis « UrbIS - Constructions 3D » (Région de Bruxelles-Capitale, CC0).
# usage : fabrique.sh chemin/UrbISBuildings3D_04000.gpkg dossier-de-travail
set -e
ici=${0:A:h}; export URBIS=${1:A}; mkdir -p $2; cd $2
chaque() { for k in 0 1 2 3; do "$@" $k & done; wait }
chaque python3 $ici/scan.py
chaque python3 $ici/exporte.py
swiftc -O $ici/union.swift -o union
for k in 0 1 2 3; do ./union n$k.txt & done; wait
chaque python3 $ici/paquet1.py
python3 $ici/paquet2.py
