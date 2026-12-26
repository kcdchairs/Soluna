#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
grep -A2 'ZStack { image(current' Skyfade/PhotoEditor.swift | grep -q 'allowsHitTesting(false)' || { echo 'FAIL preview can intercept clicks'; exit 1; }
grep -q 'sharedBackgroundVisibility(.hidden)' Skyfade/Views.swift || { echo 'FAIL extra toolbar bezel'; exit 1; }
grep -A10 'private var automaticSwitch' Skyfade/Views.swift | grep -q 'controlSize(.small)'
grep -Fq 'pickerStyle(.tabs).controlSize(.large).glassEffect()' Skyfade/Views.swift
for view in Skyfade/Views.swift Skyfade/PhotoEditor.swift; do
  grep -Fq 'modifier(ModePickerStyle())' "$view"
done
grep -Fq 'Text(m.currentSlotName).font(.headline).lineLimit(2)' Skyfade/Views.swift || { echo 'FAIL unbounded sidebar filename'; exit 1; }
grep -A25 'private var sidebar' Skyfade/Views.swift | grep -Fq '.layoutPriority(1)' || { echo 'FAIL footer can be compressed'; exit 1; }
grep -Fq '.listStyle(.sidebar).clipped().padding(.top,4)' Skyfade/Views.swift || { echo 'FAIL sidebar may scroll behind toolbar'; exit 1; }
grep -q 'setDesktopImageURL' Skyfade/*.swift || { echo 'FAIL custom photo never registered with macOS'; exit 1; }
